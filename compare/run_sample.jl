# Runs a Monte Carlo sample of the Julia model and writes its observer files
# to a folder outside the project (the household files of 30 runs are about
# 1 GB), for compare_outputs.py:
#
#     julia --project=. -t 10 compare/run_sample.jl OUT_DIR [RUNS] [SEED] [NAME=VALUE ...]
#
# The scenario file is scenarios/scenarios.json with RUNS runs (default 30)
# and the changes NAME=VALUE; the seed defaults to the one of models/model.json.

include(joinpath(@__DIR__, "..", "src", "Benchmark.jl"))
using .Benchmark
using ABMEcoSim
using JSON

const APP_DIR = normpath(joinpath(@__DIR__, ".."))

function run_sample(out_dir; runs=30, seed=nothing, changes=Dict{String,Any}())
    mkpath(out_dir)
    defs = JSON.parsefile(joinpath(APP_DIR, "scenarios", "scenarios.json"))
    for (_, scn) in defs["scenarios"]
        scn["scenario_parameters"]["no_of_runs"] = runs
        for (k, v) in changes
            scn["scenario_variables"]["Scenario"][k]["var_value"] = v
        end
    end
    open(io -> JSON.json(io, defs; pretty=true), joinpath(out_dir, "scenarios.json"), "w")
    config = Dict("paths" => Dict("app" => out_dir, "runs" => out_dir, "results" => out_dir,
                                  "analisys" => out_dir, "models" => joinpath(APP_DIR, "models"),
                                  "scenarios" => out_dir))
    open(io -> JSON.json(io, config; pretty=true), joinpath(out_dir, "config.json"), "w")
    sim = Simulation(out_dir, Benchmark.model_spec(); seed=seed)
    t0 = time()
    execute_simulation!(sim)
    println("$runs runs in $(round(time() - t0; digits=1)) s -> $out_dir")
    rm(joinpath(out_dir, "config.json")); rm(joinpath(out_dir, "scenarios.json"))
    return sim
end

if abspath(PROGRAM_FILE) == @__FILE__
    out = ARGS[1]
    runs = length(ARGS) >= 2 ? parse(Int, ARGS[2]) : 30
    seed = length(ARGS) >= 3 ? parse(Int, ARGS[3]) : nothing
    changes = Dict{String,Any}(String(k) => something(tryparse(Int, v), tryparse(Float64, v), v)
                               for (k, v) in (split(a, "="; limit=2) for a in ARGS[4:end]))
    run_sample(abspath(out); runs, seed, changes)
end
