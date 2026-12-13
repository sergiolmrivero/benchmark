"""
    Benchmark

The benchmark agent-based stock-flow consistent model of Caiani et al.
(2016), ported from the ABMEcoSim (Python) implementation
(`Python/models/benchmark`) to ABMEcoSim.jl, with Ark.jl as the engine of
the agents.

The application files are the same (`models/model.json`,
`scenarios/scenarios.json`):

| ABMEcoSim (Python)                           | ABMEcoSim.jl (Julia)                                        |
|----------------------------------------------|-------------------------------------------------------------|
| class Household(EconomicAgent) + attributes  | tag `Household` + component `State{HHState}` (mutable state) |
| `step()` of each agent, agents in random order | `agent_step!(tag, sim, e)` called by the `AgentSteps` system |
| observation at the end of the agent's step   | `snapshot!` at the end of the step; bindings read the snapshot |
| `initialize()` and `initial_allocation()` (lazy) | `start_run` (`on_run_start!`)                          |
| first agent of a period opens the accounts   | system `OpenPeriod`, before `AgentSteps`                    |
| Space subclasses (`update()`)                | `AbstractSpace` structs, `update!(space, sim)`              |
| `self.eq.<parameter>`                        | `eco.p.<parameter>` (typed `BenchmarkParams`)               |
| `random` / `np.random`                       | `AgentRNG` of the agent; `sim.rng` in the spaces            |
"""
module Benchmark

using ABMEcoSim
using Random

#################################
### Parameters
#################################

"""
The scenario variables (`scenario_variables` of scenarios.json), built at the
start of each scenario (an Ark resource). Use `model_params(sim)`, which
applies the rules of `Equations.get_constants` (sigma_fn 0 means 0.0094;
cr_target at least 0.06).
"""
struct BenchmarkParams
    alpha_1::Float64; alpha_2::Float64; cr_target::Float64; credit_sample::Int
    delta::Float64; eps_d::Float64; eta::Int; expect_lambda::Float64
    firm_cash_periods::Float64; g_share::Float64; g_ss::Float64
    gamma_1::Float64; gamma_2::Float64
    i_a::Float64; i_b::Float64; i_d::Float64; i_l::Float64
    kappa::Int; l_k::Float64; lr_target::Float64
    mu_ct::Float64; mu_k::Float64; mu_kt::Float64; mu_n::Float64
    nu::Float64; omega::Float64; r_bar::Float64; rho::Float64; rho_b::Float64
    sigma_fn::Float64; tau_b::Float64; tau_c::Float64; tau_h::Float64; tau_k::Float64
    u_bar::Float64; u_w::Float64; upsilon::Float64
    zeta::Float64; zeta_c::Float64; zeta_k::Float64
end

include("equations.jl")
include("components.jl")
include("spaces.jl")
include("accounts.jl")
include("bookkeeper.jl")
include("household.jl")
include("cgfirm.jl")
include("kgfirm.jl")
include("public.jl")
include("markets.jl")

"The parameters of the running scenario, with the defaults of `Equations.get_constants`"
function model_params(sim)
    p = params(sim, BenchmarkParams)
    return setfields(p; sigma_fn=(p.sigma_fn == 0 ? 0.0094 : p.sigma_fn),
                     cr_target=max(p.cr_target, 0.06))
end

const EconomyT = Economy{BenchmarkParams}

"The agents and spaces of the run (`Economy`, an Ark resource)"
economy(sim) = get_resource(sim.world, EconomyT)

#################################
### Agents' steps (AgentSteps: agents in random order)
#################################

for (Tag, S, f) in ((Household, HHState, hh_step!), (CGFirm, CGState, cg_step!),
                    (KGFirm, KGState, kg_step!), (Bank, BankState, bank_step!),
                    (Government, GovState, gov_step!), (CentralBank, CBState, cb_step!))
    @eval function ABMEcoSim.agent_step!(::$Tag, sim, e)
        s = component(sim.world, e, State{$S}).s
        $f(s, economy(sim), agent_rng(sim, e))
        snapshot!(s)                 # observed at the end of its step (Python)
        return nothing
    end
end

"""
The first thing of each period: the step of the run is set and the national
accounts open the period (in Python, the first agent that acts does it).
"""
struct OpenPeriod <: AbstractSystem end

function ABMEcoSim.update!(::OpenPeriod, sim)
    eco = economy(sim)
    eco.step = current_step(sim)
    open_period!(eco.accounts, eco, eco.step)
    return nothing
end

#################################
### Start of a run
#################################

function _states(sim, Tag, S)
    ents = sort!(agents_of(sim, Tag); by=e -> component(sim.world, e, AgentInfo).number)
    return S[component(sim.world, e, State{S}).s for e in ents]
end

"""
Start of each run (`on_run_start!`): the registry of the run (`Economy`),
the initial values of the agents (Python's `initialize`, from the scenario
variables just drawn), the initial labor contracts and the initial deposits,
loans and bonds (`initial_allocation` of the labor and credit markets).
"""
function start_run(sim)
    p = model_params(sim)
    gov = _states(sim, Government, GovState)
    cb = _states(sim, CentralBank, CBState)
    (length(gov) == 1 && length(cb) == 1) ||
        error("the model needs one Government and one CentralBank")
    eco = EconomyT(p, 0, _states(sim, Household, HHState), _states(sim, CGFirm, CGState),
                   _states(sim, KGFirm, KGState), _states(sim, Bank, BankState), gov[1], cb[1],
                   get_resource(sim.world, CGMarket), get_resource(sim.world, KGMarket),
                   get_resource(sim.world, LaborMarket), get_resource(sim.world, CreditMarket),
                   get_resource(sim.world, NationalAccounts))
    has_resource(sim.world, EconomyT) ? set_resource!(sim.world, eco) : add_resource!(sim.world, eco)

    foreach(hh_initialize!, eco.households)
    foreach(c -> cg_initialize!(c, p), eco.cgs)
    foreach(k -> kg_initialize!(k, p), eco.kgs)
    for (i, b) in enumerate(eco.banks)
        bank_initialize!(b, i)
    end
    cb_initialize!(eco.cb, length(eco.banks))
    gov_initialize!(eco.gov, eco)
    labor_allocation!(eco, sim.rng)
    credit_allocation!(eco, sim.rng)
    return nothing
end

#################################
### The model
#################################

"Binds the observed variables of an agent type to its snapshot (and the initial values to its state)"
function bind_observed!(spec, Tag, S)
    for (i, name) in enumerate(OBSERVED[S])
        T = fieldtype(S, name)
        bind!(spec, Tag, string(name), State{S}, r -> r.s.obs[i],
              (r, v) -> (setfield!(r.s, name, convert(T, v)); r))
    end
    # the other variables of agents_init (not observed): the field with that name
    for name in fieldnames(S)
        name in OBSERVED[S] && continue
        T = fieldtype(S, name)
        (T <: Real) || continue
        bind!(spec, Tag, string(name), State{S}, r -> getfield(r.s, name),
              (r, v) -> (setfield!(r.s, name, convert(T, v)); r))
    end
end

"""
    model_spec() -> ModelSpec

The benchmark model for ABMEcoSim.jl: agent types with their state, spaces,
typed parameters, the systems of a period (OpenPeriod, then the agents'
steps in random order) and the start of the runs.
"""
function model_spec()
    spec = ModelSpec(agent_rng=true)
    for (Tag, S) in ((Household, HHState), (CGFirm, CGState), (KGFirm, KGState),
                     (Bank, BankState), (Government, GovState), (CentralBank, CBState))
        agent_type!(spec, Tag, State(S()))
        bind_observed!(spec, Tag, S)
    end
    for T in (CGMarket, KGMarket, LaborMarket, CreditMarket, NationalAccounts)
        space_type!(spec, T)
    end
    params_type!(spec, BenchmarkParams)
    system!(spec, OpenPeriod(), AgentSteps())
    on_run_start!(start_run, spec)
    return spec
end

export model_spec, model_params, economy, BenchmarkParams
export Household, CGFirm, KGFirm, Bank, Government, CentralBank
export HHState, CGState, KGState, BankState, GovState, CBState
export CGMarket, KGMarket, LaborMarket, CreditMarket, NationalAccounts
export BS_ROWS, TFM_ROWS, TFM_COLUMNS, observed_accounts_variables

end # module
