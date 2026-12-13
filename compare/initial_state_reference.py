"""Reference of the initial state for the Julia tests (test/runtests.jl).

Builds a scenario without heterogeneity (cv = 0: each lognormal variable of
agents_init is replaced by its mean, exp(mean + sigma^2 / 2)), runs the Python
model for one period in a temporary copy of its application, and writes the
aggregate balance sheet at the beginning of period 0 (bs__* of the
National_Accounts observer, which does not depend on the random draws when
cv = 0) to test/initial_state_python.json.

    /home/rivero/.local/bin/.venv/bin/python compare/initial_state_reference.py

(the interpreter must have ABMEcoSim). The same transformation of the
scenario is made by the Julia tests (`cv0_scenarios` in test/runtests.jl).
"""
import json
import math
import shutil
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
PY_BENCHMARK = HERE.parents[3] / "Python" / "models" / "benchmark"


def cv0(defs):
    """The scenarios with the lognormal variables of the agents at their mean"""
    for scn in defs["scenarios"].values():
        scn["scenario_parameters"]["no_of_runs"] = 1
        scn["scenario_parameters"]["no_of_steps"] = 1
        for variables in scn["agents_init"].values():
            for var in variables.values():
                dist = var.get("var_dist")
                if isinstance(dist, dict) and dist.get("distribution") == "lognormal":
                    p = dist["parameters"]
                    var["var_type"] = "deterministic"
                    var["var_value"] = math.exp(p["mean"] + p["sigma"] ** 2 / 2)
                    var.pop("var_dist")
    return defs


def main():
    import pandas as pd
    with tempfile.TemporaryDirectory() as tmp:
        app = Path(tmp) / "benchmark"
        shutil.copytree(PY_BENCHMARK, app, ignore=shutil.ignore_patterns(
            "runs", "results", "analisys", "papers", "docs", "*.ipynb", "__pycache__"))
        for d in ("runs", "results", "analisys"):
            (app / d).mkdir()
        defs = json.loads((app / "scenarios" / "scenarios.json").read_text())
        (app / "scenarios" / "scenarios.json").write_text(json.dumps(cv0(defs), indent=2))
        sys.path.insert(0, str(app))
        import os
        os.chdir(app)
        import ABMEcoSim
        sim = ABMEcoSim.Simulation(str(app), "config.json", clean_run=True, seed=42)
        sim.execute_simulation(parallel_runs=1)
        acc = pd.read_parquet(next((app / "runs").glob("*_National_Accounts_obs*.parquet")))
        row = acc[acc.step == 0].iloc[0]
        ref = {k: float(row[k]) for k in acc.columns if k.startswith("bs__")}
    out = HERE.parent / "test" / "initial_state_python.json"
    out.write_text(json.dumps(ref, indent=2))
    print(f"{len(ref)} values -> {out}")


if __name__ == "__main__":
    main()
