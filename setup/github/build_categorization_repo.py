#!/usr/bin/env python3
"""Build the synthetic GitHub repo for step 8: nwb-transaction-categorization (live-data demo).

Creates a local repo next to m365-demo (default ~/Claude_Code/nwb-transaction-categorization) with a backdated
history CHG-2026-008 … 014, creates it as a PRIVATE repo in the gh-authenticated account, opens and merges the
CHG-2026-014 PR (with a review comment) and leaves CHG-2026-015 as an open PR. CHG-2026-016 is pushed live during
the demo by push-chg-016.sh.

Synthetic content only, no secrets. Commit dates are backdated; GitHub stamps PRs, comments and merges with the real
time, so those show the day the script runs.

Run once: python3 setup/github/build_categorization_repo.py [--dir PATH] [--name NAME]
"""
import argparse
import os
import subprocess
import sys
from pathlib import Path

README = """# NWB transaction categorization

Northwind Bank service that assigns a spending category (Groceries, Fuel, Restaurants, …) to every card
transaction, based on the merchant name. The categories feed the mobile app's spending overview and the monthly
management report.

## How it works
1. The merchant name is normalised: lower case, diacritics removed, legal suffixes (SIA, UAB, OÜ, AS) dropped.
2. Exact and regular-expression rules from `rules/merchant_rules_<country>.yaml` are tried first.
3. If none matches, a fuzzy match compares the name with every rule pattern. A match is accepted only if
   - its similarity is at least 0.80, and
   - it beats the second-best pattern by at least the country's `fuzzy_threshold` (the ambiguity margin).
4. Anything else goes to the *Uncategorised* queue for manual review.

## Countries
| File | Country | fuzzy_threshold |
|---|---|---|
| `rules/merchant_rules_lv.yaml` | Latvia | see file |
| `rules/merchant_rules_lt.yaml` | Lithuania | see file |
| `rules/merchant_rules_ee.yaml` | Estonia | see file |

## Change process
Every change has a change ID (CHG-yyyy-nnn) in the commit message and in `CHANGELOG.md`. Threshold changes go
through a pull request with a review.

Synthetic demo repository for the Knowledge Assistant workshop. No real merchants, customers or transactions.
"""

CATEGORIZE_V1 = '''"""Assign a spending category to a card transaction from the merchant name (synthetic demo)."""
from difflib import SequenceMatcher
from pathlib import Path
import re
import unicodedata

import yaml

RULES_DIR = Path(__file__).resolve().parent.parent / "rules"
MIN_SIMILARITY = 0.80


def load_rules(country: str) -> dict:
    with open(RULES_DIR / f"merchant_rules_{country.lower()}.yaml", encoding="utf-8") as f:
        return yaml.safe_load(f)


def normalise(name: str) -> str:
    return " ".join(name.lower().split())


def categorize(merchant: str, country: str) -> str:
    rules = load_rules(country)
    name = normalise(merchant)
    for rule in rules["rules"]:
        if re.fullmatch(rule["pattern"], name):
            return rule["category"]
    return fuzzy_category(name, rules)


def fuzzy_category(name: str, rules: dict) -> str:
    scores = sorted(((SequenceMatcher(None, name, r["pattern"]).ratio(), r["category"]) for r in rules["rules"]),
                    reverse=True)
    best, second = scores[0], scores[1] if len(scores) > 1 else (0.0, None)
    if best[0] >= MIN_SIMILARITY and best[0] - second[0] >= rules["fuzzy_threshold"]:
        return best[1]
    return "Uncategorised"
'''

NORMALISE_OLD = '''def normalise(name: str) -> str:
    return " ".join(name.lower().split())
'''
NORMALISE_NEW = '''LEGAL_SUFFIXES = ("sia", "uab", "ou", "as")


def normalise(name: str) -> str:
    """Lower case, no diacritics, no legal suffixes, single spaces."""
    plain = unicodedata.normalize("NFKD", name.lower()).encode("ascii", "ignore").decode()
    words = [w.strip(".,") for w in plain.split()]
    return " ".join(w for w in words if w not in LEGAL_SUFFIXES)
'''
AUDIT_OLD = '''    if best[0] >= MIN_SIMILARITY and best[0] - second[0] >= rules["fuzzy_threshold"]:
        return best[1]
    return "Uncategorised"
'''
AUDIT_NEW = '''    accepted = best[0] >= MIN_SIMILARITY and best[0] - second[0] >= rules["fuzzy_threshold"]
    log_match(name, "fuzzy", best[0], best[0] - second[0], accepted)
    return best[1] if accepted else "Uncategorised"


def log_match(name: str, method: str, score: float, margin: float, accepted: bool) -> None:
    """Audit line per fuzzy decision (method, score, margin) for the monthly rule review."""
    print(f"match name={name!r} method={method} score={score:.3f} margin={margin:.3f} accepted={accepted}")
'''


def rules(country, threshold, entries):
    lines = [f"# Merchant rules: {country}. Patterns are matched against the normalised merchant name.",
             f"country: {country}", f"fuzzy_threshold: {threshold}", "rules:"]
    for pattern, category in entries:
        lines.append(f'  - pattern: "{pattern}"')
        lines.append(f"    category: {category}")
    return "\n".join(lines) + "\n"


LV = [("rimi.*", "Groceries"), ("maxima.*", "Groceries"), ("daugavas maize.*", "Groceries"), ("rigas kafija.*", "Restaurants")]
LV_FUEL = [("ziemelu degviela.*", "Fuel"), ("vidzemes dus.*", "Fuel")]
LT = [("iki.*", "Groceries"), ("norfa.*", "Groceries"), ("vilniaus kava.*", "Restaurants")]
LT_ECOM = [("shoplt market.*", "Online shopping"), ("baltic parcel shop.*", "Online shopping"), ("kaunas online.*", "Online shopping")]
EE = [("prisma.*", "Groceries"), ("tallinna toidupood.*", "Groceries"), ("tartu kohvik.*", "Restaurants"), ("burger saar.*", "Restaurants")]
EE_FASTFOOD = [("prisma.*", "Groceries"), ("tallinna toidupood.*", "Groceries"), ("tartu kohvik.*", "Restaurants"), ("burger saar.*", "Fast food")]
EE_GROCERY = EE_FASTFOOD + [("pohja toit.*", "Groceries"), ("saaremaa turg.*", "Groceries")]

CHANGELOG_HEAD = "# Changelog\n\nNewest first. Every entry has its change ID.\n"
ENTRIES = {
    "008": "## CHG-2026-008 (2026-08-18)\n- Initial categorization service: normalisation, exact/regex rules, fuzzy match with an ambiguity margin.\n- Rules for LV, LT and EE (`fuzzy_threshold` 0.15 everywhere).\n",
    "009": "## CHG-2026-009 (2026-08-29)\n- LV: rules for fuel stations (Ziemeļu Degviela, Vidzemes DUS).\n",
    "010": "## CHG-2026-010 (2026-09-10)\n- Normalisation removes diacritics and legal suffixes (SIA, UAB, OÜ, AS) before matching.\n",
    "011": "## CHG-2026-011 (2026-09-24)\n- EE: new category *Fast food*, split from *Restaurants* (Burger Saar moved).\n",
    "012": "## CHG-2026-012 (2026-10-07)\n- LT: rules for e-commerce marketplaces (ShopLT Market, Baltic Parcel Shop, Kaunas Online).\n",
    "013": "## CHG-2026-013 (2026-10-20)\n- Audit line for every fuzzy decision (score and margin) for the monthly rule review.\n",
    "014": "## CHG-2026-014 (2026-10-28)\n- LT: fuzzy-match threshold raised from 0.15 to 0.20 after false positives on new e-commerce merchants.\n  October sample: false positives 37 → 4, uncategorised share 1.8% → 2.1%. LV and EE unchanged.\n",
    "015": "## CHG-2026-015 (2026-11-06)\n- EE: rules for new grocery chains (Põhja Toit, Saaremaa Turg).\n",
}


def changelog(ids):
    return CHANGELOG_HEAD + "\n" + "\n".join(ENTRIES[i] for i in reversed(ids))


PR14_BODY = """**Change ID:** CHG-2026-014

### Problem
Since the LT e-commerce rules (CHG-2026-012), new marketplace merchants with similar names are matched to the wrong
rule. Example: "Shop LT Mart" and "ShopLT Marketplace Pro" were both categorised as *ShopLT Market* although they are
different merchants. In the October LT sample (12,400 transactions) the fuzzy match produced **37 false positives**.

### Change
Raise the LT `fuzzy_threshold` (ambiguity margin) from **0.15 to 0.20**: a fuzzy match is accepted only if it beats
the second-best pattern by at least 0.20. LV and EE stay at 0.15.

### Impact
- October sample re-run: false positives **37 → 4**.
- Uncategorised share for LT **1.8% → 2.1%** (manual review queue, about 40 more items per month).

### Rollback
Set `fuzzy_threshold` back to 0.15 in `rules/merchant_rules_lt.yaml`.
"""
PR14_REVIEW = ("Checked the October sample myself: false positives drop from 37 to 4 and the uncategorised share "
               "goes from 1.8% to 2.1%, which the review team can absorb. OK for LT. Let's watch LV for a month "
               "before changing it there.")
PR15_BODY = """**Change ID:** CHG-2026-015

Adds EE rules for two new grocery chains, Põhja Toit and Saaremaa Turg, which currently land in *Uncategorised*
(about 300 transactions per week). No threshold change.

Waiting for the EE product owner to confirm the category for Saaremaa Turg's market stalls.
"""


class Repo:
    def __init__(self, path: Path):
        self.path = path

    def write(self, rel, text):
        p = self.path / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(text, encoding="utf-8")

    def edit(self, rel, old, new):
        p = self.path / rel
        s = p.read_text(encoding="utf-8")
        if old not in s:
            sys.exit(f"edit failed in {rel}")
        p.write_text(s.replace(old, new), encoding="utf-8")

    def git(self, *args, date=None, capture=False):
        env = dict(os.environ)
        if date:
            env["GIT_AUTHOR_DATE"] = env["GIT_COMMITTER_DATE"] = date
        r = subprocess.run(["git", *args], cwd=self.path, env=env, check=True, text=True,
                           capture_output=capture)
        return r.stdout.strip() if capture else None

    def commit(self, message, date):
        self.git("add", "-A")
        self.git("commit", "-q", "-m", message, date=date)


def gh(*args, cwd):
    return subprocess.run(["gh", *args], cwd=cwd, check=True, text=True, capture_output=True).stdout.strip()


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--dir", default=str(Path(__file__).resolve().parents[3] / "nwb-transaction-categorization"))
    ap.add_argument("--name", default="nwb-transaction-categorization")
    a = ap.parse_args()
    path = Path(a.dir)
    if path.exists():
        sys.exit(f"{path} already exists; this script builds the repo once. Remove it first to rebuild.")
    path.mkdir(parents=True)
    r = Repo(path)
    r.git("init", "-q", "-b", "main")

    ids = ["008"]
    r.write("README.md", README)
    r.write("src/categorize.py", CATEGORIZE_V1)
    r.write("rules/merchant_rules_lv.yaml", rules("LV", 0.15, LV))
    r.write("rules/merchant_rules_lt.yaml", rules("LT", 0.15, LT))
    r.write("rules/merchant_rules_ee.yaml", rules("EE", 0.15, EE))
    r.write("CHANGELOG.md", changelog(ids))
    r.commit("CHG-2026-008 Initial categorization service with LV, LT and EE merchant rules", "2026-08-18T10:12:00+03:00")

    steps = [
        ("009", "2026-08-29T14:40:00+03:00", "CHG-2026-009 LV: add rules for fuel stations",
         lambda: r.write("rules/merchant_rules_lv.yaml", rules("LV", 0.15, LV + LV_FUEL))),
        ("010", "2026-09-10T09:05:00+03:00", "CHG-2026-010 Normalise diacritics and legal suffixes before matching",
         lambda: r.edit("src/categorize.py", NORMALISE_OLD, NORMALISE_NEW)),
        ("011", "2026-09-24T16:20:00+03:00", "CHG-2026-011 EE: split Fast food from Restaurants",
         lambda: r.write("rules/merchant_rules_ee.yaml", rules("EE", 0.15, EE_FASTFOOD))),
        ("012", "2026-10-07T11:30:00+03:00", "CHG-2026-012 LT: add e-commerce marketplace rules",
         lambda: r.write("rules/merchant_rules_lt.yaml", rules("LT", 0.15, LT + LT_ECOM))),
        ("013", "2026-10-20T13:45:00+03:00", "CHG-2026-013 Audit line for every fuzzy-match decision",
         lambda: r.edit("src/categorize.py", AUDIT_OLD, AUDIT_NEW)),
    ]
    for cid, date, msg, change in steps:
        change()
        ids.append(cid)
        r.write("CHANGELOG.md", changelog(ids))
        r.commit(msg, date)

    # private GitHub repo with main
    out = gh("repo", "create", a.name, "--private", "--source", str(path), "--remote", "origin", "--push",
             "--description", "Synthetic demo: card transaction categorization rules (Knowledge Assistant workshop)",
             cwd=path)
    print(out)

    # CHG-2026-014: PR with review comment, merged
    r.git("checkout", "-q", "-b", "chg-2026-014-lt-threshold")
    r.write("rules/merchant_rules_lt.yaml", rules("LT", 0.20, LT + LT_ECOM))
    ids.append("014")
    r.write("CHANGELOG.md", changelog(ids))
    r.commit("CHG-2026-014 LT merchant rules: fuzzy-match threshold raised from 0.15 to 0.20 after false positives "
             "on new e-commerce merchants", "2026-10-28T10:15:00+02:00")
    r.git("push", "-q", "-u", "origin", "chg-2026-014-lt-threshold")
    url14 = gh("pr", "create", "--base", "main", "--head", "chg-2026-014-lt-threshold",
               "--title", "CHG-2026-014 LT: raise fuzzy-match threshold from 0.15 to 0.20", "--body", PR14_BODY, cwd=path)
    gh("pr", "review", url14, "--comment", "--body", PR14_REVIEW, cwd=path)
    gh("pr", "merge", url14, "--merge", "--delete-branch", "--subject",
       "Merge CHG-2026-014: LT fuzzy-match threshold 0.15 → 0.20", cwd=path)
    r.git("checkout", "-q", "main")
    r.git("pull", "-q", "--ff-only", "origin", "main")
    print("merged", url14)

    # CHG-2026-015: open PR
    r.git("checkout", "-q", "-b", "chg-2026-015-ee-grocery")
    r.write("rules/merchant_rules_ee.yaml", rules("EE", 0.15, EE_GROCERY))
    r.write("CHANGELOG.md", changelog(ids + ["015"]))
    r.commit("CHG-2026-015 EE: add rules for new grocery chains", "2026-11-06T15:50:00+02:00")
    r.git("push", "-q", "-u", "origin", "chg-2026-015-ee-grocery")
    url15 = gh("pr", "create", "--base", "main", "--head", "chg-2026-015-ee-grocery",
               "--title", "CHG-2026-015 EE: rules for new grocery chains", "--body", PR15_BODY, cwd=path)
    r.git("checkout", "-q", "main")
    print("open", url15)


if __name__ == "__main__":
    main()
