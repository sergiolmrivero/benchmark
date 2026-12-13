"""Statistical comparison of the Julia (ABMEcoSim.jl) and Python (ABMEcoSim)
implementations of the benchmark model.

The two models read the same scenarios.json and write observer files with the
same names and columns, so the Python utilities of the benchmark
(utils/benchmark_utils.py, stylized_facts.py, macro_plots.py) read both. For
each implementation the script computes, run by run, the mean over the
periods of a set of key series and the stylized facts (HP-filtered relative
volatilities, auto-correlations, cross-correlations with output), then the
Monte Carlo mean and its standard error across runs. The difference between
the implementations is given in standard errors,
    z = (mean_julia - mean_python) / sqrt(se_julia^2 + se_python^2),
and |z| <= 3 is the acceptance criterion (PROMPT.md, section 6, step 7).

    python3 compare/compare_outputs.py --julia runs --python <python app>/runs
    python3 compare/compare_outputs.py --julia dirA dirB --python dirC dirD --out compare/results

Several folders per implementation (e.g. samples with different seeds) are
pooled: their runs are numbered one after the other.

The random numbers of the two implementations are different (and drawn in a
different order), so the runs are not expected to be equal one by one.
"""
import argparse
import sys
from pathlib import Path

import numpy as np
import pandas as pd

HERE = Path(__file__).resolve().parent
PY_BENCHMARK = HERE.parents[3] / "Python" / "models" / "benchmark"
sys.path.insert(0, str(PY_BENCHMARK))

from utils.benchmark_utils import KEYS, process_outputs           # noqa: E402
from utils.stylized_facts import (build_macro_series, cycles,      # noqa: E402
                                  autocorr, crosscorr, SERIES)
from utils.macro_plots import build_aggregates                     # noqa: E402

N_CG, N_KG = 100, 20


def per_run_series(runs_dir, results_dir):
    """Key series by scenario/run/period"""
    process_outputs(Path(runs_dir), Path(results_dir))
    r = Path(results_dir)
    agg = build_aggregates(r, runs_dir)
    cg = pd.read_csv(r / "cg_means.csv").set_index(KEYS).sort_index()
    kg = pd.read_csv(r / "kg_means.csv").set_index(KEYS).sort_index()
    hh = pd.read_csv(r / "household_means.csv").set_index(KEYS).sort_index()
    bank = pd.read_csv(r / "bank_means.csv").set_index(KEYS).sort_index()
    lab = pd.read_csv(r / "labor_market.csv").set_index(KEYS).sort_index()
    crd = pd.read_csv(r / "credit_market.csv").set_index(KEYS).sort_index()

    out = pd.DataFrame(index=agg.index)
    out["real_gdp"] = agg["real_gdp"]
    out["nominal_gdp"] = agg["nominal_gdp"]
    out["unemployment"] = agg["unemployment"]
    out["consumption"] = agg["consumption"]
    out["investment"] = agg["investment"]
    grp = ["scenario", "run"]
    out["g_cg_price"] = agg["cg_price"].groupby(level=grp).pct_change()
    out["g_capital_price"] = agg["capital_price"].groupby(level=grp).pct_change()
    out["g_avg_wage"] = lab["avg_wage"].groupby(level=grp).pct_change()
    out["g_net_income"] = agg["net_income"].groupby(level=grp).pct_change()
    sales_cg = N_CG * cg["Sq_ct"] * cg["p_ct"]
    out["cg_loans_sales"] = N_CG * cg["L_ct"] / sales_cg
    out["hh_cash_sales"] = 8000 * hh["cash"] / sales_cg
    out["cg_cash_sales"] = N_CG * cg["cash"] / sales_cg
    out["bank_nw_loans"] = crd["net_worth_banks"] / crd["loans"]
    out["avg_il"] = crd["avg_il"]
    out["avg_id"] = crd["avg_id"]
    out["mu_ct"] = cg["mu_ct"]
    out["mu_kt"] = kg["mu_kt"]
    out["ud_ct"] = cg["ud_ct"]
    out["div_hh"] = hh["div_ht"]
    out["abs_sfc_gap"] = crd["sfc_gap"].abs()
    return out.replace([np.inf, -np.inf], np.nan)


def run_stats(series, macro, burn_in):
    """One row per run: means of the key series and stylized facts"""
    rows = []
    ser = series[series.index.get_level_values("step") >= burn_in]
    cyc = cycles(macro, burn_in)
    logs = [v for v, (_, t) in SERIES.items() if t == "log"]
    for (scenario, run), d in ser.groupby(level=["scenario", "run"]):
        row = {"scenario": scenario, "run": run}
        row.update(d.mean().to_dict())
        row["max_abs_sfc_gap"] = d["abs_sfc_gap"].max()
        c = cyc[(cyc.scenario == scenario) & (cyc.run == run)].sort_values("step")
        sd = c[logs].std()
        for v in ["investment", "consumption", "unemployment", "firms_debt", "bank_leverage"]:
            row[f"relvol_{v}"] = sd[v] / sd["gdp"]
        for v in ["gdp", "unemployment", "investment", "consumption"]:
            acf = autocorr(c[v], 20)
            for lag in (1, 2, 20):
                row[f"acf{lag}_{v}"] = acf[lag]
        for v in ["unemployment", "investment", "consumption", "inflation", "markup", "bank_leverage"]:
            xc = crosscorr(c["gdp"], c[v], 2)
            for lag, x in zip(range(-2, 3), xc):
                row[f"xcorr{lag:+d}_{v}"] = x
        rows.append(row)
    return pd.DataFrame(rows)


def summarize(stats):
    vals = stats.drop(columns=["scenario", "run"])
    n = vals.notna().sum()
    return pd.DataFrame({"mean": vals.mean(), "se": vals.std(ddof=1) / np.sqrt(n), "n": n})


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--julia", nargs="+", default=[str(HERE.parent / "runs")],
                    help="folder(s) with the observer files of the Julia model")
    ap.add_argument("--python", nargs="+", default=[str(PY_BENCHMARK / "runs")],
                    help="folder(s) with the observer files of the Python model")
    ap.add_argument("--burn-in", type=int, default=0, help="periods dropped (default 0)")
    ap.add_argument("--out", default=str(HERE / "results"), help="output folder")
    args = ap.parse_args()

    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    summaries = {}
    for name, folders in (("julia", args.julia), ("python", args.python)):
        all_stats, all_series = [], []
        for i, runs in enumerate(folders):
            results = out / f"means_{name}_{i}"
            series = per_run_series(runs, results)
            macro = build_macro_series(results, runs)
            stats = run_stats(series, macro, args.burn_in)
            stats["run"] += 1000 * i          # pooled samples: distinct run numbers
            all_stats.append(stats)
            all_series.append(series)
        stats = pd.concat(all_stats, ignore_index=True)
        stats.to_csv(out / f"run_stats_{name}.csv", index=False)
        summaries[name] = summarize(stats)
        pd.concat(all_series).groupby(level="step").mean().to_csv(out / f"series_by_step_{name}.csv")

    j, p = summaries["julia"], summaries["python"]
    table = pd.DataFrame({"julia": j["mean"], "se_julia": j["se"], "python": p["mean"],
                          "se_python": p["se"], "n_julia": j["n"], "n_python": p["n"]})
    table["z"] = (table.julia - table.python) / np.sqrt(table.se_julia ** 2 + table.se_python ** 2)
    table["ok"] = table["z"].abs() <= 3
    table.loc[["abs_sfc_gap", "max_abs_sfc_gap"], "ok"] = (
        table.loc[["abs_sfc_gap", "max_abs_sfc_gap"], "julia"] < 1e-6)
    table.to_csv(out / "comparison.csv")
    with pd.option_context("display.max_rows", 200, "display.width", 200,
                           "display.float_format", "{:.5g}".format):
        print(table)
    bad = table[~table.ok]
    print(f"\n{len(table) - len(bad)} of {len(table)} statistics within 3 standard errors")
    if len(bad):
        print("Outside:", ", ".join(bad.index))


if __name__ == "__main__":
    main()
