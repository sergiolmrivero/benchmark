# Helpers of the notebook benchmark.ipynb (a port of the parts of
# utils/benchmark_utils.py, utils/stylized_facts.py and utils/macro_plots.py
# of the Python model that its notebook uses): reading the observer files into
# DataFrames, means across agents, the grid of time series plots, the
# accounting tables, the auto- and cross-correlation figures and the
# aggregate series.
#
# Needs src/Benchmark.jl (module Benchmark) and src/analysis.jl.

using DataFrames
using Plots
using Statistics
using Printf
using Distributions: TDist, quantile
using ABMEcoSim: read_observations

const META_COLS = Set([:simulation, :observer, :scenario, :run, :step, :time, :sim_time,
                       :agent_name, :agent_role, :space_name])
const AGENT_TYPES = ["Household", "CGFirm", "KGFirm", "Bank", "Government", "CentralBank"]
const SPACE_NAMES = ["CG_Market", "KG_Market", "Labor_Market", "Credit_Market", "National_Accounts"]

const INK = "#3d3d3d"
const SERIES_COLORS = ["#257de0", "#f47230", "#00b894"]   # the colors of the Python figures

#################################
### Reading the outputs
#################################

"The observed variables of a frame (the columns that are not keys or names)"
variables(df) = [c for c in propertynames(df) if !(c in META_COLS)]

"Means across agents by scenario, run and period"
function agent_means(df)
    cols = [c for c in variables(df) if eltype(df[!, c]) <: Union{Missing,Real}]
    return sort(combine(groupby(df, KEYS), (c => (v -> mean(Float64.(v))) => c for c in cols)...), KEYS)
end

"""
    load_outputs(dir; micro=())

Reads the observer files of `dir` (runs/ by default). Returns
`Dict(name => DataFrame)`: the series of the spaces, the means of each agent
type (`"CGFirm"`) and, for the types in `micro`, the data of each agent
(`"CGFirm_micro"`).
"""
function load_outputs(dir=joinpath(APP_DIR, "runs"); micro=())
    data = Dict{String,DataFrame}()
    for space in SPACE_NAMES
        file = observer_file(dir, space)
        file === nothing && continue
        df = DataFrame(read_observations(file))
        data[space] = sort(select(df, KEYS, variables(df)), KEYS)
    end
    for agent_type in AGENT_TYPES
        file = observer_file(dir, agent_type)
        file === nothing && continue
        df = DataFrame(read_observations(file))
        data[agent_type] = agent_means(df)
        agent_type in micro && (data[agent_type * "_micro"] = df)
    end
    return data
end

#################################
### Accounting tables (utils/benchmark_utils.py)
#################################

const SECTOR_LABELS = [(:hh, "Households"), (:cg, "Cons. firms"), (:kg, "Cap. firms"),
                       (:bk, "Banks"), (:gov, "Govt."), (:cb, "Central bank")]

"Mean across runs of the variables of the National_Accounts space in a period"
function period_values(accounts, period, scenario)
    rows = accounts[(accounts.scenario .== scenario) .& (accounts.step .== period), :]
    nrow(rows) == 0 && error("no observations of National_Accounts in period $period ($scenario)")
    return Dict(c => mean(Float64.(rows[!, c])) for c in variables(rows))
end

_value(values, name) = get(values, Symbol(name), 0.0)

"""
Aggregate balance sheet at the beginning of `period`, mean across runs:
assets (+), liabilities (-); the Net worth row is the sum of each column and
the Total column the sum of each row (only the real goods do not cancel out)
"""
function balance_sheet_table(accounts, period, scenario)
    v = period_values(accounts, period, scenario)
    df = DataFrame(row=[label for (_, label, _) in Benchmark.BS_ROWS])
    for (sector, label) in SECTOR_LABELS
        df[!, label] = [sector in sectors ? _value(v, Benchmark.bs_var(row, sector)) : 0.0
                        for (row, _, sectors) in Benchmark.BS_ROWS]
    end
    push!(df, ["Net worth"; [sum(df[!, c]) for c in names(df)[2:end]]])
    df.Total = sum(eachcol(df[:, 2:end]))
    return df
end

"""
Transaction flow matrix of `period`, mean across runs: sources (+), uses
(-); CA = current account, KA = capital account. The Σ column sums each row
and the Δ Total row each column: both are zero. The observer of period t
records the flows of period t-1.
"""
function transaction_flow_table(accounts, period, scenario)
    v = period_values(accounts, period + 1, scenario)
    df = DataFrame(row=[label for (_, label, _) in Benchmark.TFM_ROWS])
    for (column, label, account) in Benchmark.TFM_COLUMNS
        name = isempty(account) ? label : "$label $account"
        df[!, name] = [column in columns ? _value(v, Benchmark.tfm_var(row, column)) : 0.0
                       for (row, _, columns) in Benchmark.TFM_ROWS]
    end
    df[!, "Σ"] = sum(eachcol(df[:, 2:end]))
    push!(df, ["Δ Total"; [sum(df[!, c]) for c in names(df)[2:end]]])
    return df
end

"An accounting table for display: signs, thousands separators, zeros as 0"
function format_accounting(df; decimals=1)
    function fmt(x)
        abs(x) < 0.5 * 10.0^-decimals && return "0"
        s = @sprintf("%+.*f", decimals, x)
        int, dec = split(s, '.')
        return replace(int, r"(\d)(?=(\d{3})+$)" => s"\1,") * "." * dec
    end
    out = DataFrame(row=df.row)
    for c in names(df)[2:end]
        out[!, c] = fmt.(df[!, c])
    end
    return out
end

"""
The tables of each scenario (`accounting_tables`): initial balance sheet
(period 0), final balance sheet (beginning of the last period), flow
matrix of `period` and that of the last complete period.
Returns `Dict(scenario => [(title, DataFrame)])`.
"""
function accounting_tables(accounts; period=0)
    tables = Dict{String,Vector{Pair{String,DataFrame}}}()
    for scenario in unique(accounts.scenario)
        last = maximum(accounts.step[accounts.scenario .== scenario])
        tables[scenario] = [
            "Aggregate balance sheet (initial situation)" => balance_sheet_table(accounts, 0, scenario),
            "Aggregate balance sheet (final situation)" => balance_sheet_table(accounts, last, scenario),
            "Aggregate transaction flow matrix (period $period)" => transaction_flow_table(accounts, period, scenario),
            "Aggregate transaction flow matrix (final situation, period $(last - 1))" =>
                transaction_flow_table(accounts, last - 1, scenario)]
    end
    return tables
end

#################################
### Grid of time series
#################################

const KERNEL_BANDWIDTH = 3.0   # sd of the Gaussian kernel, in periods (nothing: no smoothing)
const CI_LEVEL = 0.95          # confidence interval across runs

"Gaussian kernel smoothing that ignores the missing values (NaN)"
function smooth(values, bandwidth)
    (bandwidth === nothing || bandwidth == 0) && return values
    radius = round(Int, 3 * bandwidth)
    kernel = exp.(-0.5 .* ((-radius:radius) ./ bandwidth) .^ 2)
    n = length(values)
    out = similar(values, Float64)
    for i in 1:n
        num = den = 0.0
        for (j, k) in zip(i-radius:i+radius, kernel)
            (1 <= j <= n && !isnan(values[j])) || continue
            num += k * values[j]
            den += k
        end
        out[i] = den > 0 ? num / den : NaN
    end
    return out
end

"Runs of a variable as a matrix (periods × runs) and the periods"
function wide(g, column)
    steps = sort(unique(g.step))
    runs = sort(unique(g.run))
    idx = Dict(s => i for (i, s) in enumerate(steps))
    values = fill(NaN, length(steps), length(runs))
    for (j, r) in enumerate(runs), row in eachrow(g[g.run .== r, :])
        x = row[column]
        values[idx[row.step], j] = x === missing ? NaN : Float64(x)
    end
    return steps, values
end

"Mean across runs and half width of its confidence interval, by period"
function mean_ci(values; ci_level=CI_LEVEL)
    m = [_nanstat(mean, values[i, :]) for i in axes(values, 1)]
    half = map(axes(values, 1)) do i
        n = count(isfinite, values[i, :])
        n > 1 ? quantile(TDist(n - 1), 0.5 + ci_level / 2) * _nanstat(std, values[i, :]) / sqrt(n) : NaN
    end
    return m, half
end

"""
    plot_grid(df, title; columns=nothing, ncol=4, bandwidth=3.0, ci_level=0.95,
              log=(), burn_in=0, scenario=nothing)

One panel per variable: thin lines are the runs (smoothed by a Gaussian
kernel), the thick line the mean across runs and the band the confidence
interval of the mean, one color per scenario. `log`: the variables plotted
in logs.
"""
function plot_grid(df, title; columns=nothing, ncol=4, bandwidth=KERNEL_BANDWIDTH,
                   ci_level=CI_LEVEL, log=(), burn_in=0, scenario=nothing)
    (df === nothing || nrow(df) == 0) && return nothing
    frame = df[df.step .>= burn_in, :]
    scenario === nothing || (frame = frame[frame.scenario .== scenario, :])
    log = Set(Symbol.(collect(log)))
    columns = columns === nothing ?
        [c for c in variables(frame) if eltype(frame[!, c]) <: Union{Missing,Real} &&
                                        length(unique(skipmissing(frame[!, c]))) > 1] :
        Symbol.(columns)
    scenarios = sort(unique(frame.scenario))
    panels = []
    for (p, column) in enumerate(columns)
        plt = plot(title=(column in log ? "log $column" : String(column)), titlefontsize=9,
                   tickfontsize=7, legend=(p == 1 && length(scenarios) > 1 ? :topleft : false),
                   legendfontsize=7)
        for (k, scn) in enumerate(scenarios)
            steps, values = wide(frame[frame.scenario .== scn, :], column)
            column in log && (values = [x > 0 ? Base.log(x) : NaN for x in values])
            smoothed = hcat((smooth(values[:, j], bandwidth) for j in axes(values, 2))...)
            color = SERIES_COLORS[mod1(k, length(SERIES_COLORS))]
            for j in axes(smoothed, 2)
                plot!(plt, steps, smoothed[:, j]; color, lw=0.5, alpha=0.35, label="")
            end
            m, half = mean_ci(smoothed; ci_level)
            if size(smoothed, 2) > 1
                plot!(plt, steps, m; ribbon=half, fillalpha=0.2, color, lw=1.8, label=scn)
            else
                plot!(plt, steps, m; color, lw=1.8, label=scn)
            end
        end
        push!(panels, plt)
    end
    return _grid(panels, ncol, title)
end

function _grid(panels, ncol, title; width=330, height=230)
    nrows = cld(length(panels), ncol)
    while length(panels) < nrows * ncol
        push!(panels, plot(framestyle=:none, grid=false, showaxis=false, ticks=false))
    end
    return plot(panels...; layout=(nrows, ncol), size=(width * ncol, height * nrows),
                plot_title=title, plot_titlefontsize=11, left_margin=3Plots.mm,
                bottom_margin=3Plots.mm)
end

#################################
### Stylized facts and aggregate series (stylized_facts.py, macro_plots.py)
#################################

"""
    plot_correlations(stats, variables, title, xlabel; scenario=nothing, ncol=2, lag0_line=false)

Small multiples of the auto- or cross-correlations of `monte_carlo`: Monte
Carlo mean (line) and ±1 standard deviation across runs (bars).
"""
function plot_correlations(stats, variables, title, xlabel; scenario=nothing, ncol=2, lag0_line=false)
    scenario = something(scenario, first(sort(collect(keys(stats)))))
    by_var = stats[scenario]
    panels = map(variables) do v
        lags, m, sd, _ = by_var[v]
        plt = plot(title=SERIES_LABEL[v], titlefontsize=9, titlelocation=:left, tickfontsize=7,
                   legend=false, ylims=(-1.05, 1.05), xlabel=xlabel, xguidefontsize=7,
                   gridalpha=0.15, foreground_color_axis="#c4c4c4")
        hline!(plt, [0]; color="#9c9c9c", lw=0.8)
        lag0_line && vline!(plt, [0]; color="#c4c4c4", lw=0.8, ls=:dash)
        plot!(plt, lags, m; yerror=sd, color=SERIES_COLORS[1], lw=2, marker=:circle, ms=3,
              msc=SERIES_COLORS[1])
        plt
    end
    n = maximum(v[4] for v in values(by_var))
    return _grid(collect(panels), ncol,
                 "$title\n$scenario: mean of $n runs, bars = ±1 SD across runs; HP filter λ = $HP_LAMBDA";
                 width=460, height=250)
end

"Cyclical components of one run (Caiani et al., 2016, Fig. 4)"
function plot_cycles(cyc; run=nothing, variables=[:gdp, :unemployment, :investment, :consumption],
                     scenario=nothing)
    scenario = something(scenario, first(sort(unique(cyc.scenario))))
    sc = cyc[cyc.scenario .== scenario, :]
    r = something(run, minimum(sc.run))
    d = sort(sc[sc.run .== r, :], :step)
    panels = [plot(d.step, d[!, v]; title=SERIES_LABEL[v], titlefontsize=9, titlelocation=:left,
                   legend=false, color=SERIES_COLORS[1], lw=1.6, tickfontsize=7, gridalpha=0.15)
              for v in variables]
    return plot(panels...; layout=(length(panels), 1), size=(800, 170 * length(panels)),
                plot_title="Cyclical components (Caiani et al., 2016, Fig. 4) — $scenario, run $r",
                plot_titlefontsize=10, left_margin=3Plots.mm)
end

"""
Levels of the aggregate series (`LEVELS` of `aggregates`): runs (thin), mean
across runs (thick) and confidence interval
"""
function plot_levels(agg; scenario=nothing, ncol=3, ci_level=CI_LEVEL)
    scenario = something(scenario, first(sort(unique(agg.scenario))))
    g = agg[agg.scenario .== scenario, :]
    panels = map(LEVELS) do (v, label)
        steps, values = wide(g, v)
        plt = plot(title=label, titlefontsize=9, titlelocation=:left, legend=false,
                   tickfontsize=7, xlabel="Period", xguidefontsize=7, gridalpha=0.15)
        for j in axes(values, 2)
            plot!(plt, steps, values[:, j]; color=SERIES_COLORS[1], alpha=0.2, lw=0.8)
        end
        m, half = mean_ci(values; ci_level)
        plot!(plt, steps, m; ribbon=half, fillalpha=0.25, color=SERIES_COLORS[1], lw=2)
        plt
    end
    n = length(unique(g.run))
    return _grid(collect(panels), ncol,
                 "Aggregate series — $scenario: thin lines = $n runs, thick line = mean, band = CI $(round(Int, 100ci_level))%";
                 width=400, height=260)
end

"""
Growth rates of the CG price, the capital price and the net income of the
households in one chart: mean across runs (lines) and confidence interval
(bands); the dashed line is the nominal growth of the steady state (g_ss)
"""
function plot_growth(agg; g_ss=nothing, scenario=nothing, ci_level=CI_LEVEL)
    scenario = something(scenario, first(sort(unique(agg.scenario))))
    rates = growth_rates(agg[agg.scenario .== scenario, :])
    plt = plot(size=(950, 400), legend=:topleft, legendfontsize=8, foreground_color_legend=nothing,
               xlabel="Period", ylabel="Growth rate per period", guidefontsize=8, tickfontsize=7,
               gridalpha=0.15, left_margin=4Plots.mm, bottom_margin=4Plots.mm,
               title="Growth rates — $scenario: mean of $(length(unique(rates.run))) runs, band = CI $(round(Int, 100ci_level))%",
               titlefontsize=10, titlelocation=:left)
    hline!(plt, [0]; color="#9c9c9c", lw=0.8, label="")
    g_ss === nothing || hline!(plt, [g_ss]; color="#9c9c9c", lw=1, ls=:dash,
                               label=@sprintf("gSS = %.2f%%", 100g_ss))
    for (k, (v, label)) in enumerate(GROWTH)
        steps, values = wide(rates, v)
        m, half = mean_ci(values; ci_level)
        avg = _nanstat(mean, vec(values))
        plot!(plt, steps, m; ribbon=half, fillalpha=0.15, color=SERIES_COLORS[k], lw=2,
              label=@sprintf("%s (mean %.2f%%)", label, 100avg))
    end
    return plt
end

#################################
### Display
#################################

"A PNG image ready for display"
struct PNGImage
    data::Vector{UInt8}
end
Base.show(io::IO, ::MIME"image/png", img::PNGImage) = write(io, img.data)

"""
Shows a plot as a PNG image written by `savefig` (displaying the plot itself,
IJulia also embeds SVG and HTML copies). GR is restarted before each plot:
state left by the earlier plots can draw the next ones without their colors.
"""
function showplot(p)
    p === nothing && return nothing
    Plots.GR.emergencyclosegks()
    file = tempname() * ".png"
    savefig(p, file)
    display(PNGImage(read(file)))
    rm(file)
    return nothing
end
