# Tests of the benchmark port: the initial balance sheet equal to the Python
# model, stock-flow consistency, the same results with serial and parallel
# runs, and a short regression with a fixed seed.
#     julia --project=. -t 2 test/runtests.jl

include(joinpath(@__DIR__, "..", "src", "Benchmark.jl"))
using .Benchmark, ABMEcoSim, JSON, Test

const APP = mktempdir()
const AVG_ID_END = 0.002790494864918968   # Credit_Market avg_id, run 2, step 29
const U_END = 0.0895                     # Labor_Market unemployment_rate, idem

"""
The scenarios without heterogeneity (as compare/initial_state_reference.py):
each lognormal variable of agents_init is replaced by its mean,
exp(mean + sigma^2 / 2).
"""
function cv0!(defs)
    for (_, scn) in defs["scenarios"], (_, vars) in scn["agents_init"], (_, var) in vars
        dist = get(var, "var_dist", nothing)
        if dist isa AbstractDict && get(dist, "distribution", "") == "lognormal"
            p = dist["parameters"]
            var["var_type"] = "deterministic"
            var["var_value"] = exp(p["mean"] + p["sigma"]^2 / 2)
            delete!(var, "var_dist")
        end
    end
    return defs
end

function app(steps, runs; cv0=false)
    for sub in ("models", "scenarios")
        mkpath(joinpath(APP, sub))
    end
    cp(joinpath(@__DIR__, "..", "models", "model.json"), joinpath(APP, "models", "model.json"); force=true)
    defs = JSON.parsefile(joinpath(@__DIR__, "..", "scenarios", "scenarios.json"))
    cv0 && cv0!(defs)
    for (_, s) in defs["scenarios"]
        s["scenario_parameters"]["no_of_steps"] = steps
        s["scenario_parameters"]["no_of_runs"] = runs
    end
    open(io -> JSON.json(io, defs), joinpath(APP, "scenarios", "scenarios.json"), "w")
    make_config_json(APP)
end

function run_benchmark(; parallel=1, seed=42)
    sim = Simulation(APP, Benchmark.model_spec(); seed=seed)
    execute_simulation!(sim; parallel_runs=parallel)
    file(name) = only(o.filename for o in sim.observers if o.name == name)
    obs = Dict(n => read_observations(file(n * "_obs1"))
               for n in ("National_Accounts", "Credit_Market", "CG_Market", "Labor_Market"))
    foreach(o -> rm(o.filename; force=true), sim.observers)
    return obs
end

@testset "Benchmark" begin
    @testset "initial balance sheet (Python, cv = 0)" begin
        # test/initial_state_python.json: compare/initial_state_reference.py
        ref = JSON.parsefile(joinpath(@__DIR__, "initial_state_python.json"))
        app(1, 1; cv0=true)
        acc = run_benchmark()["National_Accounts"]
        for (k, v) in ref
            @test isapprox(getproperty(acc, Symbol(k))[1], v; rtol=1e-9, atol=1e-6)
        end
    end

    app(30, 3)
    obs = run_benchmark(parallel=1)
    cr, cg, lab = obs["Credit_Market"], obs["CG_Market"], obs["Labor_Market"]

    @testset "stock-flow consistency" begin
        @test length(cr.step) == 90
        # the gap is absolute: rounding of sums of ~1e5 (deposits ~1.5e5)
        @test maximum(abs.(cr.sfc_gap) ./ cr.deposits) < 1e-11
    end

    @testset "serial == parallel" begin
        obs2 = run_benchmark(parallel=3)
        @test obs2["Credit_Market"].avg_id == cr.avg_id
        @test obs2["CG_Market"].avg_price == cg.avg_price
        @test obs2["National_Accounts"].bs__deposits__hh == obs["National_Accounts"].bs__deposits__hh
    end

    @testset "regression (seed 42)" begin
        # values of this version; a change of the model or of the random
        # streams changes them
        @test cr.avg_id[end] ≈ AVG_ID_END rtol = 1e-12
        @test lab.unemployment_rate[end] ≈ U_END rtol = 1e-12
    end

    @testset "plausible dynamics" begin
        # near the steady state of the calibration: unemployment around 7%,
        # positive rates and prices growing about 0.6% a period
        @test all(0 .< lab.unemployment_rate .< 0.25)
        @test all(0 .< cr.avg_id .< cr.avg_il)
        @test all(isfinite, cg.avg_price)
    end
end
