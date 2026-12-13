# Capital-good firm (port of agents/kgfirm.py; Caiani et al., 2016,
# section 3). KG firms produce with labor only and sell capital goods to the
# CG firms in the KG market.

"""
The state at the start of a run (`KGFirm.new_run_state` +
`create_initial_values`): labor demand, unit cost and price from Se, W and
mu; inventories nu Se; production and sales equal to Se (sales at the price
of the last period).
"""
function kg_initialize!(k::KGState, p)
    k.periods = 0
    k.sales_qnt = k.sales_value = 0.0
    k.acct.cash = k.cash
    k.acct.bank = 0
    k.acct.slot = 0
    k.acct.owner = k
    empty!(k.workforce)
    empty!(k.loans)
    reset!(k.interest)
    k.principal_paid = 0.0
    k.delta_inventory = 0.0
    k.OCF_ct = 0.0
    k.Se_kt_1 = k.Se_kt
    k.Ndc_t = ndkt(p, k.Se_kt)
    k.uc_kt = k.Se_kt > 0 ? uvc(k.W_kt, k.Ndc_t, k.Se_kt) : 0.0
    price = pt(k.mu_kt, k.W_kt, k.Ndc_t, k.Se_kt)
    inventory = p.nu * k.Se_kt
    k.inv_kt.qty, k.inv_kt.price = inventory, price
    k.inv_kt_1.qty, k.inv_kt_1.price = inventory, price
    k.inv_q_last = (1 + p.nu) * k.Se_kt
    k.yd_kt.qty, k.yd_kt.price = k.Se_kt, price
    k.y_kt.qty, k.y_kt.price = k.Se_kt, price
    k.S_kt.qty, k.S_kt.price = k.Se_kt, price / (1 + p.g_ss)
    k.labor_demand.qty, k.labor_demand.price = k.Ndc_t, k.W_kt
    k.LD_kt = 0.0
    k.new_loans = 0.0
    k.D_end = k.cash - value(k.S_kt)
    return nothing
end

@doc raw"""
`KGFirm.step`: expectations (3.1), desired output (3.2), labor demand (3.3),
mark-up and price (3.7-3.9), credit (3.22); costs (3.10), revenue (3.13),
profits (3.17), taxes (3.18), dividends (3.19) and OCF (3.21).

```math
C_{k,t} = W_{k,t} N_{k,t} + \sum_j i_{l,j} L_{k,j}, \qquad
\pi_{k,t} = R_{k,t} - C_{k,t}
```
"""
function kg_step!(k::KGState, eco, rng)
    p = eco.p
    if k.periods > 0          # register_sales: sales of the last period (3.6)
        k.S_kt.qty = k.sales_qnt
        k.sales_qnt > 0 && (k.S_kt.price = k.sales_value / k.sales_qnt)
        k.sales_qnt = k.sales_value = 0.0
    end
    k.periods += 1

    # expected sales (3.1) and desired output (3.2)
    k.Se_kt_1 = k.Se_kt
    k.Se_kt = zet(p, k.S_kt.qty, k.Se_kt_1)
    k.yd_kt.qty = ydt(p, k.Se_kt, k.inv_kt_1.qty)

    # labor demand (3.3-3.5): turnover, then hiring or laying off
    lay_off_from_turnover!(k, p.upsilon, rng)
    k.Ndc_t = ndkt(p, k.yd_kt.qty)
    k.delta_N_kt = k.Ndc_t - employed_labor(k)
    if k.delta_N_kt > 0
        k.labor_demand.qty = k.delta_N_kt
    else
        k.labor_demand.qty = 0.0
        k.delta_N_kt < 0 && lay_off_labor!(k, -k.delta_N_kt, rng)
    end
    push!(eco.labor.demands, k)

    # mark-up (3.7-3.8) and price (3.9)
    k.mu_kt = muxt(p, rng, k.mu_kt, k.inv_kt_1.qty, k.S_kt.qty)
    if k.yd_kt.qty > 0
        k.uc_kt = uvc(k.W_kt, k.Ndc_t, k.yd_kt.qty)
        k.y_kt.price = pt(k.mu_kt, k.W_kt, k.Ndc_t, k.yd_kt.qty)
    end

    # credit demand (3.22) and loans
    k.LD_kt = credit_demand(p, 0.0, k.div_kt, k.W_kt, k.Ndc_t, k.OCF_kt, k.D_end)
    select_lending_bank!(k, k.LD_kt, eco, rng)

    # production; costs (3.10): wages + interest
    k.y_kt.qty = k.yd_kt.qty
    k.inv_kt_1.qty = k.inv_kt.qty
    k.inv_kt.price = k.y_kt.price
    k.inv_kt.qty += k.y_kt.qty
    k.C_kt = labor_costs(k) + loan_costs(k)
    push!(eco.kg_market.offers, k)

    # revenues (3.13), profits (3.17), OCF (3.21)
    sales = value(k.S_kt)
    k.delta_inventory = k.uc_kt * (k.inv_kt.qty - k.inv_q_last)
    k.inv_q_last = k.inv_kt.qty
    eco.step > 0 && (k.Id_kt = flow(k.interest, eco.step - 1))
    k.R_kt = revenue(sales, k.Id_kt, k.delta_inventory)
    k.pi_kt = k.R_kt - k.C_kt
    k.OCF_ct = kg_ocf(p, k.pi_kt, k.delta_inventory, total_principal_due(k))
    k.OCF_kt = k.OCF_ct
    internal_flow!(eco.accounts, :inventories, k, k.delta_inventory)

    pay_loans!(k, eco)
    pay_wages!(k, eco)
    k.T_kt = pay_tax!(eco, k, kg_taxes(p, k.pi_kt))
    distribute_dividends!(k, eco, p.tau_k)
    select_deposit_bank!(k, eco, rng)

    # update_observed_vars
    k.desired_output = k.yd_kt.qty
    k.N_kt = length(k.workforce)
    w = average_wage(k)
    isnan(w) || (k.W_kt = w)
    k.Sq_kt = k.S_kt.qty
    k.p_kt = k.y_kt.price
    k.invq_kt = k.inv_kt.qty
    k.cash = k.acct.cash
    k.L_kt = outstanding_loans(k)
    k.D_end = k.cash
    return nothing
end

"Sale of capital goods (`got_partial_contract`)"
kg_sold!(k::KGState, qty, price) = (k.sales_qnt += qty; k.sales_value += qty * price; nothing)
