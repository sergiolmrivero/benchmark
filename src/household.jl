# Household (port of agents/household.py): worker, consumer and depositor
# (Caiani et al., 2016, section 5).

#################################
### Initial values (create_initial_values)
#################################

"""
The internal state at the start of a run, from the scenario variables
(`Household.new_run` + `create_initial_values`).
"""
function hh_initialize!(h::HHState)
    h.periods = 0
    h.div_received = 0.0
    h.acct.cash = h.cash
    h.acct.bank = 0
    h.acct.slot = 0
    h.acct.owner = h
    h.consumption_good.qty, h.consumption_good.price = h.demand_qnt, h.pe_ht
    h.labor_qnt = 0.0
    h.offered_labor.qty, h.offered_labor.price = 0.0, h.wd_ht
    h.labor_contracted.qty, h.labor_contracted.price = 0.0, h.wd_ht
    h.purchases.qty, h.purchases.price = 0.0, 0.0
    reset!(h.interest)
    reset!(h.dole_flow)
    h.unemployed && is_unemployed!(h)
    return nothing
end

#################################
### Step
#################################

"`Household.step`"
function hh_step!(h::HHState, eco, rng)
    register_dividends!(h, eco)
    hh_expectations!(h, eco)
    compute_reservation_wage!(h, eco, rng)
    check_if_unemployed!(h, eco)
    calculate_income!(h, eco)
    demand_goods!(h, eco)
    h.T_ht = pay_tax!(eco, h, hh_taxes(eco.p, h.income))
    select_deposit_bank!(h, eco, rng)
    # update_observed_vars
    h.demand_qnt = h.consumption_good.qty
    h.labor_qnt = h.labor_contracted.qty
    h.cash = h.acct.cash
    return nothing
end

"Dividends, interest and dole received in the last period (the scenario values in the first one)"
function register_dividends!(h::HHState, eco)
    if h.periods > 0
        h.div_ht = h.div_received
        h.int_ht = flow(h.interest, eco.step - 1)
        h.dole_ht = flow(h.dole_flow, eco.step - 1)
    end
    h.div_received = 0.0
    h.periods += 1
end

"`create_expectations`: price paid in the last period; adaptive expected price"
function hh_expectations!(h::HHState, eco)
    bought = h.purchases
    h.periods > 1 && (h.c_ht = bought.qty)
    bought.qty > 0 && (h.pe_ht_1 = bought.price)
    bought.qty, bought.price = 0.0, 0.0
    h.pe_ht = zet(eco.p, h.pe_ht_1, h.pe_ht)
end

"`compute_reservation_wages` (unemployment rate of the last labor market)"
function compute_reservation_wage!(h::HHState, eco, rng)
    h.wd_ht_1 = h.wd_ht
    h.wd_ht = reservation_wage(eco.p, rng, h.wd_ht_1, h.u_ht_n, eco.labor.unemployment_rate)
end

"`check_if_unemployed`: without contracts the household is unemployed; the free capacity is offered"
function check_if_unemployed!(h::HHState, eco)
    h.unemployed = h.labor_contracted.qty <= 0
    h.unemployed && (h.u_ht_n += 1)
    offer_labor!(h, eco)
end

"`offer_labor`: the free labor capacity at the reservation wage"
function offer_labor!(h::HHState, eco)
    h.labor_qnt = h.labor_contracted.qty
    free = h.labor_capacity - h.labor_contracted.qty
    free <= 0 && return nothing
    h.offered_labor.qty = free
    h.offered_labor.price = h.wd_ht
    push!(eco.labor.offers, h)
    return nothing
end

@doc raw"""
Gross income (5.3): wages, interest on deposits and dividends; disposable
income (5.4), see [`disposable_income`](@ref).

```math
y_{h,t} = w_{h,t} N_{h,t} + i_{d,t-1} D_{h,t-1} + Div_{h,t-1}
```
"""
function calculate_income!(h::HHState, eco)
    h.income = value(h.labor_contracted) + h.int_ht + h.div_ht
    h.yd_ht = disposable_income(eco.p, h.income, h.dole_ht)
end

"`demand_goods`: the quantity that the income and wealth buy at the expected price"
function demand_goods!(h::HHState, eco)
    calculate_income!(h, eco)
    h.demand_qnt = consumption_demand(eco.p, h.yd_ht, h.acct.cash, h.pe_ht)
    h.consumption_good.qty = h.demand_qnt
    h.consumption_good.price = h.pe_ht
    push!(eco.cg_market.demands, h)
end

#################################
### Called by others
#################################

"`receive_dole`: the government paid the dole in the period"
receive_dole!(h::HHState, amount, step) = (h.acct.cash += amount; record!(h.dole_flow, amount, step); nothing)

"`receive_dividends`: dividends distributed by the CG market"
function receive_dividends!(h::HHState, amount, eco)
    h.acct.cash += amount
    h.div_received += amount
    transfer!(eco.accounts, :profits, nothing, h, amount)
end

"`got_job`: a labor contract (joined with the labor already contracted)"
function got_job!(h::HHState, qty, price)
    h.unemployed = false
    h.u_ht_n = 0.0
    h.hourly_wage = price
    c = h.labor_contracted
    total = c.qty + qty
    total > 0 && (c.price = (c.price * c.qty + price * qty) / total)
    c.qty = total
    h.labor_qnt = c.qty
    return nothing
end

"`lost_job`: an employer ended a contract"
function lost_job!(h::HHState, qty)
    h.labor_contracted.qty -= qty
    h.labor_contracted.qty <= 1e-12 && is_unemployed!(h)
    h.labor_qnt = h.labor_contracted.qty
    return nothing
end

"`is_unemployed`: no labor contracted"
is_unemployed!(h::HHState) = (h.unemployed = true; h.labor_contracted.qty = 0.0; nothing)

"`add_consumption_goods`: goods bought (average price weighted by quantity)"
function add_consumption_goods!(h::HHState, qty, price)
    b = h.purchases
    total = b.qty + qty
    total > 0 && (b.price = (b.price * b.qty + price * qty) / total)
    b.qty = total
    return nothing
end
