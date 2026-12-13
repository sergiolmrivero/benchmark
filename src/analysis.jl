# Analysis of the outputs: a port of utils/stylized_facts.py and
# utils/macro_plots.py of the Python model. Aggregate series by scenario, run
# and period; HP-filtered cycles; auto- and cross-correlations (Monte Carlo
# mean and standard deviation across runs, Caiani et al., 2016, Figs. 5-7);
# relative volatilities; growth rates; and the stock-flow consistency check.
#
# The functions read the observer files of a folder (runs/ or the folder of
# compare/run_sample.jl) directly: there is no results/ step with CSV means.

using ABMEcoSim: read_observations
using DataFrames
using LinearAlgebra
using SparseArrays
using Statistics

const KEYS = [:scenario, :run, :step]
const HP_LAMBDA = 1600

# name => (label, transformation before the HP filter)
#   :log   cyclical component of the log (percent deviation from the trend)
#   :level cyclical component of the level (rates, ratios that can be <= 0)
const SERIES = [
    :gdp => ("Real output", :log),
    :unemployment => ("Unemployment", :log),
    :investment => ("Real investment", :log),
    :consumption => ("Real consumption", :log),
    :inflation => ("Inflation", :level),
    :markup => ("Mark-up (CG firms)", :level),
    :cg_leverage_debt_nw => ("CG firms' leverage (debt / net worth)", :log),
    :cg_leverage_assets_debt => ("CG firms' leverage (assets / debt)", :log),
    :bank_leverage => ("Banks' leverage (loans / net worth)", :log),
    :firms_debt => ("Firms' total debt", :log),
    :delta_inventories => ("Change in inventories (CG, real)", :level),
    :inventories_sales => ("Inventories / sales (CG)", :level),
]
const SERIES_LABEL = Dict(k => v[1] for (k, v) in SERIES)
const SERIES_TRANSFORM = Dict(k => v[2] for (k, v) in SERIES)

# Figures of the paper: (title, variables)
const FIG_ACF = ("Auto-correlations of the de-trended series (Caiani et al., 2016, Fig. 5 left)",
                 [:gdp, :unemployment, :investment, :consumption])
const FIG_XCORR = [
    ("Cross-correlations with real output (Caiani et al., 2016, Fig. 5 right)",
     [:gdp, :unemployment, :investment, :consumption]),
    ("Cross-correlations with real output: prices and leverage (Caiani et al., 2016, Fig. 6)",
     [:inflation, :markup, :cg_leverage_debt_nw, :cg_leverage_assets_debt, :bank_leverage, :firms_debt]),
    ("Cross-correlations with real output: inventories (Caiani et al., 2016, Fig. 7)",
     [:delta_inventories, :inventories_sales]),
]

const LEVELS = [:nominal_gdp => "Nominal GDP", :real_gdp => "Real GDP (units)",
                :unemployment => "Unemployment rate", :consumption => "Total consumption (units)",
                :investment => "Total investment (units)"]
const GROWTH = [:cg_price => "CG market price", :capital_price => "Capital price",
                :net_income => "Net income (households)"]

#################################
### Reading the observer files
#################################

"The newest file of an observer (`CGFirm`, `Credit_Market`...) in `dir`; `nothing` if there is none"
function observer_file(dir, observer)
    files = filter(f -> occursin("_$(observer)_obs", f) && endswith(f, ".parquet"), readdir(dir))
    return isempty(files) ? nothing : joinpath(dir, sort(files)[end])
end

"The observations of an observer as a DataFrame sorted by scenario, run and period (and agent)"
function observations(dir, observer)
    file = observer_file(dir, observer)
    file === nothing && error("no file of observer $observer in $dir")
    df = DataFrame(read_observations(file))
    return sort(df, hasproperty(df, :agent_name) ? [KEYS; :agent_name] : KEYS)
end

"Sum of the columns over the agents, by scenario, run and period"
sum_by_step(df, cols) = sort(combine(groupby(df, KEYS), (c => (v -> sum(Float64.(v))) => c for c in cols)...), KEYS)

"Means of the columns over the agents, by scenario, run and period"
mean_by_step(df, cols) = sort(combine(groupby(df, KEYS), (c => (v -> mean(Float64.(v))) => c for c in cols)...), KEYS)

"Change of `x` within each run (first period: NaN); `rel=true`: growth rate"
function by_run_change(df, x; rel=false)
    out = fill(NaN, nrow(df))
    for idx in groupby(DataFrame(scenario=df.scenario, run=df.run, i=1:nrow(df)), [:scenario, :run])
        for k in 2:length(idx.i)
            i, j = idx.i[k], idx.i[k-1]
            out[i] = rel ? x[i] / x[j] - 1 : x[i] - x[j]
        end
    end
    return out
end

#################################
### Aggregate series
#################################

"""
    macro_series(dir)

The series of the stylized facts (`SERIES`) by scenario, run and period
(`build_macro_series`): real output = desired output of the firms; investment
and consumption = quantities traded; CG firms' leverage from the balance
sheet of National_Accounts.
"""
function macro_series(dir)
    cg = observations(dir, "CGFirm")
    kg = observations(dir, "KGFirm")
    cgs = sum_by_step(cg, [:desired_output, :invq_ct, :Sq_ct])
    cgm_mu = mean_by_step(cg, [:mu_ct])
    kgs = sum_by_step(kg, [:desired_output])
    cgm = observations(dir, "CG_Market")
    kgm = observations(dir, "KG_Market")
    lab = observations(dir, "Labor_Market")
    crd = observations(dir, "Credit_Market")
    acc = observations(dir, "National_Accounts")
    out = select(cgs, KEYS)
    out.gdp = cgs.desired_output .+ kgs.desired_output
    out.unemployment = Float64.(lab.unemployment_rate)
    out.investment = Float64.(kgm.traded_qnt)
    out.consumption = Float64.(cgm.traded_qnt)
    out.inflation = by_run_change(out, Float64.(cgm.avg_price); rel=true)
    out.markup = cgm_mu.mu_ct
    cg_assets = acc.bs__deposits__cg .+ acc.bs__cons_goods__cg .+ acc.bs__cap_goods__cg
    cg_debt = -acc.bs__loans__cg
    out.cg_leverage_debt_nw = cg_debt ./ (cg_assets .- cg_debt)
    out.cg_leverage_assets_debt = cg_assets ./ cg_debt
    out.bank_leverage = crd.loans ./ crd.net_worth_banks
    out.firms_debt = -(acc.bs__loans__cg .+ acc.bs__loans__kg)
    out.delta_inventories = by_run_change(out, cgs.invq_ct)
    out.inventories_sales = cgs.invq_ct ./ cgs.Sq_ct
    for c in first.(SERIES)
        out[!, c] = [isfinite(x) ? x : NaN for x in out[!, c]]
    end
    return out
end

"""
    aggregates(dir)

Levels and prices by scenario, run and period (`build_aggregates`): nominal
and real GDP (production of the firms), unemployment, consumption,
investment, CG and capital prices and the net income of the households.
"""
function aggregates(dir)
    cg = observations(dir, "CGFirm")
    kg = observations(dir, "KGFirm")
    hh = observations(dir, "Household")
    cg.value = cg.p_ct .* cg.desired_output
    kg.value = kg.p_kt .* kg.desired_output
    cgs = sum_by_step(cg, [:value, :desired_output])
    kgs = sum_by_step(kg, [:value, :desired_output])
    hhs = sum_by_step(hh, [:yd_ht])
    cgm = observations(dir, "CG_Market")
    kgm = observations(dir, "KG_Market")
    lab = observations(dir, "Labor_Market")
    out = select(cgs, KEYS)
    out.nominal_gdp = cgs.value .+ kgs.value
    out.real_gdp = cgs.desired_output .+ kgs.desired_output
    out.unemployment = Float64.(lab.unemployment_rate)
    out.consumption = Float64.(cgm.traded_qnt)
    out.investment = Float64.(kgm.traded_qnt)
    out.cg_price = Float64.(cgm.avg_price)
    out.capital_price = Float64.(kgm.avg_price)
    out.net_income = hhs.yd_ht
    return out
end

"Growth rate per period of the `GROWTH` series, by scenario, run and period"
function growth_rates(agg)
    out = select(agg, KEYS)
    for (c, _) in GROWTH
        out[!, c] = by_run_change(agg, agg[!, c]; rel=true)
    end
    return out
end

#################################
### Cycles and correlations
#################################

"""
    hp_filter(y, lambda=1600) -> (cycle, trend)

Hodrick-Prescott filter: the trend minimizes sum (y - trend)^2 +
lambda sum (second difference of the trend)^2, (I + lambda D'D) trend = y.
"""
function hp_filter(y::AbstractVector{<:Real}, lambda=HP_LAMBDA)
    n = length(y)
    D = spdiagm(n - 2, n, 0 => ones(n - 2), 1 => fill(-2.0, n - 2), 2 => ones(n - 2))
    trend = (sparse(1.0I, n, n) + lambda * (D' * D)) \ Float64.(y)
    return y .- trend, trend
end

"Cyclical component of one run's series (`hp_cycle`): NaN (and non-positive values for :log) are dropped"
function hp_cycle(x, transform, lambda=HP_LAMBDA)
    out = fill(NaN, length(x))
    ok = [isfinite(v) && (transform != :log || v > 0) for v in x]
    s = transform == :log ? log.(x[ok]) : Float64.(x[ok])
    (length(s) < 8 || std(s) == 0) && return out
    out[ok] = first(hp_filter(s, lambda))
    return out
end

"HP cyclical components of the `SERIES` by scenario and run, after `burn_in` periods (`cycles`)"
function cycles(data; burn_in=0, lambda=HP_LAMBDA)
    d = sort(data[data.step .>= burn_in, :], KEYS)
    parts = DataFrame[]
    for g in groupby(d, [:scenario, :run])
        c = select(g, KEYS)
        for (v, (_, transform)) in SERIES
            c[!, v] = hp_cycle(g[!, v], transform, lambda)
        end
        push!(parts, c)
    end
    return vcat(parts...)
end

function _corr(x, y)
    ok = isfinite.(x) .& isfinite.(y)
    (count(ok) < 4 || std(x[ok]) == 0 || std(y[ok]) == 0) && return NaN
    return cor(x[ok], y[ok])
end

"Autocorrelations of `x` at lags 0..max_lag"
autocorr(x, max_lag) = [_corr(x[1:end-k], x[1+k:end]) for k in 0:max_lag]

"corr(y_t, x_{t+k}) for k = -max_lag..max_lag"
function crosscorr(y, x, max_lag)
    n = length(y)
    return [k >= 0 ? _corr(y[1:n-k], x[1+k:n]) : _corr(y[1-k:n], x[1:n+k]) for k in -max_lag:max_lag]
end

"""
    monte_carlo(cyc, kind, variables, max_lag)

Auto-correlations (`kind=:acf`) or cross-correlations with real output
(`kind=:xcorr`) of each run: `Dict(scenario => Dict(var => (lags, mean, sd,
n_runs)))`, mean and standard deviation across runs (`monte_carlo`).
"""
function monte_carlo(cyc, kind, variables, max_lag)
    result = Dict{String,Dict{Symbol,Any}}()
    for sg in groupby(cyc, :scenario)
        res = result[String(first(sg.scenario))] = Dict{Symbol,Any}()
        runs = groupby(sort(DataFrame(sg), :step), :run)
        for v in variables
            stats = reduce(hcat, [kind == :acf ? autocorr(r[!, v], max_lag) : crosscorr(r.gdp, r[!, v], max_lag)
                                  for r in runs])
            lags = kind == :acf ? (0:max_lag) : (-max_lag:max_lag)
            m = [_nanstat(mean, stats[i, :]) for i in axes(stats, 1)]
            sd = [_nanstat(std, stats[i, :]) for i in axes(stats, 1)]
            n = count(j -> all(isfinite, stats[:, j]), axes(stats, 2))
            res[v] = (collect(lags), m, sd, n)
        end
    end
    return result
end

_nanstat(f, v) = (w = filter(isfinite, v); length(w) < (f === std ? 2 : 1) ? NaN : f(w))

"""
Standard deviation of each cyclical component (log series) relative to
real output, mean across runs, by scenario (`relative_volatility`; cf.
Caiani et al., 2016, p. 392)
"""
function relative_volatility(cyc)
    logs = [v for (v, (_, t)) in SERIES if t == :log]
    rows = DataFrame(variable=logs)
    for sg in groupby(cyc, :scenario)
        rel = [[_nanstat(std, r[!, v]) / _nanstat(std, r.gdp) for v in logs]
               for r in groupby(DataFrame(sg), :run)]
        rows[!, String(first(sg.scenario))] = [_nanstat(mean, getindex.(rel, i)) for i in eachindex(logs)]
    end
    return rows
end

#################################
### Stock-flow consistency
#################################

"""
    sfc_report(dir)

The stock-flow consistency gap of the credit market (D + CA + NW - L - B - R
of the banks and the bonds of the government, 0 in theory) by scenario:
maximum of |gap| and of |gap| / deposits.
"""
function sfc_report(dir)
    crd = observations(dir, "Credit_Market")
    return combine(groupby(crd, :scenario),
                   :sfc_gap => (g -> maximum(abs, g)) => :max_abs_gap,
                   [:sfc_gap, :deposits] => ((g, d) -> maximum(abs.(g) ./ d)) => :max_gap_over_deposits)
end
