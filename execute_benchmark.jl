# Runs the benchmark model (Caiani et al., 2016) and writes the observer
# files to runs/, without the analysis of the results (that is in
# benchmark.ipynb, src/analysis.jl and the Python utilities).
#
#     julia --project=. -t 10 execute_benchmark.jl                 # scenarios.json, 10 runs x 60 steps
#     julia --project=. -t 4 execute_benchmark.jl --runs 4 --steps 100
#     julia --project=. execute_benchmark.jl --parallel 1 --seed 7
#     julia --project=. execute_benchmark.jl --set rho=0.8 --set g_ss=0.005
#     julia --project=. execute_benchmark.jl --output csv
#     julia --project=. execute_benchmark.jl --scenarios other.json  # a file in scenarios/
#
# It can also be included (e.g. in a notebook): `include("execute_benchmark.jl")`
# defines APP_DIR, scenario_file and run_benchmark without running anything.

include(joinpath(@__DIR__, "src", "Benchmark.jl"))
using .Benchmark
using ABMEcoSim
using JSON

const APP_DIR = @__DIR__

"""
    scenario_file(file="scenarios.json"; steps=nothing, runs=nothing, changes=Dict())

The scenario file to run. Without changes, `file` itself; otherwise a copy
(`scenarios/_override_<file>`) with the number of periods `steps`, the
number of runs `runs` and the values of the scenario variables in `changes`
(`Dict("rho" => 0.8)`) in every scenario. The original file is not changed.
"""
function scenario_file(file="scenarios.json"; steps=nothing, runs=nothing, changes=Dict{String,Any}())
    steps === nothing && runs === nothing && isempty(changes) && return file
    dir = joinpath(APP_DIR, "scenarios")
    defs = JSON.parsefile(joinpath(dir, file))
    for (name, scn) in defs["scenarios"]
        sp = scn["scenario_parameters"]
        steps === nothing || (sp["no_of_steps"] = steps)
        runs === nothing || (sp["no_of_runs"] = runs)
        vars = scn["scenario_variables"]["Scenario"]
        for (var, value) in changes
            haskey(vars, var) || error("Scenario $name of $file has no variable \"$var\"")
            vars[var]["var_value"] = value
        end
    end
    override = "_override_" * file
    open(io -> JSON.json(io, defs; pretty=true), joinpath(dir, override), "w")
    return override
end

"""
    run_benchmark(; file="scenarios.json", steps=nothing, runs=nothing, changes=Dict(),
                  seed=nothing, parallel=nothing, output=:parquet) -> Simulation

Runs the scenarios of `file` (in scenarios/) and writes the observer files
to runs/ (the files of earlier runs are deleted). `steps`, `runs` and
`changes` are applied to a copy of the scenario file; `seed` (`nothing`: the
seed of models/model.json) and `parallel` (runs executed at the same time, in
threads; `nothing`: `parallel_runs` of models/model.json) are passed to the
simulation.
"""
function run_benchmark(; file="scenarios.json", steps=nothing, runs=nothing,
                       changes=Dict{String,Any}(), seed=nothing, parallel=nothing,
                       output::Symbol=:parquet)
    make_config_json(APP_DIR)     # config.json with the absolute paths of this folder
    scn = scenario_file(file; steps, runs, changes)
    sim = Simulation(APP_DIR, Benchmark.model_spec(); scenarios_file=scn, seed=seed, output=output)
    t0 = time()
    execute_simulation!(sim; parallel_runs=parallel)
    println("Benchmark ($scn): $(round(time() - t0; digits=1)) s")
    return sim
end

#################################
### Command line
#################################

const USAGE = """
Usage: julia --project=. [-t N] execute_benchmark.jl [options]

  --scenarios FILE  scenario file in scenarios/ (default: scenarios.json)
  --steps N         periods of each run (default: scenario file)
  --runs N          Monte Carlo runs (default: scenario file)
  --parallel N      runs executed at the same time, in threads (default: models/model.json)
  --seed N          seed of the simulation (default: models/model.json)
  --set NAME=VALUE  value of a scenario variable (repeatable)
  --output FORMAT   parquet (default) or csv
  --help            this message
"""

"Parses a parameter value: a number if it is one, otherwise the text"
parse_value(s) = something(tryparse(Int, s), tryparse(Float64, s), Some(s))

function parse_args(args)
    opts = Dict{Symbol,Any}(:changes => Dict{String,Any}())
    i = 1
    value() = i < length(args) ? args[i+1] : error("Missing value of $(args[i])\n\n$USAGE")
    while i <= length(args)
        a = args[i]
        if a in ("-h", "--help")
            print(USAGE)
            exit(0)
        elseif a in ("--steps", "--runs", "--parallel", "--seed")
            opts[Symbol(a[3:end])] = parse(Int, value())
        elseif a == "--scenarios"
            opts[:file] = value()
        elseif a == "--set"
            name, v = split(value(), "="; limit=2)
            opts[:changes][String(name)] = parse_value(v)
        elseif a == "--output"
            opts[:output] = Symbol(value())
        else
            error("Unknown option $a\n\n$USAGE")
        end
        i += 2
    end
    return opts
end

function main(args)
    opts = parse_args(args)
    println("Benchmark model; threads: $(Threads.nthreads())")
    sim = run_benchmark(; opts...)
    for obs in sim.observers
        isfile(obs.filename) && println("  ", relpath(obs.filename, APP_DIR))
    end
end

if abspath(PROGRAM_FILE) == @__FILE__
    main(ARGS)
end
