# Spaces of the benchmark model (port of spaces/market.py and
# spaces/accounts.py): `AbstractSpace` structs whose fields are the variables
# of spaces_init (set by name and observed), plus the internal state of the
# space (offers, demands, dividends in transit, the ledger of the national
# accounts). Each space is also an Ark resource.
#
# The behavior of the markets (matching, statistics) is in markets.jl and
# of the national accounts in accounts.jl.

#################################
### Goods markets
#################################

"Consumption-good market (`CGMarket`): households buy from CG firms; dividends are paid through it"
Base.@kwdef mutable struct CGMarket <: AbstractSpace
    intensity_of_choice::Float64 = 0.0
    market_type::String = "random"
    market_demand::Float64 = 0.0
    market_supply::Float64 = 0.0
    traded_qnt::Float64 = 0.0
    traded_value::Float64 = 0.0
    avg_price::Float64 = 0.0
    dividends::Float64 = 0.0
    # internal state
    offers::Vector{CGState} = CGState[]
    demands::Vector{HHState} = HHState[]
    dividends_pool::Float64 = 0.0
end

"Capital-good market (`KGMarket`): CG firms buy from KG firms"
Base.@kwdef mutable struct KGMarket <: AbstractSpace
    intensity_of_choice::Float64 = 0.0
    market_type::String = "random"
    market_demand::Float64 = 0.0
    market_supply::Float64 = 0.0
    traded_qnt::Float64 = 0.0
    traded_value::Float64 = 0.0
    avg_price::Float64 = 0.0
    # internal state
    offers::Vector{KGState} = KGState[]
    demands::Vector{CGState} = CGState[]
    expected_price::Float64 = NaN       # NaN: none yet (Python None)
end

"Labor market (`LaborMarket`): households offer labor to the firms and the government"
Base.@kwdef mutable struct LaborMarket <: AbstractSpace
    intensity_of_choice::Float64 = 0.0
    market_type::String = "random"
    market_demand::Float64 = 0.0
    market_supply::Float64 = 0.0
    traded_qnt::Float64 = 0.0
    traded_value::Float64 = 0.0
    avg_price::Float64 = 0.0
    employment::Float64 = 0.0
    unemployment_rate::Float64 = 0.0
    avg_wage::Float64 = 0.0
    # internal state
    offers::Vector{HHState} = HHState[]
    demands::Vector{Employer} = Employer[]
end

#################################
### Credit market
#################################

"""
Credit market (`CreditMarket`): the banks and the central bank, the initial
allocation of deposits, loans and bonds, and the statistics of the period,
with the stock-flow consistency gap `sfc_gap` (must be 0).
"""
Base.@kwdef mutable struct CreditMarket <: AbstractSpace
    avg_il::Float64 = 0.0
    avg_id::Float64 = 0.0
    loans::Float64 = 0.0
    deposits::Float64 = 0.0
    reserves::Float64 = 0.0
    bonds_banks::Float64 = 0.0
    bonds_cb::Float64 = 0.0
    net_worth_banks::Float64 = 0.0
    cash_advances::Float64 = 0.0
    sfc_gap::Float64 = 0.0
end

#################################
### National accounts
#################################

"""
National accounts (`NationalAccounts`): the aggregate balance sheet at the
beginning of each period (`bs__<row>__<sector>`) and the transaction flow
matrix of the previous period (`tfm__<row>__<column>`), see accounts.jl.
"""
Base.@kwdef mutable struct NationalAccounts <: AbstractSpace
    values::Dict{String,Float64} = Dict{String,Float64}()
    period::Int = -1                                   # -1: no period opened
    balance_sheet::Dict{Tuple{Symbol,Symbol},Float64} = Dict{Tuple{Symbol,Symbol},Float64}()
    has_balance_sheet::Bool = false
    flows::Dict{Tuple{Symbol,Symbol},Float64} = Dict{Tuple{Symbol,Symbol},Float64}()
    dividends_paid::Dict{Symbol,Float64} = Dict{Symbol,Float64}()
end

ABMEcoSim.observe_value(s::NationalAccounts, name::String) = get(s.values, name, 0.0)
ABMEcoSim.set_space_var!(s::NationalAccounts, name::String, value) =
    (s.values[name] = Float64(value); nothing)

#################################
### Start of a run: the internal state is emptied
#################################

function ABMEcoSim.start_run!(m::CGMarket, sim)
    empty!(m.offers); empty!(m.demands); m.dividends_pool = 0.0
end
function ABMEcoSim.start_run!(m::KGMarket, sim)
    empty!(m.offers); empty!(m.demands); m.expected_price = NaN
end
ABMEcoSim.start_run!(m::LaborMarket, sim) = (empty!(m.offers); empty!(m.demands); nothing)
function ABMEcoSim.start_run!(a::NationalAccounts, sim)
    a.period = -1
    a.has_balance_sheet = false
    empty!(a.balance_sheet); empty!(a.flows); empty!(a.dividends_paid)
    return nothing
end

#################################
### The economy (registry of a run)
#################################

"""
The agents and spaces of a run, by type (an Ark resource built at the start
of each run): what the Python agents reach through `simulation.agents_by_type`,
their spaces and `Credit_Market.banks`.
"""
mutable struct Economy{P}
    p::P
    step::Int
    households::Vector{HHState}
    cgs::Vector{CGState}
    kgs::Vector{KGState}
    banks::Vector{BankState}
    gov::GovState
    cb::CBState
    cg_market::CGMarket
    kg_market::KGMarket
    labor::LaborMarket
    credit::CreditMarket
    accounts::NationalAccounts
end
