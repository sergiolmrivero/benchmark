# Consumption-good firm (port of agents/cgfirm.py; Caiani et al., 2016,
# section 2).

#################################
### Initial values (create_initial_values)
#################################

"""
The state at the start of a run (`CGFirm.new_run_state` +
`create_initial_values`): kappa vintages with the ages 0 ... kappa-1 of the
steady state, the vintage of age a bought at pk_ct / (1 + g_ss)^(a+1);
utilization, labor demand, unit cost and price from the scenario values;
inventories nu Se; production and sales equal to Se (sales at the price of
the last period).
"""
function cg_initialize!(c::CGState, p)
    c.periods = 0
    c.sales_qnt = c.sales_value = 0.0
    c.investment_qnt = c.investment_value = 0.0
    c.acct.cash = c.cash
    c.acct.bank = 0
    c.acct.slot = 0
    c.acct.owner = c
    empty!(c.workforce)
    empty!(c.loans)
    reset!(c.interest)
    c.principal_paid = 0.0
    c.delta_inventory = 0.0
    c.Se_ct_1 = c.Se_ct

    kappa = p.kappa
    growth = 1 + p.g_ss
    empty!(c.vintages)
    for age in 0:kappa-1
        push!(c.vintages, Vintage(c.kc_t / kappa, c.pk_ct * growth^(-(age + 1)), age))
    end
    c.K_ct.qty, c.K_ct.price = c.kc_t, c.pk_ct
    c.K_demand.qty, c.K_demand.price = 0.0, c.pk_ct
    c.id_ct = 0.0
    c.Id_ct_e = 0.0

    c.ud_ct = udct(p, c.Se_ct, c.K_ct.qty)
    c.Ndc_t = ndct(p, c.K_ct.qty, c.ud_ct)
    c.Ndc_t_1 = c.Ndc_t
    c.uc_ct = uvc(c.W_ct, c.Ndc_t, c.Se_ct)
    price = pt(c.mu_ct, c.W_ct, c.Ndc_t, c.Se_ct)
    inventory = p.nu * c.Se_ct
    c.inv_ct.qty, c.inv_ct.price = inventory, price
    c.inv_ct_1.qty, c.inv_ct_1.price = inventory, price
    c.inv_q_last = (1 + p.nu) * c.Se_ct
    c.yd_ct.qty, c.yd_ct.price = c.Se_ct, price
    c.y_ct.qty, c.y_ct.price = c.Se_ct, price
    c.S_ct.qty, c.S_ct.price = c.Se_ct, price / growth

    c.r_ct = p.r_bar
    c.LD_ct = 0.0
    c.new_loans = 0.0
    c.D_end = c.cash - value(c.S_ct)
    c.labor_demand.qty, c.labor_demand.price = c.Ndc_t, c.W_ct
    return nothing
end

#################################
### Step
#################################

"`CGFirm.step`"
function cg_step!(c::CGState, eco, rng)
    p = eco.p
    c.periods > 0 && cg_register_sales!(c)
    c.periods += 1
    update_capital_stock!(c, p)

    # expectations, desired output, utilization
    c.Se_ct_1 = c.Se_ct
    c.Se_ct = zet(p, c.S_ct.qty, c.Se_ct_1)
    c.yd_ct.qty = ydt(p, c.Se_ct, c.inv_ct_1.qty)
    c.ud_ct = udct(p, c.yd_ct.qty, c.K_ct.qty)

    cg_labor_demand!(c, eco, rng)
    push!(eco.labor.demands, c)
    cg_set_price!(c, p, rng)
    c.g_ct = desired_growth(p, c.r_ct, c.ud_ct)             # profit rate of the last period
    cg_investment_demand!(c, eco)

    # credit (2.28) and loans
    c.LD_ct = credit_demand(p, c.Id_ct_e, c.div_ct, c.W_ct, c.Ndc_t, c.OCF_ct, c.D_end)
    select_lending_bank!(c, c.LD_ct, eco, rng)

    # production, costs, offer
    c.y_ct.qty = c.yd_ct.qty
    c.inv_ct_1.qty = c.inv_ct.qty
    c.inv_ct.price = c.y_ct.price
    c.inv_ct.qty += c.y_ct.qty
    Ck = capital_costs(c, p.kappa)
    c.C_ct = labor_costs(c) + loan_costs(c) + Ck
    push!(eco.cg_market.offers, c)

    cg_revenue!(c, eco)
    cg_profits!(c, eco, Ck)
    # the capital goods are bought (and paid) in the matching of the KG market
    pay_loans!(c, eco)
    pay_wages!(c, eco)
    c.T_ct = pay_tax!(eco, c, cg_taxes(p, c.pi_ct))
    distribute_dividends!(c, eco, p.tau_c)
    select_deposit_bank!(c, eco, rng)
    cg_observed_vars!(c)
    return nothing
end

"`register_sales`: sales and investment of the last period"
function cg_register_sales!(c::CGState)
    c.S_ct.qty = c.sales_qnt
    c.sales_qnt > 0 && (c.S_ct.price = c.sales_value / c.sales_qnt)
    c.sales_qnt = c.sales_value = 0.0
    c.i_ct = c.investment_qnt
    c.I_ct = c.investment_value
    c.investment_qnt = c.investment_value = 0.0
end

"`update_capital_stock`: the capital used for kappa periods is scrapped"
function update_capital_stock!(c::CGState, p)
    remove_expired_capital!(c, p.kappa)
    q = capital_quantity(c)
    c.K_ct.qty = q
    q > 0 && (c.K_ct.price = capital_value(c) / q)
end

"`compute_labor_demand`: turnover, then hiring or laying off the difference to u K / l_k"
function cg_labor_demand!(c::CGState, eco, rng)
    lay_off_from_turnover!(c, eco.p.upsilon, rng)
    c.Ndc_t_1 = c.Ndc_t
    c.Ndc_t = ndct(eco.p, c.K_ct.qty, c.ud_ct)
    c.delta_N_ct = c.Ndc_t - employed_labor(c)
    if c.delta_N_ct > 0
        c.labor_demand.qty = c.delta_N_ct
    else
        c.labor_demand.qty = 0.0
        c.delta_N_ct < 0 && lay_off_labor!(c, -c.delta_N_ct, rng)
    end
end

"`set_output_price`: mark-up and price over the expected unit labor cost"
function cg_set_price!(c::CGState, p, rng)
    c.mu_ct_1 = c.mu_ct
    c.mu_ct = muxt(p, rng, c.mu_ct_1, c.inv_ct_1.qty, c.S_ct.qty)
    if c.yd_ct.qty > 0
        c.uc_ct = uvc(c.W_ct, c.Ndc_t, c.yd_ct.qty)
        c.y_ct.price = pt(c.mu_ct, c.W_ct, c.Ndc_t, c.yd_ct.qty)
    end
end

"Price of capital goods expected: the KG market price of the last period"
expected_capital_price(c::CGState, eco) =
    (x = eco.kg_market.expected_price; (isnan(x) || x == 0) ? c.K_ct.price : x)

"`compute_demand_of_K_goods` (2.26-2.27) and `choose_K_supplier`"
function cg_investment_demand!(c::CGState, eco)
    pk_e = expected_capital_price(c, eco)
    c.id_ct = real_investment(c.g_ct, c.K_ct.qty, expiring_capital(c, eco.p.kappa))
    c.Id_ct_e = c.id_ct * pk_e
    c.K_demand.qty = c.id_ct
    c.K_demand.price = pk_e
    c.id_ct > 0 && push!(eco.kg_market.demands, c)
end

"`compute_total_revenue`: sales of the last period + interest + change in inventories at unit cost"
function cg_revenue!(c::CGState, eco)
    sales = value(c.S_ct)
    c.delta_inventory = c.uc_ct * (c.inv_ct.qty - c.inv_q_last)
    c.inv_q_last = c.inv_ct.qty
    eco.step > 0 && (c.Id_ct = flow(c.interest, eco.step - 1))
    c.R_ct = revenue(sales, c.Id_ct, c.delta_inventory)
end

@doc raw"""
`compute_total_profits`: profits (revenue minus the costs of labor, interest
on loans and amortization of the capital), OCF (2.23) and the rate of return
(2.24).

```math
\pi_{c,t} = R_{c,t} - C_{c,t}, \qquad
C_{c,t} = W_{c,t} N_{c,t} + \sum_j i_{l,j} L_{c,j} + C^K_{c,t}
```
"""
function cg_profits!(c::CGState, eco, Ck)
    p = eco.p
    c.pi_ct = c.R_ct - c.C_ct
    c.OCF_ct = cg_ocf(p, c.pi_ct, Ck, c.delta_inventory, total_principal_due(c))
    c.r_ct = profit_rate(c.OCF_ct, capital_book_value(c, p.kappa))
    internal_flow!(eco.accounts, :inventories, c, c.delta_inventory)
    internal_flow!(eco.accounts, :amortization, c, -Ck)
end

"""
`distribute_dividends` (2.21/3.19): a share rho of the profits after taxes,
limited to the cash (without the new credit above the repayments), paid to
the households through the CG market.
"""
function distribute_dividends!(s::FirmState, eco, tau)
    available = s.acct.cash - net_new_credit(s)
    div = dividends(eco.p, profits(s), tau, available)
    set_dividends!(s, div)
    if div > 0
        s.acct.cash -= div
        eco.cg_market.dividends_pool += div
        dividends!(eco.accounts, s, div)
    end
end
profits(c::CGState) = c.pi_ct
profits(k::KGState) = k.pi_kt
set_dividends!(c::CGState, d) = (c.div_ct = d)
set_dividends!(k::KGState, d) = (k.div_kt = d)

"`update_observed_vars`; the capital is one period older at the end of the period"
function cg_observed_vars!(c::CGState)
    c.desired_output = c.yd_ct.qty
    c.kc_t = c.K_ct.qty
    c.pk_ct = c.K_ct.price
    c.N_ct = length(c.workforce)
    w = average_wage(c)
    isnan(w) || (c.W_ct = w)
    c.Sq_ct = c.S_ct.qty
    c.p_ct = c.y_ct.price
    c.invq_ct = c.inv_ct.qty
    c.cash = c.acct.cash
    c.L_ct = outstanding_loans(c)
    c.age_kt = average_capital_age(c)
    # deposits at the end of the period (2.28), without the investment paid in the KG market
    c.D_end = c.cash - c.Id_ct_e
    age_capital!(c)
end

#################################
### Called by the markets
#################################

"Sale of consumption goods (`got_partial_contract`)"
cg_sold!(c::CGState, qty, price) = (c.sales_qnt += qty; c.sales_value += qty * price; nothing)

"`add_to_capital_stock` + `got_capital`: a new vintage, used from the next period"
function got_capital!(c::CGState, qty, price)
    push!(c.vintages, Vintage(qty, price, 0))
    c.investment_qnt += qty
    c.investment_value += qty * price
    return nothing
end
