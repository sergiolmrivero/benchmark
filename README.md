# Benchmark AB-SFC macroeconomic model (ABMEcoSim.jl)

**English** | [Português](README.pt-BR.md)

![Julia](https://img.shields.io/badge/julia-%E2%89%A51.10-9558B2?logo=julia&logoColor=white)
![Tested on](https://img.shields.io/badge/tested%20on-julia%201.13.5-9558B2?logo=julia&logoColor=white)
[![ABMEcoSim.jl](https://img.shields.io/badge/ABMEcoSim.jl-0.1.0-2E7D32?logo=julia&logoColor=white)](../../EcoSim.jl/README.md)
[![Ark.jl](https://img.shields.io/badge/Ark.jl-0.5.1-4063D8?logo=julia&logoColor=white)](https://github.com/ark-ecs/Ark.jl)
[![Distributions.jl](https://img.shields.io/badge/Distributions.jl-0.25.136-389826?logo=julia&logoColor=white)](https://github.com/JuliaStats/Distributions.jl)
[![DataFrames.jl](https://img.shields.io/badge/DataFrames.jl-1.8.3-9558B2?logo=julia&logoColor=white)](https://github.com/JuliaData/DataFrames.jl)
[![Plots.jl](https://img.shields.io/badge/Plots.jl-1.41.10-9558B2?logo=julia&logoColor=white)](https://github.com/JuliaPlots/Plots.jl)
[![Parquet2.jl](https://img.shields.io/badge/Parquet2.jl-0.2.37-50ABF1?logo=apacheparquet&logoColor=white)](https://gitlab.com/ExpandingMan/Parquet2.jl)
[![JSON.jl](https://img.shields.io/badge/JSON.jl-1.13.4-CB3C33?logo=julia&logoColor=white)](https://github.com/JuliaIO/JSON.jl)
[![IJulia](https://img.shields.io/badge/IJulia-1.34.5-F37626?logo=jupyter&logoColor=white)](https://github.com/JuliaLang/IJulia.jl)
![Threads](https://img.shields.io/badge/parallel%20runs-threads-informational)
![Status](https://img.shields.io/badge/status-alpha-orange)
![License](https://img.shields.io/badge/license-GPL--3.0-blue)

An agent-based stock-flow consistent (AB-SFC) macroeconomic model built with
ABMEcoSim.jl, the Julia version of the ABMEcoSim agent-based simulation engine.
As in the Python engine, the model and its scenarios are defined in JSON. The
agents and spaces are written in Julia, with [Ark.jl](https://github.com/ark-ecs/Ark.jl)
(an entity component system) as the agent engine, and the observations are
written to Parquet files.

The model follows the benchmark model of

> Caiani, A., Godin, A., Caverzasi, E., Gallegati, M., Kinsella, S. and
> Stiglitz, J. E. (2016). Agent based-stock flow consistent macroeconomics:
> Towards a benchmark model. *Journal of Economic Dynamics and Control*, 69,
> 375–408. <https://doi.org/10.1016/j.jedc.2016.06.001>

It is a port of the Python implementation in ABMEcoSim
(`Python/models/benchmark`). The model file `models/model.json` and the
scenario file `scenarios/scenarios.json` are unchanged copies of the Python
ones. The two implementations give statistically equivalent results (see
[Comparison with the Python model](#comparison-with-the-python-model)), and the
Julia version is about twice as fast.

The economy has households, consumption-good firms, capital-good firms,
commercial banks, a government and a central bank. They interact in
decentralized markets for consumption goods, capital goods, labor, credit and
deposits. Every transaction is recorded in a national accounts ledger, so the
aggregate balance sheet and the transaction flow matrix of Caiani et al.
(2016, Appendix B, Tables 1 and 2) can be computed for each period and the
stock-flow consistency of the model can be checked.

## Example output

The notebook [benchmark.ipynb](benchmark.ipynb) runs the simulation and plots
the observed variables of each agent type and market. Thin lines are the runs
(smoothed by a Gaussian kernel, except for the markets), the thick line is the
mean across runs and the band is the 95% confidence interval of the mean.
Labor market, 8000 households, 60 periods, 10 runs:

![Labor market: one panel per observed variable](docs/images/labor_market.png)

Aggregate series (nominal and real GDP, unemployment rate, consumption and
investment):

![Aggregate series: levels by run and mean across runs](docs/images/aggregates.png)

The notebook then shows the aggregate balance sheets and transaction flow
matrices in the format of Caiani et al. (2016). The initial balance sheet
(mean across 10 runs, assets +, liabilities −):

| | Households | Cons. firms | Cap. firms | Banks | Govt. | Central bank | Total |
|---|---:|---:|---:|---:|---:|---:|---:|
| Deposits | +57,082.2 | +57,293.9 | +10,305.5 | -124,681.7 | 0 | 0 | 0 |
| Loans | 0 | -53,203.9 | -1,564.8 | +54,768.6 | 0 | 0 | 0 |
| Cons. goods | 0 | +2,491.0 | 0 | 0 | 0 | 0 | +2,491.0 |
| Cap. goods | 0 | +53,024.8 | +500.8 | 0 | 0 | 0 | +53,525.5 |
| Bonds | 0 | 0 | 0 | +49,302.0 | -81,473.2 | +32,171.2 | 0 |
| Reserves | 0 | 0 | 0 | +32,171.2 | 0 | -32,171.2 | 0 |
| Advances | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Gov. account at CB | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| Net worth | +57,082.2 | +59,605.9 | +9,241.5 | +11,560.1 | -81,473.2 | 0 | +56,016.6 |

Compare with Caiani et al. (2016, Table 1): loans of the consumption firms
52,194.4, loans of the capital firms 1,298, capital 53,863.6, household
deposits 79,830, bank net worth 9,626.4, bank bonds 66,838. The loans are not
targets of the calibration: they follow from the firms' credit demand in the
steady state with growth.

Finally, the notebook computes the macro stylized facts of Caiani et al.
(2016, Figs. 4–7): the cyclical components (Hodrick–Prescott filter,
λ = 1600), their auto- and cross-correlations with real output, and their
volatility relative to output.

## Requirements and installation

- Julia ≥ 1.10 (tested on 1.13.5, installed with
  [juliaup](https://github.com/JuliaLang/juliaup))
- ABMEcoSim.jl 0.1.0, loaded from `../../EcoSim.jl` (the `[sources]` section
  of `Project.toml`)
- the other packages, with the versions in the badges, are pinned in
  `Manifest.toml`
- Jupyter and IJulia, to run the notebook

```sh
cd Julia/models/benchmark
julia --project=. -e 'using Pkg; Pkg.instantiate()'    # first time only
```

`config.json` holds the absolute paths of the application (`app`, `runs`,
`results`, `models`, `scenarios`). It is written again for the current folder
on every run (`make_config_json`), so it does not need to be edited.

### Jupyter kernel

The notebook needs a Julia kernel that uses this project and several threads
(the runs are executed in parallel threads). Install it once with:

```sh
julia --project=. -e 'using IJulia; installkernel("Julia benchmark", "--project=@."; env=Dict("JULIA_NUM_THREADS"=>"10"))'
```

With juliaup, the kernel can point to the launcher `~/.juliaup/bin/julia`
instead of a versioned binary (field `argv` of the kernel's `kernel.json`), so
that it survives Julia updates.

## Running the model

**Notebook** (recommended): open [benchmark.ipynb](benchmark.ipynb) with the
Julia kernel and run all cells. It

1. lists the scenario variables (`STEPS`, `RUNS`, `SEED`, `PARALLEL` and the
   parameter `CHANGES` are set in a cell);
2. runs the simulation and reads the files of the observers;
3. checks stock-flow consistency (`sfc_report`);
4. plots every observed variable of the agents and markets (`plot_grid`);
5. shows the aggregate balance sheets and transaction flow matrices;
6. computes the cyclical components, their auto- and cross-correlations and
   relative volatilities;
7. plots the aggregate series and their growth rates.

**Script**: `execute_benchmark.jl` only runs the model; the analysis is in the
notebook and in `src/analysis.jl`.

```sh
julia --project=. -t 10 execute_benchmark.jl                # scenarios.json: 10 runs x 60 periods
julia --project=. -t 4 execute_benchmark.jl --runs 4 --steps 100
julia --project=. execute_benchmark.jl --parallel 1 --seed 7
julia --project=. execute_benchmark.jl --set rho=0.8 --set g_ss=0.005   # scenario variables
julia --project=. execute_benchmark.jl --scenarios other.json           # a file in scenarios/
julia --project=. execute_benchmark.jl --output csv         # CSV instead of Parquet
julia --project=. execute_benchmark.jl --help
```

**Tests** (initial state equal to Python, stock-flow consistency, serial =
parallel, regression):

```sh
julia --project=. -t 3 test/runtests.jl
```

> Start Julia with several threads (`-t N` or `JULIA_NUM_THREADS`): with one
> thread the runs are executed one after the other.

## Model structure

### Agents (`src/`, numbers in `models/model.json`)

| Agent | Number | File | Behavior |
|---|---:|---|---|
| Household | 8000 | `household.jl` | Supplies one unit of labor; adaptive expectations on prices; consumption out of disposable income and wealth (α₁, α₂); receives wages, dole, interest and dividends; pays taxes; chooses a deposit bank. |
| CGFirm (consumption goods) | 100 | `cgfirm.jl` | Adaptive sales expectations; desired output with inventories target ν; labor demand from capital and utilization; mark-up pricing with adaptive mark-up; capital stock as vintages lasting κ periods; investment from profit rate and capacity utilization (γ₁, γ₂); credit demand; taxes and dividends. |
| KGFirm (capital goods) | 20 | `kgfirm.jl` | Produces capital goods with labor only (productivity μ_N); mark-up pricing; credit demand; taxes and dividends. |
| Bank | 10 | `public.jl` | Deposits, loans (η constant principal instalments), government bonds and central bank reserves and advances; interest rates on loans and deposits; credit rationing by the expected return of each loan (probability of default with risk aversion ζ_c, ζ_k); capital and liquidity ratio targets; taxes and dividends. |
| Government | 1 | `public.jl` | Hires public servants (share g of households), pays the dole (ω of the average wage), collects taxes, issues bonds to finance the deficit. |
| CentralBank | 1 | `public.jl` | Holds the government account and the bonds not bought by banks, holds reserves, grants advances to banks, transfers its profits to the government. |

The behavioral equations are pure functions in `src/equations.jl`. The
balance sheets and contracts (money, deposits, workforce, loans and capital)
are kept by the bookkeepers in `src/bookkeeper.jl`, and the agent states,
goods, contracts and capital vintages are in `src/components.jl`.

Each agent state is a mutable struct inside an immutable Ark component
(`State{S}`). Each agent has its own random stream (`AgentRNG`), so a run
gives the same files in serial and in parallel.

### Spaces (`src/spaces.jl`, `src/markets.jl`, `src/accounts.jl`)

| Space | Type | Role |
|---|---|---|
| CG_Market | `CGMarket` | Households buy consumption goods from CG firms; dividends are distributed through it. |
| KG_Market | `KGMarket` | CG firms buy capital goods from KG firms. |
| Labor_Market | `LaborMarket` | Firms and government hire households; wage revision with unemployment threshold u_w. |
| Credit_Market | `CreditMarket` | Initial allocation of deposits, loans and bonds; statistics of banks and the stock-flow consistency gap (`sfc_gap`, should be 0). |
| National_Accounts | `NationalAccounts` | Ledger of all transactions; aggregate balance sheet and transaction flow matrix of each period (`src/accounts.jl`). |

### Schedule

Each period is one tick of an `EventSchedule`. The systems run in the order
of `model_spec()` (`src/Benchmark.jl`):

1. `OpenPeriod` opens the period of the national accounts;
2. `AgentSteps` runs the step of every agent, in random order;
3. the spaces update in random order (matching of offers and demands, and the
   statistics).

In the Python model each agent is observed right after its own step. Here
each step ends with `snapshot!`, which copies the observed variables, and the
observers write that copy at `OnSample`. Flows are recorded by period, so the
accounts do not depend on the order of the agents.

### Calibration

The initial values of all variables (`agents_init` and `spaces_init` in
`scenarios/scenarios.json`) come from `calibration/calibration.py` of the
Python model. They describe a steady state with nominal growth, as in Caiani
et al. (2016): real variables are constant and nominal variables (wages,
prices, deposits, loans, bonds) grow at gSS = 0.75% per period (`g_ss`).
gSS is the mean of the adjustment shocks, E|N(0, σ_FN)| = 0.0094·√(2/π), by
which the reservation wages of the employed rise each period.

- the parameters are those of Caiani et al. (2016, Appendix B, Table 3);
- the parameters the paper derives from its steady state are computed for
  the steady state of this model: the target profit rate r̄, the banks' risk
  aversion ζ_c, ζ_k (probability of default of 1%) and the share g of public
  servants (0.168; Table 3: 0.17);
- the firms distribute a share ρ of their profits: the retained profits and
  the new loans finance the growth of the nominal capital and deposits;
- the heterogeneous variables are lognormal with mean equal to the steady
  state value.

To recalibrate, run the Python calibration and copy the new
`scenarios/scenarios.json` into this folder.

### Scenarios

`scenarios/scenarios.json` defines the scenario `Scenario1`: its parameters
(`scenario_variables`), the number of runs (10) and periods (60), and the
initial values written by the calibration. `models/model.json` sets the seed
(42) and the number of runs executed at the same time (`parallel_runs`, 10).
The command line options and the notebook can override the runs, periods,
seed and parameters; the scenario with the changes is written to
`scenarios/_override_scenarios.json`.

## Outputs

| Location | Content |
|---|---|
| `runs/*.parquet` | One file per observer (agent type or space): one row per agent, scenario, run and period, with the same columns as the Python files. |

`src/notebook_utils.jl` reads the outputs (`load_outputs`, `agent_means`),
plots them (`plot_grid`, `plot_levels`, `plot_growth`, `plot_cycles`,
`plot_correlations`) and builds the accounting tables (`accounting_tables`,
`balance_sheet_table`, `transaction_flow_table`). `src/analysis.jl` computes
the aggregates, the HP filter, the auto- and cross-correlations, the
relative volatilities and the stock-flow consistency report (`sfc_report`).

## Comparison with the Python model

```sh
julia --project=. -t 10 compare/run_sample.jl /some/dir/jl 30 42      # 30 runs, seed 42, outside runs/
python3 compare/compare_outputs.py --julia /some/dir/jl --python ../../../Python/models/benchmark/runs
/path/to/venv/python compare/initial_state_reference.py              # test/initial_state_python.json
```

`compare_outputs.py` imports the utilities of the Python model; `--julia` and
`--python` accept several folders, whose runs are pooled. The statistics of
each run are compared with a z-test on the difference of the means across
runs.

Julia (60 runs, seeds 42 and 7) vs Python (60 runs, seeds 42 and 7), 60
periods. Mean over runs and periods (rates per period), with the z-score of
the difference:

| Statistic | Julia | Python | z |
|---|---|---|---|
| Real GDP | 33,140 | 33,151 | −0.70 |
| Unemployment rate | 6.93% | 6.89% | +1.05 |
| CG price growth | 0.645% | 0.643% | +0.39 |
| Average wage growth | 0.597% | 0.596% | +0.10 |
| Real consumption | 30,869 | 30,877 | −0.52 |
| Real investment | 2,270 | 2,275 | −0.81 |
| CG loans / sales | 1.764 | 1.762 | +0.46 |
| Banks' net worth / loans | 0.1977 | 0.1965 | +1.78 |
| Loan rate | 0.659% | 0.663% | −1.51 |
| Deposit rate | 0.282% | 0.285% | −3.66 |
| Rel. volatility: investment | 3.39 | 3.42 | −0.20 |
| Rel. volatility: consumption | 0.762 | 0.764 | −0.14 |
| Rel. volatility: unemployment | 10.6 | 10.5 | +0.82 |
| corr(output, unemployment), lag 0 | −0.916 | −0.917 | +0.36 |
| max \|sfc_gap\| | 3.3e-8 | 3.2e-8 | +0.27 |

67 of the 68 statistics compared (levels, ratios, rates, volatilities,
auto- and cross-correlations) differ by less than 3 standard errors. The
exception is the deposit rate, about 1% lower in Julia; see
[docs/report.md](docs/report.md). The initial balance sheet without
heterogeneity equals the Python one to 1e-9, and the stock-flow gap stays
below 1e-11 of the deposits. The mapping between the Python and Julia code
is in [docs/mapping.md](docs/mapping.md).

### Performance

Time for 10 runs × 60 periods, seed 42, on 20 cores, the two models run one
after the other:

| | Julia | Python |
|---|---|---|
| 10 runs, 10 in parallel | 16.9 s (threads) | 38.2 s (processes) |
| 1 run, serial | 11.4 s (≈ 9.5 s compiling); ≈ 1.9 s per run once compiled | 19.3 s |

## Project layout

```
benchmark/
├── src/
│   ├── Benchmark.jl       module, parameters, start_run, model_spec (agents, spaces, systems)
│   ├── equations.jl       behavioral equations (pure functions)
│   ├── components.jl      agent states, goods, contracts, vintages, snapshot!
│   ├── household.jl       household step
│   ├── cgfirm.jl          consumption-good firm step
│   ├── kgfirm.jl          capital-good firm step
│   ├── public.jl          banks, government and central bank
│   ├── bookkeeper.jl      money, deposits, workforce, loans and capital of the agents
│   ├── spaces.jl          market and accounts spaces, the Economy resource
│   ├── markets.jl         matching, trades, market statistics, initial allocations
│   ├── accounts.jl        ledger, balance sheet and transaction flow matrix
│   ├── analysis.jl        aggregates, HP filter, correlations, volatility, SFC report
│   └── notebook_utils.jl  outputs as DataFrames, plots and accounting tables
├── models/model.json      agents, spaces and schedule (copy of the Python file)
├── scenarios/             scenarios and initial values (copy of the Python file)
├── compare/               Monte Carlo samples and the comparison with Python
├── test/                  tests and the Python initial state of reference
├── docs/                  Python ↔ Julia mapping, report of the port, figures
├── benchmark.ipynb        simulation and analysis notebook
├── execute_benchmark.jl   run_benchmark and the command line
├── config.json            paths of the application (written on every run)
├── Project.toml           dependencies
├── Manifest.toml          pinned package versions
└── runs/                  files of the observers (not in git)
```

## License

GPL-3.0 (see `config.json` and the license of ABMEcoSim.jl).
