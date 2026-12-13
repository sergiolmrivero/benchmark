# Behavioral equations of the benchmark model (port of agents/equations.py).
#
# Each equation is a pure function of the typed scenario parameters `p`
# (BenchmarkParams) and of its arguments; the random shock FN takes the
# generator explicitly. The name of the Python method is given in each
# docstring (Equations, CGFirmEquations, KGFirmEquations, HHEquations,
# BankEquations, GovernmentEquations), with the equation numbers of
# Caiani et al. (2016) / nd-09.

using Random

#################################
### Common (Equations)
#################################

"`Equations.fn`: adjustment shock, folded normal FN = |N(0, sigma_fn)|"
fn(p, rng::AbstractRNG) = abs(p.sigma_fn * randn(rng))

"`Equations.zet`: adaptive expectation ze_t = ze_{t-1} + lambda (z_t - ze_{t-1})"
zet(p, zt, zet_1) = zet_1 + p.expect_lambda * (zt - zet_1)

"`Equations.ydt`: desired output (2.2/3.2): Se (1 + nu) - inventories (0 if the inventories exceed Se)"
ydt(p, se, inv_1) = inv_1 > se ? 0.0 : se * (1 + p.nu) - inv_1

"`Equations.uvc`: expected unit labor cost W N / y"
uvc(We, Nd, yd) = (We * Nd) / yd

"`Equations.pt`: price (2.8/3.9): (1 + mu) W N / y (1 without desired output)"
pt(mu, We, Nd, yd) = yd == 0 ? 1.0 : (1 + mu) * (We * Nd) / yd

"""
`Equations.muxt`: mark-up (2.6-2.7/3.7-3.8): mu (1 + FN) when the inventories are
at most the desired share (nu) of the sales, mu (1 - FN) otherwise (also
without sales). The shock is always drawn.
"""
function muxt(p, rng, mu, inv_1, s)
    FN = fn(p, rng)
    return (s > 0 && inv_1 / s <= p.nu) ? mu * (1 + FN) : mu * (1 - FN)
end

#################################
### Consumption-good firms (CGFirmEquations)
#################################

"""
`CGFirmEquations.udct`: rate of capacity utilization min(1, y^D / (K mu_K)).
NOTE (python): Python divides by zero without capital; here 0 is returned.
"""
udct(p, yd, K) = K > 0 ? min(1.0, yd / (K * p.mu_k)) : 0.0

"`CGFirmEquations.ndct`: labor demand u K / l_k (2.4)"
ndct(p, K, ud) = K == 0 ? 0.0 : ud * (K / p.l_k)

"`CGFirmEquations.g_ct`: desired growth (2.25): gamma_1 (r - r̄)/r̄ + gamma_2 (u - ū)/ū"
desired_growth(p, r, ud) = p.gamma_1 * ((r - p.r_bar) / p.r_bar) + p.gamma_2 * ((ud - p.u_bar) / p.u_bar)

"`CGFirmEquations.r_ct`: rate of return (2.24): OCF / book value of the capital"
profit_rate(OCF, book_value) = book_value > 0 ? OCF / book_value : 0.0

"`CGFirmEquations.i_ct`: real investment demand (2.26): max(0, g K + expiring capital)"
real_investment(g, K, expiring) = max(0.0, g * K + expiring)

"`CGFirmEquations.R_ct`: revenue: sales + interest on deposits + change in inventories"
revenue(sales, interest, delta_inventory) = sales + interest + delta_inventory

"`CGFirmEquations.T_ct` (2.20): max(tau_c pi, 0)"
cg_taxes(p, pi) = max(p.tau_c * pi, 0.0)
"`KGFirmEquations.T_ct` (3.18): max(tau_k pi, 0)"
kg_taxes(p, pi) = max(p.tau_k * pi, 0.0)

"""
`CGFirmEquations.div_ct` (2.21) / `KGFirmEquations.div_ct` (3.19): dividends
max(0, rho pi (1 - tau)), limited to the cash available.
"""
dividends(p, pi, tau, cash) = min(max(0.0, p.rho * pi * (1 - tau)), max(cash, 0.0))

"`CGFirmEquations.OCF_ct` (2.23): pi (1 - tau_c) + Ck - ΔInv - principal repayments"
cg_ocf(p, pi, Ck, delta_inventory, principal) = pi * (1 - p.tau_c) + Ck - delta_inventory - principal
"`KGFirmEquations.OCF_ct` (3.21): pi (1 - tau_k) - ΔInv - principal repayments"
kg_ocf(p, pi, delta_inventory, principal) = pi * (1 - p.tau_k) - delta_inventory - principal

"""
`CGFirmEquations.LD_ct`: credit demand (2.28/3.22):
max(0, I^D + Div^e + sigma W^e N^D - OCF^e - D_{t-1}).
"""
credit_demand(p, Id, div_e, We, Nd, OCF_e, deposits) =
    max(Id + div_e + p.firm_cash_periods * We * Nd - OCF_e - deposits, 0.0)

"`KGFirmEquations.ndkt`: labor demand (3.3): y^D / mu_N"
ndkt(p, y) = y / p.mu_n

#################################
### Households (HHEquations)
#################################

"`HHEquations.yd_ht`: disposable income (5.4): (1 - tau_h) y + dole"
disposable_income(p, y, dole) = (1 - p.tau_h) * y + dole

"`HHEquations.T_ht`: taxes on the gross income max(tau_h y, 0)"
hh_taxes(p, y) = max(p.tau_h * y, 0.0)

"`HHEquations.demand`: consumption demand (alpha_1 yd + alpha_2 max(cash, 0)) / pe"
consumption_demand(p, yd, cash, pe) = pe <= 0 ? 0.0 : (p.alpha_1 * yd + p.alpha_2 * max(cash, 0.0)) / pe

"""
`HHEquations.wd_ht`: reservation wage: falls by FN after more than one
period of unemployment; rises by FN when employed and the unemployment rate
of the last period is at most u_w; otherwise kept (minimum 0.0001). The
shock is always drawn.
"""
function reservation_wage(p, rng, wd_1, u_n, u_t)
    FN = fn(p, rng)
    w = if u_n > 1
        wd_1 * (1 - FN)
    elseif u_n == 0 && u_t <= p.u_w
        wd_1 * (1 + FN)
    else
        wd_1
    end
    return w <= 0 ? 0.0001 : w
end

#################################
### Banks (BankEquations)
#################################

"`BankEquations.CR_bt`: capital ratio NW / L (Inf without loans)"
capital_ratio(NW, L) = L > 0 ? NW / L : Inf
"`BankEquations.LR_bt`: liquidity ratio R / D (Inf without deposits)"
liquidity_ratio(R, D) = D > 0 ? R / D : Inf

"`BankEquations.il_bt` (4.2-4.3): the average rate rises by FN below the capital ratio target"
loan_rate(p, rng, il_avg, CR) = CR < p.cr_target ? il_avg * (1 + fn(p, rng)) : il_avg * (1 - fn(p, rng))
"`BankEquations.id_bt` (4.6): rises by FN below the liquidity ratio target"
deposit_rate(p, rng, id_1, LR) = LR < p.lr_target ? id_1 * (1 + fn(p, rng)) : id_1 * (1 - fn(p, rng))

"`BankEquations.ds` (4.4): debt service (i_l + 1/eta) L"
debt_service(p, il, L) = (il + 1 / p.eta) * L

"`BankEquations.pr_default` (4.5): 1 / (1 + exp((OCF - zeta ds) / ds))"
function default_probability(OCF, ds, zeta)
    ds <= 0 && return 0.0
    x = clamp((OCF - zeta * ds) / ds, -50.0, 50.0)
    return 1.0 / (1.0 + exp(x))
end

"`BankEquations.expected_return`: (1 - pr) i L (eta + 1)/2 - pr (1 - delta) L"
expected_return(p, il, L, pr) = (1 - pr) * (il * L * (p.eta + 1) / 2) - pr * (1 - p.delta) * L

"`BankEquations.T_bt`: max(tau_b pi, 0)"
bank_taxes(p, pi) = max(p.tau_b * pi, 0.0)
"`BankEquations.div_bt`: max(0, rho_b pi (1 - tau_b))"
bank_dividends(p, pi) = max(0.0, p.rho_b * pi * (1 - p.tau_b))
"`BankEquations.bond_demand`: max(0, R - lr_target D)"
bond_demand(p, R, D) = max(0.0, R - p.lr_target * D)

#################################
### Government and central bank (GovernmentEquations)
#################################

"`GovernmentEquations.N_gt` (6.4): g N"
public_employment(p, N) = p.g_share * N
"`GovernmentEquations.dole` (6.7): omega × average wage"
dole(p, avg_wage) = p.omega * avg_wage
"`GovernmentEquations.yg_t` (6.3): taxes + CB profits"
gov_income(T, pi_CB) = T + pi_CB
"`GovernmentEquations.G_t` (6.9): W_g + UD + i_b B_{t-1}"
gov_expenditure(p, W_g, UD, B_1) = W_g + UD + p.i_b * B_1
