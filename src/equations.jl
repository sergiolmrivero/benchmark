# Behavioral equations of the benchmark model (port of agents/equations.py).
#
# Each equation is a pure function of the typed scenario parameters `p`
# (BenchmarkParams) and of its arguments; the random shock FN takes the
# generator explicitly. The name of the Python method is given in each
# docstring (Equations, CGFirmEquations, KGFirmEquations, HHEquations,
# BankEquations, GovernmentEquations), with the equation numbers of
# Caiani et al. (2016) / nd-09.
#
# The docstrings use `@doc raw"""..."""` so that the LaTeX (```math blocks)
# needs no escaping of `\` and `$`.

using Random

#################################
### Common (Equations)
#################################

@doc raw"""
`Equations.fn`: adjustment shock, folded normal.

```math
FN_t = \left| \varepsilon_t \right|, \qquad \varepsilon_t \sim \mathcal{N}(0, \sigma_{FN})
```
"""
fn(p, rng::AbstractRNG) = abs(p.sigma_fn * randn(rng))

@doc raw"""
`Equations.zet`: adaptive expectation (2.1/3.1; also the expected price of
the households).

```math
z^e_t = z^e_{t-1} + \lambda \left( z_t - z^e_{t-1} \right)
```
"""
zet(p, zt, zet_1) = zet_1 + p.expect_lambda * (zt - zet_1)

@doc raw"""
`Equations.ydt`: desired output (2.2/3.2), from the expected sales, the
desired inventories (share ``\nu`` of the expected sales) and the inventories
of the last period (0 if the inventories exceed ``S^e``).

```math
y^D_t =
\begin{cases}
S^e_t (1 + \nu) - inv_{t-1} & \text{if } inv_{t-1} \le S^e_t \\
0 & \text{otherwise}
\end{cases}
```
"""
ydt(p, se, inv_1) = inv_1 > se ? 0.0 : se * (1 + p.nu) - inv_1

@doc raw"""
`Equations.uvc`: expected unit labor cost.

```math
uc_t = \frac{W_t N^D_t}{y^D_t}
```
"""
uvc(We, Nd, yd) = (We * Nd) / yd

@doc raw"""
`Equations.pt`: price (2.8/3.9), a mark-up over the expected unit labor cost
(1 without desired output).

```math
p_t =
\begin{cases}
(1 + \mu_t) \dfrac{W_t N^D_t}{y^D_t} & \text{if } y^D_t > 0 \\
1 & \text{if } y^D_t = 0
\end{cases}
```
"""
pt(mu, We, Nd, yd) = yd == 0 ? 1.0 : (1 + mu) * (We * Nd) / yd

@doc raw"""
`Equations.muxt`: mark-up (2.6-2.7/3.7-3.8). It rises when the inventories
are at most the desired share ``\nu`` of the sales and falls otherwise (also
without sales). The shock is always drawn.

```math
\begin{equation}
    \mu_t =
    \begin{cases}
        \mu_{t-1} (1 + FN_t) & \text{if } S_{t-1} > 0 \text{ and } \dfrac{inv_{t-1}}{S_{t-1}} \le \nu \\
        \mu_{t-1} (1 - FN_t) & \text{otherwise}
    \end{cases}
\end{equation}
```
"""
function muxt(p, rng, mu, inv_1, s)
    FN = fn(p, rng)
    return (s > 0 && inv_1 / s <= p.nu) ? mu * (1 + FN) : mu * (1 - FN)
end

#################################
### Consumption-good firms (CGFirmEquations)
#################################

@doc raw"""
`CGFirmEquations.udct`: desired rate of capacity utilization.
NOTE (python): Python divides by zero without capital; here 0 is returned.

```math
u^D_{c,t} =
\begin{cases}
\min\left(1, \dfrac{y^D_{c,t}}{\mu_K K_{c,t}}\right) & \text{if } K_{c,t} > 0 \\
0 & \text{if } K_{c,t} = 0
\end{cases}
```
"""
udct(p, yd, K) = K > 0 ? min(1.0, yd / (K * p.mu_k)) : 0.0

@doc raw"""
`CGFirmEquations.ndct`: labor demand (2.4), with ``l_K`` the capital-labor ratio.

```math
N^D_{c,t} = u^D_{c,t} \frac{K_{c,t}}{l_K}
```
"""
ndct(p, K, ud) = K == 0 ? 0.0 : ud * (K / p.l_k)

@doc raw"""
`CGFirmEquations.g_ct`: desired growth rate of the capital (2.25).

```math
g^D_{c,t} = \gamma_1 \frac{r_{c,t-1} - \bar{r}}{\bar{r}} + \gamma_2 \frac{u^D_{c,t} - \bar{u}}{\bar{u}}
```
"""
desired_growth(p, r, ud) = p.gamma_1 * ((r - p.r_bar) / p.r_bar) + p.gamma_2 * ((ud - p.u_bar) / p.u_bar)

@doc raw"""
`CGFirmEquations.r_ct`: rate of return (2.24), the operating cash flow over
the book value of the capital (0 without capital).

```math
r_{c,t} = \frac{OCF_{c,t}}{p_K K_{c,t}}
```
"""
profit_rate(OCF, book_value) = book_value > 0 ? OCF / book_value : 0.0

@doc raw"""
`CGFirmEquations.i_ct`: real investment demand (2.26): growth of the capital
plus the replacement of the capital that expires (``\bar{k}_{c,t}``, used for
``\kappa`` periods).

```math
i^D_{c,t} = \max\left(0,\; g^D_{c,t} K_{c,t} + \bar{k}_{c,t}\right)
```
"""
real_investment(g, K, expiring) = max(0.0, g * K + expiring)

@doc raw"""
`CGFirmEquations.R_ct`: revenue (3.13): sales, interest on deposits and
the change in inventories (at unit cost).

```math
R_{x,t} = p_{x,t-1} S_{x,t-1} + i_{d,t-1} D_{x,t-1} + uc_{x,t} \Delta inv_{x,t}
```
"""
revenue(sales, interest, delta_inventory) = sales + interest + delta_inventory

@doc raw"""
`CGFirmEquations.T_ct`: taxes of the CG firms (2.20).

```math
T_{c,t} = \max\left(\tau_C \pi_{c,t},\; 0\right)
```
"""
cg_taxes(p, pi) = max(p.tau_c * pi, 0.0)

@doc raw"""
`KGFirmEquations.T_ct`: taxes of the KG firms (3.18).

```math
T_{k,t} = \max\left(\tau_K \pi_{k,t},\; 0\right)
```
"""
kg_taxes(p, pi) = max(p.tau_k * pi, 0.0)

@doc raw"""
`CGFirmEquations.div_ct` (2.21) / `KGFirmEquations.div_ct` (3.19): dividends,
a share ``\rho`` of the profits after taxes, limited to the cash available
``M_{x,t}``.

```math
Div_{x,t} = \min\left( \max\left(0,\; \rho\, \pi_{x,t} (1 - \tau)\right),\; \max(M_{x,t}, 0) \right)
```
"""
dividends(p, pi, tau, cash) = min(max(0.0, p.rho * pi * (1 - tau)), max(cash, 0.0))

@doc raw"""
`CGFirmEquations.OCF_ct`: operating cash flow of the CG firms (2.23): profits
after taxes, plus the amortization of the capital ``C^K`` (a non-cash cost),
minus the change in inventories and the principal repaid.

```math
OCF_{c,t} = \pi_{c,t} (1 - \tau_C) + C^K_{c,t} - \Delta inv_{c,t} - \sum_{j} \frac{L_{c,j}}{\eta}
```
"""
cg_ocf(p, pi, Ck, delta_inventory, principal) = pi * (1 - p.tau_c) + Ck - delta_inventory - principal

@doc raw"""
`KGFirmEquations.OCF_ct`: operating cash flow of the KG firms (3.21).

```math
OCF_{k,t} = \pi_{k,t} (1 - \tau_K) - \Delta inv_{k,t} - \sum_{j} \frac{L_{k,j}}{\eta}
```
"""
kg_ocf(p, pi, delta_inventory, principal) = pi * (1 - p.tau_k) - delta_inventory - principal

@doc raw"""
`CGFirmEquations.LD_ct`: credit demand (2.28/3.22): investment, dividends and
a buffer of ``\sigma`` periods of wages, minus the expected operating cash
flow and the deposits (``I^D = 0`` for the KG firms).

```math
L^D_{x,t} = \max\left(0,\; I^D_{x,t} + Div^e_{x,t} + \sigma W_{x,t} N^D_{x,t} - OCF^e_{x,t} - D_{x,t-1}\right)
```
"""
credit_demand(p, Id, div_e, We, Nd, OCF_e, deposits) =
    max(Id + div_e + p.firm_cash_periods * We * Nd - OCF_e - deposits, 0.0)

@doc raw"""
`KGFirmEquations.ndkt`: labor demand of the KG firms (3.3), with ``\mu_N``
the labor productivity.

```math
N^D_{k,t} = \frac{y^D_{k,t}}{\mu_N}
```
"""
ndkt(p, y) = y / p.mu_n

#################################
### Households (HHEquations)
#################################

@doc raw"""
`HHEquations.yd_ht`: disposable income (5.4), net income plus the dole.

```math
y^D_{h,t} = (1 - \tau_H)\, y_{h,t} + dole_{h,t}
```
"""
disposable_income(p, y, dole) = (1 - p.tau_h) * y + dole

@doc raw"""
`HHEquations.T_ht`: taxes on the gross income.

```math
T_{h,t} = \max\left(\tau_H y_{h,t},\; 0\right)
```
"""
hh_taxes(p, y) = max(p.tau_h * y, 0.0)

@doc raw"""
`HHEquations.demand`: real consumption demand, out of the
disposable income and the wealth (deposits), at the expected price.

```math
c^D_{h,t} =
\begin{cases}
\dfrac{\alpha_1 y^D_{h,t} + \alpha_2 \max(D_{h,t-1}, 0)}{p^e_{h,t}} & \text{if } p^e_{h,t} > 0 \\
0 & \text{otherwise}
\end{cases}
```
"""
consumption_demand(p, yd, cash, pe) = pe <= 0 ? 0.0 : (p.alpha_1 * yd + p.alpha_2 * max(cash, 0.0)) / pe

@doc raw"""
`HHEquations.wd_ht`: reservation wage. It falls after more than one
period of unemployment (``n^u_{h,t}`` periods); it rises when employed and
the unemployment rate of the last period ``u_{t-1}`` is at most ``u_w``;
otherwise it is kept (minimum 0.0001). The shock is always drawn.

```math
w^D_{h,t} =
\begin{cases}
w^D_{h,t-1} (1 - FN_t) & \text{if } n^u_{h,t} > 1 \\
w^D_{h,t-1} (1 + FN_t) & \text{if } n^u_{h,t} = 0 \text{ and } u_{t-1} \le u_w \\
w^D_{h,t-1} & \text{otherwise}
\end{cases}
```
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

@doc raw"""
`BankEquations.CR_bt`: capital ratio (``\infty`` without loans).

```math
CR_{b,t} = \frac{NW_{b,t}}{L_{b,t}}
```
"""
capital_ratio(NW, L) = L > 0 ? NW / L : Inf

@doc raw"""
`BankEquations.LR_bt`: liquidity ratio, reserves over deposits (``\infty``
without deposits).

```math
LR_{b,t} = \frac{R_{b,t}}{D_{b,t}}
```
"""
liquidity_ratio(R, D) = D > 0 ? R / D : Inf

@doc raw"""
`BankEquations.il_bt`: interest rate on loans (4.2-4.3): the average rate
``\bar{i}_{l,t-1}`` rises when the capital ratio is below the target and
falls otherwise.

```math
i_{l,b,t} =
\begin{cases}
\bar{i}_{l,t-1} (1 + FN_t) & \text{if } CR_{b,t-1} < \overline{CR} \\
\bar{i}_{l,t-1} (1 - FN_t) & \text{otherwise}
\end{cases}
```
"""
loan_rate(p, rng, il_avg, CR) = CR < p.cr_target ? il_avg * (1 + fn(p, rng)) : il_avg * (1 - fn(p, rng))

@doc raw"""
`BankEquations.id_bt`: interest rate on deposits (4.6): rises when the
liquidity ratio is below the target and falls otherwise.

```math
i_{d,b,t} =
\begin{cases}
i_{d,b,t-1} (1 + FN_t) & \text{if } LR_{b,t-1} < \overline{LR} \\
i_{d,b,t-1} (1 - FN_t) & \text{otherwise}
\end{cases}
```
"""
deposit_rate(p, rng, id_1, LR) = LR < p.lr_target ? id_1 * (1 + fn(p, rng)) : id_1 * (1 - fn(p, rng))

@doc raw"""
`BankEquations.ds`: debt service of a loan (4.4), interest plus the
instalment of principal (repaid in ``\eta`` periods).

```math
ds_{x,t} = \left(i_{l,b,t} + \frac{1}{\eta}\right) L_{x,t}
```
"""
debt_service(p, il, L) = (il + 1 / p.eta) * L

@doc raw"""
`BankEquations.pr_default`: probability of default of a borrower (4.5), with
``\zeta`` the risk aversion of the bank (0 when there is no debt service; the
exponent is limited to ``[-50, 50]``).

```math
pr_{x,t} = \frac{1}{1 + \exp\left(\dfrac{OCF^e_{x,t} - \zeta\, ds_{x,t}}{ds_{x,t}}\right)}
```
"""
function default_probability(OCF, ds, zeta)
    ds <= 0 && return 0.0
    x = clamp((OCF - zeta * ds) / ds, -50.0, 50.0)
    return 1.0 / (1.0 + exp(x))
end

@doc raw"""
`BankEquations.expected_return`: expected return of a loan: the interest over
its life when it is repaid, minus the loss (recovery rate ``\delta``) on
default.

```math
E[r_{x,t}] = (1 - pr_{x,t})\, i_{l,b,t} L_{x,t} \frac{\eta + 1}{2} - pr_{x,t} (1 - \delta) L_{x,t}
```
"""
expected_return(p, il, L, pr) = (1 - pr) * (il * L * (p.eta + 1) / 2) - pr * (1 - p.delta) * L

@doc raw"""
`BankEquations.T_bt`: taxes of the banks.

```math
T_{b,t} = \max\left(\tau_B \pi_{b,t},\; 0\right)
```
"""
bank_taxes(p, pi) = max(p.tau_b * pi, 0.0)

@doc raw"""
`BankEquations.div_bt`: dividends of the banks.

```math
Div_{b,t} = \max\left(0,\; \rho_B\, \pi_{b,t} (1 - \tau_B)\right)
```
"""
bank_dividends(p, pi) = max(0.0, p.rho_b * pi * (1 - p.tau_b))

@doc raw"""
`BankEquations.bond_demand`: demand for government bonds, the
reserves above the target liquidity ratio.

```math
B^D_{b,t} = \max\left(0,\; R_{b,t} - \overline{LR}\, D_{b,t}\right)
```
"""
bond_demand(p, R, D) = max(0.0, R - p.lr_target * D)

#################################
### Government and central bank (GovernmentEquations)
#################################

@doc raw"""
`GovernmentEquations.N_gt`: public employment (6.4), a share ``g`` of the
labor force ``N``.

```math
N^D_{g,t} = g\, N
```
"""
public_employment(p, N) = p.g_share * N

@doc raw"""
`GovernmentEquations.dole`: unemployment benefit (6.7), a share ``\omega`` of
the average wage.

```math
dole_t = \omega\, \bar{W}_t
```
"""
dole(p, avg_wage) = p.omega * avg_wage

@doc raw"""
`GovernmentEquations.yg_t`: government income (6.3), taxes plus the profits
of the central bank.

```math
y_{g,t} = T_t + \pi_{CB,t}
```
"""
gov_income(T, pi_CB) = T + pi_CB

@doc raw"""
`GovernmentEquations.G_t`: government expenditure (6.9): public wages, dole
(``UD_t = dole_t \cdot U_t``) and interest on the bonds of the last period.

```math
G_t = W_{g,t} + UD_t + i_B B_{t-1}
```
"""
gov_expenditure(p, W_g, UD, B_1) = W_g + UD + p.i_b * B_1
