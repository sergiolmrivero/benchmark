# Report: port of the benchmark model to ABMEcoSim.jl

Port of the Python benchmark AB-SFC model (Caiani et al., 2016;
`Python/models/benchmark`) to ABMEcoSim.jl, following `PROMPT.md`. The
Python model, the K_S models and ABMEcoSim.jl were not changed.

## What was ported

All the agents (households, consumption- and capital-good firms, banks,
government, central bank), the four markets, the national accounts (balance
sheet and transaction flow matrix of every period), the initial state of the
steady state with nominal growth (labor and credit allocation, loans and
contract wages with the ages of the steady state), the observers with the
same columns as the Python files, the analysis (aggregates, HP cycles,
auto- and cross-correlations, relative volatilities, growth rates,
accounting tables) and the notebook. `models/model.json` and
`scenarios/scenarios.json` are unchanged copies. The mapping of every Python
class and method is in [mapping.md](mapping.md).

## Mapping decisions

- **One mutable state per agent, wrapped in an immutable component.** Each
  agent type is a tag plus a component `State{S}` whose field is a mutable
  struct (`HHState`, `CGState`, …). The agents refer to each other directly
  (a loan holds its bank, a labor contract its worker), as the Python
  objects do, so the markets and the bookkeeping are plain Julia code. See
  "Missing ABMEcoSim.jl features" for why the wrapper is needed.
- **Observation right after the step.** Python agents are discrete-event
  agents: each is observed right after its own step, so the values written
  are those at the end of the step, before the markets act. Each Julia step
  ends with `snapshot!`, which copies the observed fields into a vector; the
  observers (at `OnSample`, after the markets) read the copy.
- **Order of a period.** One tick: `OpenPeriod` (opens the period of the
  national accounts), `AgentSteps` (every agent in random order), then the
  spaces in random order (`update!`: matching and statistics), as in the
  Python schedule.
- **Markets.** The matching reproduces `Market.matching` with
  `market_type: "random"`: demands taken LIFO (`dict.popitem`), a random
  offer for each, trade at the seller's price with partial fills, unsold
  offers released at the end.
- **Random numbers.** Each agent has its own stream (`AgentRNG`), seeded
  from the seed, the agent and the run; the spaces and `start_run` use
  `sim.rng`. A run gives identical files in serial and in parallel. The
  streams are not those of Python, so the comparison is statistical.
- **Equations** are pure functions in `src/equations.jl`, each naming its
  Python method; the scenario variables are a typed struct
  (`BenchmarkParams`).

## Checks

- **Initial state** (`test/runtests.jl`): with the lognormal initial values
  replaced by their means (cv = 0), the 19 entries of the aggregate balance
  sheet of period 0 equal those of the Python model to 1e-9 relative. The
  reference is `test/initial_state_python.json`, written by
  `compare/initial_state_reference.py`, which runs the Python model.
- **Stock-flow consistency**: |`sfc_gap`| / deposits < 1e-11 in every period
  (absolute gap ≈ 3e-8, the same as Python); every row and column of the
  transaction flow matrix sums to zero.
- **Serial = parallel**: identical observer files with 1 and 3 threads.
- **Regression**: two values of a 3-run × 30-period simulation with seed 42.
- `julia --project=. -t 3 test/runtests.jl`: 29 tests pass (~25 s).

## Comparison with Python

60 runs × 60 periods of each model: Julia with seeds 42 and 7
(`compare/run_sample.jl`), Python with seeds 42 and 7, 30 runs each.
`compare/compare_outputs.py` computes each statistic per run (means after
the burn-in, relative volatilities, ACF at lags 1, 2 and 20,
cross-correlations with output at lags −2…+2), then the mean across runs with
its Monte Carlo standard error, and z = (J − P) / √(SE_J² + SE_P²).

**67 of 68 statistics are within 3 standard errors.** The exception is the
average interest rate on deposits, `avg_id` (marked **): Julia 0.002819,
Python 0.002850, z = −3.7, a 1.1% difference. The full table is in
`docs/comparison.csv`.

| Statistic | Julia | SE | Python | SE | z |
|---|---|---|---|---|---|
| `real_gdp` | 3.314e+04 | 10.91 | 3.315e+04 | 11.87 | -0.70 |
| `nominal_gdp` | 4.696e+04 | 50.9 | 4.699e+04 | 59.77 | -0.42 |
| `unemployment` | 0.0693 | 0.0002975 | 0.0689 | 0.0002409 | +1.05 |
| `consumption` | 3.087e+04 | 9.446 | 3.088e+04 | 11.2 | -0.52 |
| `investment` | 2270 | 4.596 | 2275 | 4.203 | -0.81 |
| `g_cg_price` | 0.006447 | 3.422e-05 | 0.006426 | 4.1e-05 | +0.39 |
| `g_capital_price` | 0.006788 | 4.932e-05 | 0.00679 | 5.296e-05 | -0.03 |
| `g_avg_wage` | 0.005969 | 3.726e-05 | 0.005964 | 3.88e-05 | +0.10 |
| `g_net_income` | 0.006875 | 8.082e-05 | 0.0069 | 8.897e-05 | -0.21 |
| `cg_loans_sales` | 1.764 | 0.002295 | 1.762 | 0.002793 | +0.46 |
| `hh_cash_sales` | 2.078 | 0.000642 | 2.078 | 0.0007531 | -0.17 |
| `cg_cash_sales` | 0.9302 | 0.001488 | 0.9278 | 0.001522 | +1.11 |
| `bank_nw_loans` | 0.1977 | 0.0005022 | 0.1965 | 0.0004697 | +1.78 |
| `avg_il` | 0.006586 | 1.491e-05 | 0.006625 | 2.132e-05 | -1.51 |
| `avg_id` | 0.002819 | 6.272e-06 | 0.00285 | 5.873e-06 | -3.66 ** |
| `mu_ct` | 0.3335 | 0.0002853 | 0.3333 | 0.0002322 | +0.51 |
| `mu_kt` | 0.08696 | 0.0001616 | 0.08701 | 0.0001413 | -0.25 |
| `ud_ct` | 0.7047 | 0.001249 | 0.7039 | 0.001328 | +0.44 |
| `div_hh` | 0.5146 | 0.001169 | 0.5136 | 0.0009879 | +0.61 |
| `abs_sfc_gap` | 1.479e-08 | 1.005e-09 | 1.472e-08 | 1.012e-09 | +0.05 |
| `max_abs_sfc_gap` | 3.262e-08 | 1.745e-09 | 3.197e-08 | 1.693e-09 | +0.27 |
| `relvol_investment` | 3.389 | 0.09696 | 3.415 | 0.08787 | -0.20 |
| `relvol_consumption` | 0.7619 | 0.01081 | 0.764 | 0.0109 | -0.14 |
| `relvol_unemployment` | 10.61 | 0.09066 | 10.5 | 0.1005 | +0.82 |
| `relvol_firms_debt` | 0.7955 | 0.01301 | 0.7865 | 0.01231 | +0.50 |
| `relvol_bank_leverage` | 0.788 | 0.01338 | 0.7779 | 0.0128 | +0.54 |
| `acf1_gdp` | 0.6422 | 0.009235 | 0.6364 | 0.008694 | +0.46 |
| `acf2_gdp` | 0.06539 | 0.01595 | 0.05361 | 0.01529 | +0.53 |
| `acf20_gdp` | 0.2905 | 0.02983 | 0.2014 | 0.03287 | +2.01 |
| `acf1_unemployment` | 0.6531 | 0.007581 | 0.6493 | 0.007367 | +0.36 |
| `acf2_unemployment` | 0.1238 | 0.01275 | 0.1228 | 0.01173 | +0.06 |
| `acf20_unemployment` | 0.3452 | 0.03061 | 0.2755 | 0.03208 | +1.57 |
| `acf1_investment` | -0.2115 | 0.02229 | -0.2607 | 0.01955 | +1.66 |
| `acf2_investment` | 0.03339 | 0.01645 | 0.03905 | 0.02008 | -0.22 |
| `acf20_investment` | 0.5596 | 0.02113 | 0.5551 | 0.01912 | +0.16 |
| `acf1_consumption` | 0.08445 | 0.02004 | 0.06894 | 0.01865 | +0.57 |
| `acf2_consumption` | 0.04703 | 0.01578 | 0.04024 | 0.01725 | +0.29 |
| `acf20_consumption` | 0.216 | 0.02201 | 0.1582 | 0.02131 | +1.89 |
| `xcorr-2_unemployment` | -0.1967 | 0.01725 | -0.1831 | 0.01544 | -0.59 |
| `xcorr-1_unemployment` | -0.6133 | 0.01464 | -0.6058 | 0.01344 | -0.38 |
| `xcorr+0_unemployment` | -0.9162 | 0.002836 | -0.9176 | 0.002815 | +0.36 |
| `xcorr+1_unemployment` | -0.6242 | 0.005059 | -0.6249 | 0.005007 | +0.10 |
| `xcorr+2_unemployment` | -0.04898 | 0.01177 | -0.04605 | 0.01156 | -0.18 |
| `xcorr-2_investment` | 0.4468 | 0.009986 | 0.4293 | 0.009309 | +1.28 |
| `xcorr-1_investment` | 0.2805 | 0.01269 | 0.2588 | 0.01121 | +1.28 |
| `xcorr+0_investment` | 0.09293 | 0.01005 | 0.08214 | 0.01056 | +0.74 |
| `xcorr+1_investment` | -0.1445 | 0.01088 | -0.147 | 0.0115 | +0.16 |
| `xcorr+2_investment` | -0.03112 | 0.01782 | -0.02523 | 0.01841 | -0.23 |
| `xcorr-2_consumption` | 0.4182 | 0.007537 | 0.4153 | 0.00758 | +0.27 |
| `xcorr-1_consumption` | 0.239 | 0.02532 | 0.225 | 0.02366 | +0.40 |
| `xcorr+0_consumption` | 0.5006 | 0.01555 | 0.4933 | 0.01416 | +0.35 |
| `xcorr+1_consumption` | 0.5387 | 0.008402 | 0.529 | 0.00792 | +0.84 |
| `xcorr+2_consumption` | 0.1201 | 0.01229 | 0.1085 | 0.0105 | +0.71 |
| `xcorr-2_inflation` | 0.03475 | 0.02352 | 0.04295 | 0.02051 | -0.26 |
| `xcorr-1_inflation` | 0.1937 | 0.03062 | 0.1904 | 0.0251 | +0.08 |
| `xcorr+0_inflation` | 0.4795 | 0.01628 | 0.4735 | 0.0151 | +0.27 |
| `xcorr+1_inflation` | 0.4826 | 0.009626 | 0.482 | 0.01012 | +0.04 |
| `xcorr+2_inflation` | 0.05119 | 0.01042 | 0.05247 | 0.008758 | -0.09 |
| `xcorr-2_markup` | -0.4994 | 0.01545 | -0.4996 | 0.01552 | +0.01 |
| `xcorr-1_markup` | -0.08578 | 0.01184 | -0.08419 | 0.01266 | -0.09 |
| `xcorr+0_markup` | 0.5052 | 0.006625 | 0.5121 | 0.007428 | -0.70 |
| `xcorr+1_markup` | 0.7855 | 0.007457 | 0.7933 | 0.00622 | -0.80 |
| `xcorr+2_markup` | 0.6681 | 0.01621 | 0.6704 | 0.01655 | -0.10 |
| `xcorr-2_bank_leverage` | -0.208 | 0.01591 | -0.1965 | 0.01078 | -0.60 |
| `xcorr-1_bank_leverage` | 0.2443 | 0.01283 | 0.2466 | 0.008296 | -0.15 |
| `xcorr+0_bank_leverage` | 0.7194 | 0.005964 | 0.7189 | 0.005095 | +0.06 |
| `xcorr+1_bank_leverage` | 0.7641 | 0.008613 | 0.7624 | 0.007963 | +0.14 |
| `xcorr+2_bank_leverage` | 0.4437 | 0.0173 | 0.4376 | 0.01575 | +0.26 |

### The `avg_id` difference

- It is small (1%) and the other bank statistics agree: the loan rate
  `avg_il` (z = −1.5), banks' net worth / loans (z = +1.8).
- The banks' code was compared line by line with Python and matches: the
  rate equations, the deposit switching rule, the initial allocation of
  deposits, cash advances, bonds, and the central bank's profits.
- Python banks have slightly more cash advances (8,358 vs 6,996), more bonds
  (69,514 vs 68,119) and slightly more concentrated deposits (HHI 0.192 vs
  0.184). Each difference is under 2 standard errors, but all point the same
  way: the liquidity ratio is below its target more often in Python, so
  deposit rates rise more often.
- The difference does not come from the random-number scheme: with one
  global stream (`sim.rng`) instead of per-agent streams, `avg_id` moves by
  z ≈ 1.6 only.
- With `eps_d = 0` (no deposit switching) `avg_id` agrees (z = −1.1) and the
  dispersion of the banks is identical. The difference therefore lives in
  the deposit market's feedback: concentration, then the liquidity ratio,
  then the rate.

  The most likely source is an order effect inside the period, which the
  code comparison cannot show. In Python the depositors observe the banks'
  rates at slightly different moments, because the rates change as the
  banks step. The Julia order is the same in principle, but Python's
  iteration orders (dictionary insertion) differ.

It is left open: a 1% gap in one rate, with no effect on the real side or
the other financial statistics.

## Python behaviors kept (`# NOTE (python):`)

- `udct` with K = 0 returns 0 (Python divides by zero); K is never 0 in
  practice, so the results are unaffected.
- The banks read `OCF_ct` of the borrower. A KG firm sets it only after its
  first profits, so its first credit request sees 0 (Python's
  `getattr(firm, "OCF_ct", 0.0)`).
- Bank profits in period 0 are minus the interest paid on deposits: nothing
  was received in the previous period.

## Missing ABMEcoSim.jl features and workarounds

1. **Mutable components.** Ark.jl refuses mutable component types unless
   the world is built with `allow_mutable`, and `build_world` does not pass
   it. Workaround: the immutable wrapper `State{S}` with the mutable state
   inside (the bindings read `r.s.field`). Proposed API:
   `ModelSpec(allow_mutable=true)`, or
   `agent_type!(spec, Tag, comp; mutable=true)`, forwarded to Ark.
2. **Observation of an agent after its own step.** Agents are observed
   only at `OnSample`, after the spaces. Python's discrete-event agents are
   observed right after their step. Workaround: `snapshot!` at the end of
   each step and bindings that read the snapshot. Proposed API: an
   agent-type option `observe=:after_step`, or a hook
   `on_agent_step_end!(spec, Tag, f)` that the observers can use.
3. **Column selection when reading observations.** `read_observations`
   reads every column. The household file of 30 runs × 60 periods is about
   1 GB, and reading one column needs the whole file. Proposed:
   `read_observations(file; columns=[...])`.

## Runtime

10 runs × 60 periods, seed 42, the two models run one after the other on the
same machine (20 cores):

| | Julia (10 threads) | Python (10 processes) |
|---|---|---|
| 10 runs, parallel | 16.9 s (21.6 s with Julia start-up) | 38.2 s |
| 1 run, serial | 11.4 s, of which ~9.5 s compilation; ~1.9 s per run once compiled | 19.3 s |

Once compiled, a Julia run is about 10× faster than a Python run. With 10
parallel runs the gain is about 2× on this machine. The compilation of the
first run dominates, and so does writing the household file (8,000 rows per
period).

## Not done

- **Step 3 of the plan** (`compare/equations_reference.py`): a test of each
  equation on inputs generated by Python. The equations are covered
  indirectly, by the initial state (exact) and by the statistical
  comparison.
- **Allocations** were not measured, only the time.
- **No NaN/Inf check in the tests.** Some ratios are NaN by design, as in
  Python (a bank's liquidity ratio without deposits), so a blanket check
  does not apply.
- The `avg_id` difference above is open.
- **Broken Jupyter kernels.** The installed kernels `julia-1.13` and
  `julia-k_s-1.13` point to `julia-1.13.4`, which is no longer installed.
  The notebook was executed with a temporary kernel (Julia 1.13.5). To use
  it, reinstall a kernel; see the README.
