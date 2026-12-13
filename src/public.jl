# Banks, government and central bank (port of agents/bank.py and
# agents/government.py; Caiani et al., 2016, sections 4, 6 and 7).
#
# Balance sheet of a bank: loans L + bonds B + reserves R = deposits D +
# cash advances CA + net worth NW, so the reserves are computed from the
# identity (`reserves`). The government's account is at the central bank;
# its bonds last one period. The central bank transfers its profits to the
# government when it earns them.

#################################
### Banks
#################################

"Initial values (`Bank.initialize`): net worth from the scenario; clients and bonds come from the credit market"
function bank_initialize!(b::BankState, index::Int)
    b.index = index
    b.NW = b.NW_bt
    empty!(b.clients)
    b.interest_paid = 0.0
    b.new_loans = 0.0
    reset!(b.interest)
    return nothing
end

@doc raw"""
`Bank.step`: profits (interest received in the last period on loans and
bonds, ``INT^{rec}``, minus the interest paid on deposits and cash advances), taxes, dividends and interest
rates (4.2-4.3, 4.6); negative reserves are covered by a cash advance.

```math
\pi_{b,t} = INT^{rec}_{b,t-1} - i_{d,b,t} \sum_x \max(D_{x,t}, 0) - i_A CA_{b,t-1},
\qquad CA_{b,t} = \max(0, -R_{b,t})
```
"""
function bank_step!(b::BankState, eco, rng)
    p = eco.p
    repay_cash_advances!(b, eco)
    # interest on deposits (on the positive cash of the clients)
    rate = b.id_bt
    for a in b.clients
        if a.cash > 0
            interest = rate * a.cash
            receive_interest!(a.owner, interest, eco.step)
            transfer!(eco.accounts, :dep_interest, b, a.owner, interest)
            b.NW -= interest
            b.interest_paid += interest
        end
    end
    # profits: interest received in the last period - interest paid now
    # NOTE (python): in period 0 nothing was received, so the profits are
    # minus the interest paid on deposits (no taxes or dividends)
    received = eco.step > 0 ? flow(b.interest, eco.step - 1) : 0.0
    b.pi_bt = received - b.interest_paid
    b.interest_paid = 0.0
    # taxes
    b.T_bt = bank_taxes(p, b.pi_bt)
    if b.T_bt > 0
        b.NW -= b.T_bt
        receive_tax!(eco.gov, b.T_bt, eco.step)
        transfer!(eco.accounts, :taxes, b, eco.gov, b.T_bt)
    else
        b.T_bt = 0.0
    end
    # dividends, through the CG market
    b.div_bt = bank_dividends(p, b.pi_bt)
    if b.div_bt > 0
        b.NW -= b.div_bt
        eco.cg_market.dividends_pool += b.div_bt
        dividends!(eco.accounts, b, b.div_bt)
    else
        b.div_bt = 0.0
    end
    # interest rates on loans (4.2) and deposits (4.6)
    il_avg = eco.credit.avg_il
    il_avg == 0 && (il_avg = b.il_bt)
    b.CR_bt = capital_ratio(b.NW, b.L_bt)
    b.il_bt = max(loan_rate(p, rng, il_avg, b.CR_bt), b.id_bt)
    d = deposits(b)
    b.LR_bt = liquidity_ratio(reserves(b, d), d)
    b.id_bt = min(deposit_rate(p, rng, b.id_bt, b.LR_bt), b.il_bt)
    # negative reserves are covered by a cash advance
    r = reserves(b)
    if r < 0
        b.CA_bt += -r
        eco.cb.cash_advances[b.index] += -r
    end
    # update_observed_vars (ratios without loans or deposits: NaN)
    d = deposits(b)
    b.D_bt = d
    b.R_bt = reserves(b, d)
    b.NW_bt = b.NW
    b.CR_bt = capital_ratio(b.NW, b.L_bt)
    b.LR_bt = liquidity_ratio(b.R_bt, d)
    isinf(b.CR_bt) && (b.CR_bt = NaN)
    isinf(b.LR_bt) && (b.LR_bt = NaN)
    b.n_clients = length(b.clients)
    b.loans_granted = b.new_loans
    b.new_loans = 0.0
    return nothing
end

@doc raw"""
Cash advances of the last period are repaid with interest ``i_A`` (a profit
of the central bank).

```math
\text{interest}_{b,t} = i_A\, CA_{b,t-1}
```
"""
function repay_cash_advances!(b::BankState, eco)
    b.CA_bt > 0 || return nothing
    interest = eco.p.i_a * b.CA_bt
    b.NW -= interest
    b.interest_paid += interest
    cb = eco.cb
    cb.cash_advances[b.index] -= b.CA_bt
    cb.cash_advances[b.index] <= 1e-9 && (cb.cash_advances[b.index] = 0.0)
    transfer_profits!(cb, interest, eco)
    transfer!(eco.accounts, :adv_interest, b, cb, interest)
    b.CA_bt = 0.0
    return nothing
end

"`Bank.bond_demand`: reserves above the target, not counting the cash advances"
function bank_bond_demand(b::BankState, p)
    d = deposits(b)
    return bond_demand(p, reserves(b, d) - b.CA_bt, d)
end

#################################
### Government
#################################

"""
Initial values (`Government.initialize`): its account, the labor force (the
labor capacity of the households) and the labor demand g N.
"""
function gov_initialize!(g::GovState, eco)
    g.cash = g.account
    g.cb_profits_received = 0.0
    g.B_t_1 = 0.0
    empty!(g.bonds)
    empty!(g.workforce)
    reset!(g.taxes)
    g.labor_force = sum((h.labor_capacity for h in eco.households); init=0.0)
    g.Ndc_t = public_employment(eco.p, g.labor_force)
    g.labor_demand.qty, g.labor_demand.price = g.Ndc_t, labor_market_wage(eco)
    return nothing
end

"`Government.average_wage`: the average wage of the labor market (1 without it)"
labor_market_wage(eco) = (w = eco.labor.avg_wage; w == 0 || isnan(w) ? 1.0 : w)

total_bonds(g::GovState) = sum((a for (_, a) in g.bonds); init=0.0)

@doc raw"""
`Government.step`: wages (6.6), dole (6.7), income (6.3), expenditure (6.9),
budget balance (6.10), public employment (6.4-6.5) and bonds (6.11).

```math
GB_t = y_{g,t} - G_t
```
"""
function gov_step!(g::GovState, eco, rng)
    p = eco.p
    # balance accumulated since the last step (taxes, CB profits)
    g.account = g.cash
    g.B_t_1 = total_bonds(g)
    repay_bonds!(g, eco)
    g.pi_CB = g.cb_profits_received
    g.cb_profits_received = 0.0
    # wages (6.6) and dole (6.7)
    g.W_gt = labor_costs(g)
    pay_wages!(g, eco)
    pay_dole!(g, eco)
    # taxes of the last period (6.1), budget (6.3, 6.9, 6.10)
    eco.step > 0 && (g.T_t = flow(g.taxes, eco.step - 1))
    g.yg_t = gov_income(g.T_t, g.pi_CB)
    g.G_t = gov_expenditure(p, g.W_gt, g.UD_t, g.B_t_1)
    g.Gb_t = g.yg_t - g.G_t
    # workforce: turnover (6.5), then the labor missing to reach g N (6.4)
    lay_off_from_turnover!(g, p.upsilon, rng)
    g.Ndc_t = public_employment(p, g.labor_force)
    gap = g.Ndc_t - employed_labor(g)
    g.labor_demand.price = labor_market_wage(eco)
    if gap > 0
        g.labor_demand.qty = gap
    else
        g.labor_demand.qty = 0.0
        gap < 0 && lay_off_labor!(g, -gap, rng)
    end
    push!(eco.labor.demands, g)
    issue_bonds!(g, eco)
    # update_observed_vars
    g.B_t = total_bonds(g)
    g.N_gt = length(g.workforce)
    g.labor_qnt = employed_labor(g)
    return nothing
end

@doc raw"""
The bonds of the last period are repaid with interest ``i_B``.

```math
\text{payment}_t = (1 + i_B)\, B_{t-1}
```
"""
function repay_bonds!(g::GovState, eco)
    for (holder, amount) in g.bonds
        interest = eco.p.i_b * amount
        g.cash -= amount + interest
        if holder == 0
            cb = eco.cb
            transfer!(eco.accounts, :bond_interest, g, cb, interest)
            cb.B_CB -= amount
            transfer_profits!(cb, interest, eco)
        else
            b = eco.banks[holder]
            transfer!(eco.accounts, :bond_interest, g, b, interest)
            b.B_bt -= amount
            b.NW += interest
            record!(b.interest, interest, eco.step)
        end
    end
    empty!(g.bonds)
    return nothing
end

@doc raw"""
`pay_dole`: ``\omega`` × average wage (6.7) to each of the ``U_t`` households
without labor contracts.

```math
UD_t = \omega\, \bar{W}_t\, U_t
```
"""
function pay_dole!(g::GovState, eco)
    d = dole(eco.p, labor_market_wage(eco))
    n = 0
    for h in eco.households
        if h.labor_contracted.qty <= 0
            g.cash -= d
            receive_dole!(h, d, eco.step)
            transfer!(eco.accounts, :dole, g, h, d)
            n += 1
        end
    end
    g.U_t = n
    g.UD_t = d * n
    return nothing
end

@doc raw"""
`issue_bonds` (6.11): new bonds cover the negative balance of the account
``M_{g,t}``; the banks buy them with their reserves above the target (pro
rata), the central bank buys the rest.

```math
\begin{aligned}
B_t &= \max(0, -M_{g,t}), \qquad \Delta B_t = B_t - B_{t-1} \\
B_{b,t} &= B^D_{b,t} \min\left(1, \frac{B_t}{\sum_b B^D_{b,t}}\right), \qquad
B_{CB,t} = B_t - \sum_b B_{b,t}
\end{aligned}
```
"""
function issue_bonds!(g::GovState, eco)
    amount = max(0.0, -g.cash)
    empty!(g.bonds)
    if amount > 0
        demands = [bank_bond_demand(b, eco.p) for b in eco.banks]
        total = sum(demands; init=0.0)
        share = total > 0 ? min(1.0, amount / total) : 0.0
        sold = 0.0
        for (b, demand) in zip(eco.banks, demands)
            bought = demand * share
            if bought > 0
                b.B_bt += bought
                push!(g.bonds, (b.index, bought))
                sold += bought
            end
        end
        rest = amount - sold
        if rest > 0
            eco.cb.B_CB += rest
            push!(g.bonds, (0, rest))
        end
        g.cash += amount
    end
    g.delta_B_t = amount - g.B_t_1
    return nothing
end

#################################
### Central bank
#################################

function cb_initialize!(cb::CBState, nbanks::Int)
    cb.B_CB = 0.0
    cb.cash_advances = zeros(nbanks)
    cb.profits = 0.0
    cb.pi_CB_t = 0.0
    return nothing
end

"`transfer_profits`: the profits go to the government (6.3) when they are earned"
function transfer_profits!(cb::CBState, amount, eco)
    cb.pi_CB_t += amount
    g = eco.gov
    g.cash += amount
    g.cb_profits_received += amount
    transfer!(eco.accounts, :cb_profits, cb, g, amount)
    return nothing
end

"`CentralBank.step`: it records its balance sheet"
function cb_step!(cb::CBState, eco, rng)
    cb.pi_CB = cb.pi_CB_t
    cb.pi_CB_t = 0.0
    cb.B_CB_t = cb.B_CB
    cb.CA_t = sum(cb.cash_advances; init=0.0)
    cb.R_t = sum((reserves(b) for b in eco.banks); init=0.0)
    cb.gov_account = eco.gov.account
    return nothing
end
