# Agent types (tags) and their state (port of agents/agents.py, goods.py,
# bookkeeper.py, balance_sheet.py and the attributes of the agent classes).
#
# The benchmark is written agent by agent: in a step an agent changes the
# state of other agents (it pays wages, asks a bank for a loan, buys from a
# seller...). So, unlike the K+S port, the state of each agent type is one
# *mutable* component (`HHState`, `CGState`, ...), stored by reference in
# the Ark world: the agents, the markets and the banks keep references to
# each other's states, as the Python objects do.
#
# Field names are the names of the variables of scenarios.json (and of the
# Python attributes). The observed variables are read from a snapshot (`obs`)
# taken at the end of the agent's own step: Python's agents
# (DiscreteEventAgent) are observed right after their step, before the
# markets of the period are matched (see `snapshot!`).

#################################
### Agent types (tag components)
#################################

"Household (worker, consumer, depositor; section 5)"
struct Household end
"Consumption-good firm (section 2)"
struct CGFirm end
"Capital-good firm (section 3)"
struct KGFirm end
"Commercial bank (section 4)"
struct Bank end
"Government (section 6)"
struct Government end
"Central bank (section 7)"
struct CentralBank end

#################################
### Goods, flows and contracts
#################################

"""
A quantity of a good at a price (`goods.py`: ConsumptionGood, CapitalGood,
Labor): inventories, offers, demands, sales, the labor contracted...
"""
mutable struct Good
    qty::Float64
    price::Float64
end
Good() = Good(0.0, 0.0)
value(g::Good) = g.qty * g.price

"""
A flow recorded by period (`EconomicAgent.record_flow` / `flow`): the agents
act in random order, so a flow (interest, dole, taxes) is attributed to the
period when it was paid. Only the current and the previous period are kept.
"""
mutable struct FlowRec
    step::Int
    cur::Float64
    prev_step::Int
    prev::Float64
end
FlowRec() = FlowRec(-10, 0.0, -10, 0.0)
reset!(f::FlowRec) = (f.step = -10; f.cur = 0.0; f.prev_step = -10; f.prev = 0.0; f)

function record!(f::FlowRec, amount, step)
    if step == f.step
        f.cur += amount
    elseif step > f.step
        f.prev_step, f.prev = f.step, f.cur
        f.step, f.cur = step, amount
    else
        step == f.prev_step && (f.prev += amount)
    end
    return f
end
flow(f::FlowRec, step) = step == f.step ? f.cur : step == f.prev_step ? f.prev : 0.0

"Supertype of the states of the agents"
abstract type AgentState end
"Agents with a deposit account at a bank (households and firms)"
abstract type Depositor <: AgentState end
"Firms (consumption-good and capital-good firms): employers and borrowers"
abstract type FirmState <: Depositor end

"""
The deposit of an agent at its bank (the cash of the Python balance sheet,
`assets["cash"]`). The banks keep the accounts of their clients, so the
deposits of a bank are the sum of the cash of its accounts.
"""
mutable struct Account
    cash::Float64
    bank::Int          # index of the bank in Economy.banks (0: none)
    slot::Int          # position in the bank's list of clients
    owner::Depositor
    Account() = new(0.0, 0, 0)
end

"A vintage of capital of a CG firm (CapitalGood with c_age), used for kappa periods"
mutable struct Vintage
    qty::Float64
    price::Float64
    age::Int
end

#################################
### Households
#################################

"State of a household (`Household` + `HHBookkeeper`)"
Base.@kwdef mutable struct HHState <: Depositor
    # scenario variables (agents_init)
    unemployed::Bool = false
    labor_capacity::Float64 = 1.0
    labor_qnt::Float64 = 0.0
    hourly_wage::Float64 = 0.0
    wd_ht::Float64 = 0.0
    wd_ht_1::Float64 = 0.0
    u_ht_n::Float64 = 0.0
    pe_ht::Float64 = 0.0
    pe_ht_1::Float64 = 0.0
    cash::Float64 = 0.0                 # observed copy of acct.cash
    shares::Float64 = 1.0
    div_ht::Float64 = 0.0
    int_ht::Float64 = 0.0
    dole_ht::Float64 = 0.0
    income::Float64 = 0.0
    yd_ht::Float64 = 0.0
    T_ht::Float64 = 0.0
    demand_qnt::Float64 = 0.0
    c_ht::Float64 = 0.0
    # internal state
    acct::Account = Account()
    periods::Int = 0
    div_received::Float64 = 0.0
    labor_contracted::Good = Good()     # labor sold (quantity, average wage)
    offered_labor::Good = Good()        # offer in the labor market
    consumption_good::Good = Good()     # demand in the consumption-good market
    purchases::Good = Good()            # goods bought in the period (bookkeeper.consumption)
    interest::FlowRec = FlowRec()
    dole_flow::FlowRec = FlowRec()
    obs::Vector{Float64} = Float64[]
end

#################################
### Firms
#################################

"Bank of a loan; defined before the firms (loans refer to their bank)"
Base.@kwdef mutable struct BankState <: AgentState
    # scenario variables
    NW_bt::Float64 = 0.0
    il_bt::Float64 = 0.0
    id_bt::Float64 = 0.0
    L_bt::Float64 = 0.0
    D_bt::Float64 = 0.0
    R_bt::Float64 = 0.0
    B_bt::Float64 = 0.0
    CA_bt::Float64 = 0.0
    CR_bt::Float64 = 0.0
    LR_bt::Float64 = 0.0
    pi_bt::Float64 = 0.0
    T_bt::Float64 = 0.0
    div_bt::Float64 = 0.0
    n_clients::Float64 = 0.0
    loans_granted::Float64 = 0.0
    # internal state
    index::Int = 0
    NW::Float64 = 0.0                   # net worth (NW_bt is its observed copy)
    clients::Vector{Account} = Account[]
    interest_paid::Float64 = 0.0
    new_loans::Float64 = 0.0
    interest::FlowRec = FlowRec()       # interest received (loans, bonds)
    obs::Vector{Float64} = Float64[]
end

@doc raw"""
A loan of a bank to a firm (`bank.LoanContract`): repaid in ``\eta`` constant
instalments of principal; interest on the outstanding amount (2.13).

```math
\text{interest}_t = i_l\, L^{out}_t, \qquad
\text{principal}_t = \min\left(\frac{L}{\eta},\; L^{out}_t\right), \qquad
L^{out}_{t+1} = L^{out}_t - \text{principal}_t
```
"""
mutable struct LoanContract
    lender::BankState
    principal::Float64
    rate::Float64
    eta::Int
    outstanding::Float64
end
interest_due(l::LoanContract) = l.rate * l.outstanding
principal_due(l::LoanContract) = min(l.principal / l.eta, l.outstanding)
is_repaid(l::LoanContract) = l.outstanding <= 1e-9

"A labor contract of an employer with a household (the Labor good in the workforce)"
mutable struct LaborContract
    worker::HHState
    qty::Float64
    price::Float64
end

"State of a consumption-good firm (`CGFirm` + `CGFirmBookkeeper`)"
Base.@kwdef mutable struct CGState <: FirmState
    # scenario variables
    Se_ct::Float64 = 0.0
    kc_t::Float64 = 0.0
    pk_ct::Float64 = 0.0
    W_ct::Float64 = 0.0
    mu_ct::Float64 = 0.0
    cash::Float64 = 0.0
    ud_ct::Float64 = 0.0
    desired_output::Float64 = 0.0
    Ndc_t::Float64 = 0.0
    N_ct::Float64 = 0.0
    p_ct::Float64 = 0.0
    uc_ct::Float64 = 0.0
    Sq_ct::Float64 = 0.0
    invq_ct::Float64 = 0.0
    R_ct::Float64 = 0.0
    C_ct::Float64 = 0.0
    pi_ct::Float64 = 0.0
    r_ct::Float64 = 0.0
    g_ct::Float64 = 0.0
    div_ct::Float64 = 0.0
    i_ct::Float64 = 0.0
    I_ct::Float64 = 0.0
    id_ct::Float64 = 0.0
    Id_ct_e::Float64 = 0.0
    age_kt::Float64 = 0.0
    T_ct::Float64 = 0.0
    OCF_ct::Float64 = 0.0
    Id_ct::Float64 = 0.0
    LD_ct::Float64 = 0.0
    new_loans::Float64 = 0.0
    L_ct::Float64 = 0.0
    # internal state
    acct::Account = Account()
    periods::Int = 0
    sales_qnt::Float64 = 0.0
    sales_value::Float64 = 0.0
    investment_qnt::Float64 = 0.0
    investment_value::Float64 = 0.0
    Se_ct_1::Float64 = 0.0
    Ndc_t_1::Float64 = 0.0
    mu_ct_1::Float64 = 0.0
    delta_N_ct::Float64 = 0.0
    delta_inventory::Float64 = 0.0
    inv_q_last::Float64 = 0.0
    principal_paid::Float64 = 0.0
    D_end::Float64 = 0.0
    K_ct::Good = Good()                 # capital stock (quantity, average price)
    K_demand::Good = Good()             # demand in the capital-good market
    inv_ct::Good = Good()               # inventories (the offer in the market)
    inv_ct_1::Good = Good()
    yd_ct::Good = Good()                # desired output
    y_ct::Good = Good()                 # output
    S_ct::Good = Good()                 # sales of the last period
    labor_demand::Good = Good()
    vintages::Vector{Vintage} = Vintage[]
    workforce::Vector{LaborContract} = LaborContract[]
    loans::Vector{LoanContract} = LoanContract[]
    interest::FlowRec = FlowRec()       # interest on deposits
    obs::Vector{Float64} = Float64[]
end

"State of a capital-good firm (`KGFirm`; it uses the bookkeeper of the CG firms)"
Base.@kwdef mutable struct KGState <: FirmState
    # scenario variables
    Se_kt::Float64 = 0.0
    W_kt::Float64 = 0.0
    mu_kt::Float64 = 0.0
    cash::Float64 = 0.0
    desired_output::Float64 = 0.0
    Ndc_t::Float64 = 0.0
    N_kt::Float64 = 0.0
    p_kt::Float64 = 0.0
    uc_kt::Float64 = 0.0
    Sq_kt::Float64 = 0.0
    invq_kt::Float64 = 0.0
    R_kt::Float64 = 0.0
    C_kt::Float64 = 0.0
    pi_kt::Float64 = 0.0
    T_kt::Float64 = 0.0
    div_kt::Float64 = 0.0
    OCF_kt::Float64 = 0.0
    Id_kt::Float64 = 0.0
    LD_kt::Float64 = 0.0
    new_loans::Float64 = 0.0
    L_kt::Float64 = 0.0
    # internal state
    acct::Account = Account()
    periods::Int = 0
    sales_qnt::Float64 = 0.0
    sales_value::Float64 = 0.0
    Se_kt_1::Float64 = 0.0
    delta_N_kt::Float64 = 0.0
    delta_inventory::Float64 = 0.0
    inv_q_last::Float64 = 0.0
    principal_paid::Float64 = 0.0
    D_end::Float64 = 0.0
    # NOTE (python): the banks read `OCF_ct` of the borrower; a KG firm sets
    # it with its first profits, so in its first credit request it is 0
    OCF_ct::Float64 = 0.0
    inv_kt::Good = Good()
    inv_kt_1::Good = Good()
    yd_kt::Good = Good()
    y_kt::Good = Good()
    S_kt::Good = Good()
    labor_demand::Good = Good()
    workforce::Vector{LaborContract} = LaborContract[]
    loans::Vector{LoanContract} = LoanContract[]
    interest::FlowRec = FlowRec()
    obs::Vector{Float64} = Float64[]
end

#################################
### Government and central bank
#################################

"State of the government (`Government` + `FirmBookkeeper`)"
Base.@kwdef mutable struct GovState <: AgentState
    # scenario variables
    account::Float64 = 0.0              # balance at the start of its step
    T_t::Float64 = 0.0
    pi_CB::Float64 = 0.0
    yg_t::Float64 = 0.0
    W_gt::Float64 = 0.0
    U_t::Float64 = 0.0
    UD_t::Float64 = 0.0
    G_t::Float64 = 0.0
    Gb_t::Float64 = 0.0
    B_t::Float64 = 0.0
    delta_B_t::Float64 = 0.0
    Ndc_t::Float64 = 0.0
    N_gt::Float64 = 0.0
    labor_qnt::Float64 = 0.0
    # internal state
    cash::Float64 = 0.0                 # the account at the central bank
    B_t_1::Float64 = 0.0
    labor_force::Float64 = 0.0
    cb_profits_received::Float64 = 0.0
    # bonds by holder: (bank index, amount); index 0 is the central bank
    bonds::Vector{Tuple{Int,Float64}} = Tuple{Int,Float64}[]
    labor_demand::Good = Good()
    workforce::Vector{LaborContract} = LaborContract[]
    taxes::FlowRec = FlowRec()
    obs::Vector{Float64} = Float64[]
end

"State of the central bank (`CentralBank`)"
Base.@kwdef mutable struct CBState <: AgentState
    # scenario variables
    B_CB_t::Float64 = 0.0
    CA_t::Float64 = 0.0
    R_t::Float64 = 0.0
    gov_account::Float64 = 0.0
    pi_CB::Float64 = 0.0
    # internal state
    B_CB::Float64 = 0.0
    cash_advances::Vector{Float64} = Float64[]   # by bank index
    profits::Float64 = 0.0              # not transferred (only without government)
    pi_CB_t::Float64 = 0.0
    obs::Vector{Float64} = Float64[]
end

const Employer = Union{CGState,KGState,GovState}

"""
    State(s)

The Ark component of an agent: an immutable wrapper of its mutable state
`s` (Ark stores mutable components only with `allow_mutable`, which
ABMEcoSim.jl does not pass to the world). Each agent gets its own copy of
the prototype state.
"""
struct State{S<:AgentState}
    s::S
end

#################################
### Observed variables (snapshot at the end of the step)
#################################

"The observed variables of each agent type (`observed: true` in scenarios.json)"
const OBSERVED = Dict{Type,Tuple}(
    HHState => (:unemployed, :labor_qnt, :hourly_wage, :wd_ht, :wd_ht_1, :u_ht_n, :pe_ht,
                :pe_ht_1, :cash, :div_ht, :int_ht, :dole_ht, :income, :yd_ht, :T_ht,
                :demand_qnt, :c_ht),
    CGState => (:Se_ct, :kc_t, :pk_ct, :W_ct, :mu_ct, :cash, :ud_ct, :desired_output, :Ndc_t,
                :N_ct, :p_ct, :uc_ct, :Sq_ct, :invq_ct, :R_ct, :C_ct, :pi_ct, :r_ct, :g_ct,
                :div_ct, :i_ct, :I_ct, :id_ct, :Id_ct_e, :age_kt, :T_ct, :OCF_ct, :Id_ct,
                :LD_ct, :new_loans, :L_ct),
    KGState => (:Se_kt, :W_kt, :mu_kt, :cash, :desired_output, :Ndc_t, :N_kt, :p_kt, :uc_kt,
                :Sq_kt, :invq_kt, :R_kt, :C_kt, :pi_kt, :T_kt, :div_kt, :OCF_kt, :Id_kt,
                :LD_kt, :new_loans, :L_kt),
    BankState => (:NW_bt, :il_bt, :id_bt, :L_bt, :D_bt, :R_bt, :B_bt, :CA_bt, :CR_bt, :LR_bt,
                  :pi_bt, :T_bt, :div_bt, :n_clients, :loans_granted),
    GovState => (:account, :T_t, :pi_CB, :yg_t, :W_gt, :U_t, :UD_t, :G_t, :Gb_t, :B_t,
                 :delta_B_t, :Ndc_t, :N_gt, :labor_qnt),
    CBState => (:B_CB_t, :CA_t, :R_t, :gov_account, :pi_CB),
)

"""
    snapshot!(state)

Copies the observed variables of an agent into its snapshot (`obs`), read by
the observers at the sampling of the period. Python's agents are observed at
the end of their own step, so the values written are those of that moment
(e.g. the cash of a household before it buys goods in the market).
"""
@generated function snapshot!(s::T) where {T<:AgentState}
    names = OBSERVED[T]
    body = [:(@inbounds obs[$i] = Float64(getfield(s, $(QuoteNode(n))))) for (i, n) in enumerate(names)]
    return quote
        obs = s.obs
        length(obs) == $(length(names)) || resize!(obs, $(length(names)))
        $(body...)
        return nothing
    end
end
