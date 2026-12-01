#!/usr/bin/env python3
"""Build the synthetic demo artefacts for the step 7b demo task T-2026-02 (LT credit card scorecard update).

Sources of truth live in content/artefacts/T-2026-02/; this script writes the generated ones:
  02 Development/2_FEATURE_ENGINEERING.ipynb   (markdown + code cells: features, binning, PSI per country)
  03 Validation/Validation summary.pptx         (4 slides, pandoc, reproducible)
DEFAULT_DEFINITION.sql is hand-written next to them.

Everything is synthetic. The notebook contains one deliberately FAKE password (connection cell) and the SQL one
FAKE customer ID, both marked as fake, so the code-card redaction can be shown. Numbers match the case cards and
the playbook: 90+ DPD on a material amount, 12-month performance window, 6-month OOT incl. Q4, PSI red > 0.25.
Run: python3 content/build_artefacts.py
"""
import json
import os
import subprocess
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
BASE = REPO / "content" / "artefacts" / "T-2026-02"


def md(text): return {"cell_type": "markdown", "metadata": {}, "source": text.strip("\n").splitlines(keepends=True)}
def code(text): return {"cell_type": "code", "execution_count": None, "metadata": {}, "outputs": [],
                        "source": text.strip("\n").splitlines(keepends=True)}


CELLS = [
    md("""
# 2 Feature engineering - LT credit card scorecard update (T-2026-02)
Synthetic demo notebook for the Knowledge Assistant workshop. No real data.
The connection cell contains one deliberately FAKE password so that redaction can be shown in the code card.
"""),
    md("""
## Load the modelling sample
The sample comes from `DEFAULT_DEFINITION.sql`: Baltic credit card accounts, bank-wide default flag
(90+ days past due on a material amount within 12 months), development 2022-01 to 2024-03, OOT 2024-07 to 2024-12.
"""),
    code("""
import numpy as np
import pandas as pd
from sqlalchemy import create_engine

# Risk sandbox connection (FAKE demo credentials, not a real system)
engine = create_engine("oracle+oracledb://risk_dev:FakeDemo-Passw0rd-2026@risk-sandbox.northwind.local:1521/RISKDEV")
sample = pd.read_sql("SELECT * FROM risk_sandbox.lt_cc_model_features", engine)
dev = sample[sample["sample_split"] == "DEV"]
oot = sample[sample["sample_split"] == "OOT"]
print(sample.shape, dev["bad_flag"].mean(), oot["bad_flag"].mean())
"""),
    md("""
## Candidate features
Utilisation, payment behaviour and trend features from the card behaviour mart, all at the snapshot date.
"""),
    code("""
def add_features(df: pd.DataFrame) -> pd.DataFrame:
    out = df.copy()
    out["UTIL"] = (out["balance_eur"] / out["credit_limit_eur"]).clip(0, 1.5)
    out["AVG_UTIL_6M"] = out[[f"util_m{i}" for i in range(1, 7)]].mean(axis=1)
    out["UTIL_TREND_3M"] = out["util_m1"] - out["util_m3"]
    out["PAY_RATIO_3M"] = (out["paid_3m_eur"] / out["billed_3m_eur"].replace(0, np.nan)).fillna(1).clip(0, 2)
    out["MONTHS_SINCE_DPD30"] = out["months_since_dpd30"].fillna(99)
    out["CASH_ADV_SHARE_6M"] = (out["cash_adv_6m_eur"] / out["spend_6m_eur"].replace(0, np.nan)).fillna(0)
    return out

FEATURES = ["UTIL", "AVG_UTIL_6M", "UTIL_TREND_3M", "PAY_RATIO_3M", "MONTHS_SINCE_DPD30", "CASH_ADV_SHARE_6M"]
sample = add_features(sample)
"""),
    md("""
## Monotonic binning and WoE
Quantile bins on the development sample, merged until the bad rate is monotonic; at least 5% of accounts per bin.
"""),
    code("""
def monotonic_bins(x: pd.Series, y: pd.Series, max_bins: int = 10, min_share: float = 0.05) -> np.ndarray:
    edges = np.unique(np.quantile(x.dropna(), np.linspace(0, 1, max_bins + 1)))
    while len(edges) > 3:
        groups = pd.cut(x, edges, include_lowest=True)
        stats = y.groupby(groups, observed=True).agg(["mean", "size"])
        rates, shares = stats["mean"].to_numpy(), stats["size"].to_numpy() / len(x)
        diffs = np.diff(rates)
        monotonic = (diffs >= 0).all() or (diffs <= 0).all()
        if monotonic and shares.min() >= min_share:
            break
        worst = int(np.argmin(np.abs(diffs))) + 1  # merge the two most similar neighbouring bins
        edges = np.delete(edges, worst)
    return edges

def woe_table(x: pd.Series, y: pd.Series, edges: np.ndarray) -> pd.DataFrame:
    groups = pd.cut(x, edges, include_lowest=True)
    t = y.groupby(groups, observed=True).agg(bad="sum", total="size")
    t["good"] = t["total"] - t["bad"]
    t["woe"] = np.log((t["good"] / t["good"].sum()) / (t["bad"] / t["bad"].sum()))
    return t

BINS = {f: monotonic_bins(dev[f], dev["bad_flag"]) for f in FEATURES}
"""),
    md("""
## PSI per country
Playbook rule (lesson from MI-907): feature PSI is calculated **per country** before final feature selection.
Expected = development, actual = OOT, same bins. Green below 0.10, amber 0.10 to 0.25, red above 0.25.
"""),
    code("""
def psi(expected: pd.Series, actual: pd.Series, edges: np.ndarray, eps: float = 1e-6) -> float:
    e = pd.cut(expected, edges, include_lowest=True).value_counts(normalize=True, sort=False) + eps
    a = pd.cut(actual, edges, include_lowest=True).value_counts(normalize=True, sort=False) + eps
    return float(((a - e) * np.log(a / e)).sum())

rows = []
for country in ["LT", "LV", "EE"]:
    d, o = dev[dev["country_code"] == country], oot[oot["country_code"] == country]
    for f in FEATURES:
        value = psi(d[f], o[f], BINS[f])
        rows.append({"country": country, "feature": f, "psi": round(value, 3),
                     "status": "red" if value > 0.25 else "amber" if value > 0.10 else "green"})
psi_table = pd.DataFrame(rows).pivot(index="feature", columns="country", values="psi")
psi_table
"""),
    md("""
### Result
- `UTIL_TREND_3M`: PSI 0.27 in LT (red), 0.07 in LV, 0.06 in EE. Dropped: the shift comes from the 2024 LT limit-increase campaign.
- All retained features are below 0.10 in every country (largest: `AVG_UTIL_6M` 0.08 in LT).
- Selected for the LT scorecard: `UTIL`, `AVG_UTIL_6M`, `PAY_RATIO_3M`, `MONTHS_SINCE_DPD30`, `CASH_ADV_SHARE_6M`.
"""),
]

NOTEBOOK = {"cells": CELLS, "metadata": {"kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"},
                                          "language_info": {"name": "python", "version": "3.11"}},
            "nbformat": 4, "nbformat_minor": 5}

SLIDES = """---
title: Validation summary
subtitle: LT credit card scorecard update (T-2026-02) - synthetic demo
---

# Sample design

- Default: bank-wide definition, 90+ days past due on a material amount (above EUR 50 and 1% of exposure) within 12 months
- Development: 2022-01 to 2024-03 observation dates
- OOT: 2024-07 to 2024-12, 6 consecutive months including a full Q4
- Sample design agreed with Model Validation at kickoff

# Performance

- Development Gini 0.64, OOT Gini 0.61 (minimum 0.45)
- Bad rate 2.9% development, 3.1% OOT
- Score PSI development vs OOT: 0.06 (green)

# Stability per country

- Feature PSI checked per country (LT, LV, EE) before final selection
- UTIL_TREND_3M dropped: PSI 0.27 in LT (red) after the 2024 LT limit-increase campaign
- All retained features below 0.10 in every country

# Findings and next steps

- Model Validation: no findings
- Parallel run with the current scorecard for 6 weeks before go-live
- Quarterly monitoring adds per-country feature PSI for LT, LV and EE
"""


def main() -> None:
    nb_path = BASE / "02 Development" / "2_FEATURE_ENGINEERING.ipynb"
    nb_path.parent.mkdir(parents=True, exist_ok=True)
    nb_path.write_text(json.dumps(NOTEBOOK, indent=1, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"built {nb_path.relative_to(REPO)} ({len(CELLS)} cells)")

    ppt_path = BASE / "03 Validation" / "Validation summary.pptx"
    ppt_path.parent.mkdir(parents=True, exist_ok=True)
    env = {**os.environ, "SOURCE_DATE_EPOCH": "1762646400"}
    subprocess.run(["pandoc", "-f", "markdown", "-t", "pptx", "-o", str(ppt_path)], input=SLIDES.encode(), env=env, check=True)
    print(f"built {ppt_path.relative_to(REPO)}")


if __name__ == "__main__":
    main()
