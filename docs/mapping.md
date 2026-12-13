# Python ↔ Julia mapping

How the Python benchmark (`Python/models/benchmark`, ABMEcoSim) maps to this
port (ABMEcoSim.jl on Ark.jl). Python paths are relative to the Python model;
Julia paths to this folder.

## Framework

| Python (ABMEcoSim) | Julia (ABMEcoSim.jl) |
|---|---|
| `EconomicAgent(DiscreteEventAgent)` subclass per agent type | tag (`Household`, `CGFirm`, …) + one component `State{S}` holding a mutable state (`HHState`, `CGState`, …) — `src/components.jl` |
| agent attributes | fields of the state; scenario variables bound with `bind!` (`bind_observed!` in `src/Benchmark.jl`) |
| `agent.step()` called by the schedule | `ABMEcoSim.agent_step!(::Tag, sim, e)` → `hh_step!`, `cg_step!`, … (system `AgentSteps`, random order) |
| observed right after its own step (discrete-event agent) | `snapshot!(s)` at the end of the step copies the observed fields into `s.obs`; the bindings of the observed variables read `s.obs` |
| `Space.update()` | `ABMEcoSim.update!(space, sim)` (spaces in random order, `OnSpacesTick`) |
| `new_run()` / `initialize()` (first step) | `start_run` (`on_run_start!`): builds the `Economy` resource, initializes the agents, labor and credit allocation |
| `random` / `np.random` (global) | per-agent stream `agent_rng(sim, e)` (`ModelSpec(agent_rng=true)`); `sim.rng` in the spaces and in `start_run` |
| `simulation.agents_by_type`, `space.agents` | `Economy` resource: vectors of states sorted by agent number (`eco.households`, `eco.cgs`, …) |
| `Bookkeeper` / balance sheet objects | plain fields of the states + functions of `src/bookkeeper.jl` |
| `Good`, `Labor`, contracts (`agents/goods.py`, `contracts.py`) | `Good`, `LaborContract`, `LoanContract`, `Vintage` (`src/components.jl`) |
| `record_flow` / `flow` (by period) | `FlowRec` with `record!`, `flow`, `reset!` |

## Agents

| Python | Julia |
|---|---|
| `Household.step` | `hh_step!` (`src/household.jl`) |
| `create_initial_values`, `initialize` | `hh_initialize!` |
| `register_dividends`, `receive_dividends` | `register_dividends!`, `receive_dividends!` |
| `create_expectations` | `hh_expectations!` |
| `compute_reservation_wages` | `compute_reservation_wage!` |
| `check_if_unemployed`, `offer_labor`, `create_labor` | `check_if_unemployed!`, `offer_labor!` |
| `calculate_income`, `receive_dole` | `calculate_income!`, `receive_dole!` |
| `demand_goods`, `create/update_consumer_demand`, `consume` | `demand_goods!`, `add_consumption_goods!` |
| `pay_taxes` | `pay_tax!` (`src/bookkeeper.jl`) |
| `got_job`, `lost_job`, `is_unemployed` | `got_job!`, `lost_job!`, `is_unemployed!` |
| `CGFirm.step` | `cg_step!` (`src/cgfirm.jl`), same order of calls |
| `create_initial_values`, `create_initial_K_stock`, `…_inventory`, `…_sales`, `…_labor_demand` | `cg_initialize!` |
| `register_sales` | `cg_register_sales!` |
| `update_capital_stock` | `update_capital_stock!` |
| `create_expectations`, `compute_desired_output`, `compute_capacity_utilization` | inline in `cg_step!` (`zet`, `ydt`, `udct`) |
| `compute_labor_demand`, `lay_off`, `lay_off_from_turnover`, `demand_labor` | `cg_labor_demand!`, `lay_off_labor!`, `lay_off_from_turnover!` |
| `set_output_price` | `cg_set_price!` |
| `compute_rate_of_capacity_growth` | `desired_growth` (`src/equations.jl`) |
| `expected_capital_price`, `compute_demand_of_K_goods`, `choose_K_supplier`, `buy_K_goods` | `expected_capital_price`, `cg_investment_demand!` (supplier chosen by the KG market matching) |
| `compute_credit_demand`, `select_lending_bank`, `got_loan` | `credit_demand`, `select_lending_bank!`, `request_loan!` |
| `produce`, `update_inventory`, `offer_goods`, `compute_total_costs` | inline in `cg_step!` |
| `compute_total_revenue`, `compute_total_profits` | `cg_revenue!`, `cg_profits!` |
| `pay_loans`, `pay_wages`, `distribute_dividends` | `pay_loans!`, `pay_wages!`, `distribute_dividends!` |
| `update_observed_vars`, `average_capital_age` | `cg_observed_vars!`, `average_capital_age` |
| `got_capital` | `got_capital!` |
| `KGFirm.step` and its methods | `kg_step!` (inline port, `src/kgfirm.jl`), `kg_initialize!` |
| `Bank.step` and its methods | `bank_step!` (`src/public.jl`), `repay_cash_advances!`, `bank_bond_demand` |
| `Bank.request_loan`, `lending_capacity`, `receive_loan_payment` | `request_loan!`, `lending_capacity`, `receive_loan_payment!` (`src/bookkeeper.jl`) |
| `Bank.add_client`, `remove_client`, `deposits`, `reserves` | `add_client!`, `remove_client!`, `deposits`, `reserves` |
| `choose_banks` | `choose_banks` |
| `EconomicAgent.select_deposit_bank` | `select_deposit_bank!` |
| `Government.step` and its methods | `gov_step!`, `repay_bonds!`, `pay_dole!`, `issue_bonds!`, `labor_market_wage`, `total_bonds` |
| `CentralBank.step`, `transfer_profits`, `cash_advance`, `receive_cash_advance` | `cb_step!`, `transfer_profits!`; cash advances in `bank_step!` / `repay_cash_advances!` |

## Equations

`agents/equations.py` and `agents/model_equations.py` → `src/equations.jl`:
pure functions of the parameters (`p::BenchmarkParams`) and of the inputs,
each with a docstring naming the Python method (`Equations.zet` → `zet`,
`CGFirmEquations.udct` → `udct`, `BankEquations.id_bt` → `deposit_rate`,
`BankEquations.il_bt` → `loan_rate`, `BankEquations.pr_default` →
`default_probability`, `GovernmentEquations.G_t` → `gov_expenditure`, …).
The random adjustment `fn` takes the agent's RNG.

## Spaces

| Python | Julia |
|---|---|
| `Market.matching` (random demand / random offer) | `matching!(m, eco, rng)` (`src/markets.jl`): demands popped LIFO (`dict.popitem`), random offer, trade at the seller's price, partial fills |
| `set_offer`, `set_demand`, `release_offers`, `release_demand` | `push!(m.offers, s)`, `push!(m.demands, s)`; `offer_good`, `demand_good` per market; unsold offers dropped at the end of the matching |
| `CGMarket.update`, `collect_dividends`, `distribute_dividends` | `update!(::CGMarket)`, `dividends_pool` |
| `KGMarket.update` | `update!(::KGMarket)` (statistics, `expected_price`) |
| `LaborMarket.update`, `initial_allocation`, `contract_age_factor` | `update!(::LaborMarket)`, `labor_allocation!`, `contract_age_factor` |
| `CreditMarket.update`, `initial_allocation`, `initial_loans`, `stock_flow_gap`, `money_in_transit` | `update!(::CreditMarket)`, `credit_allocation!`, `initial_loans!`, `stock_flow_gap` |
| `NationalAccounts` (`spaces/accounts.py`, `accounting_scheme.py`) | `NationalAccounts` (`src/spaces.jl`), `src/accounts.jl`: `transfer!`, `internal_flow!`, `dividends!`, `open_period!`, `close_period`, `compute_balance_sheet`, `BS_ROWS`, `TFM_ROWS`, `TFM_COLUMNS` |

## JSON variables

`models/model.json` and `scenarios/scenarios.json` are unchanged copies.

- `scenario_variables` → fields of `BenchmarkParams` (`src/Benchmark.jl`),
  read once per run by `model_params(sim)`.
- `agents_init` → fields of the states with the same names (`bind!`).
  Observed variables are read from the snapshot, the others from the field.
- `spaces_init` → fields of the spaces; `National_Accounts` variables
  (`bs__<row>__<sector>`, `tfm__<row>__<column>`) are served by
  `observe_value` from its `values` dictionary.
- Flow names of the ledger (rows of the transaction flow matrix):
  `consumption`, `wages`, `dole`, `inventories`, `investments`,
  `amortization`, `taxes`, `dep_interest`, `bond_interest`,
  `loan_interest`, `adv_interest`, `profits`, `cb_profits`, and the changes
  in stocks `d_deposits`, `d_advances`, `d_reserves`, `d_bonds`, `d_loans`,
  `d_gov_account`.

## Python code not ported (dead or unused)

- `Market` matching variants other than random (`hop_*`, `lop_*`, `bhop_*`,
  `blop_*`): the scenario uses `market_type: "random"`; `matching!` rejects
  other types.
- `Bookkeeper.include_*/exclude_*`, `set_offer`, `offer_accepted`,
  `get_accepted_offers`: replaced by fields and the market matching.
- `Firm` base class: its methods are abstract and overridden by both firms.
