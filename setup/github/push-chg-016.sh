#!/usr/bin/env bash
# Live proof for step 8: push CHG-2026-016 to nwb-transaction-categorization during the demo, then ask the agent again.
#   setup/github/push-chg-016.sh           # adds an EE rule for a new merchant, commits CHG-2026-016, pushes to main
#   setup/github/push-chg-016.sh --reset   # removes CHG-2026-016 again (only if it is the last commit on main;
#                                          # force-push with lease, demo repo only) so the demo can be repeated
# Repo location: $NWB_REPO_DIR, default ~/Claude_Code/nwb-transaction-categorization (next to m365-demo).
set -euo pipefail

REPO="${NWB_REPO_DIR:-$(cd "$(dirname "$0")/../../.." && pwd)/nwb-transaction-categorization}"
cd "$REPO"
git checkout -q main
git pull -q --ff-only origin main

if [ "${1:-}" = "--reset" ]; then
  last="$(git log -1 --format=%s)"
  if [ "${last#CHG-2026-016}" != "$last" ]; then
    git reset -q --hard HEAD~1
    git push -q --force-with-lease origin main
    echo "CHG-2026-016 removed from main. Ready for the next demo."
  else
    echo "The last commit on main is not CHG-2026-016; nothing to reset."
  fi
  exit 0
fi

if [ -n "$(git log --format=%s --grep='^CHG-2026-016' -n 1)" ]; then
  echo "CHG-2026-016 is already on main. Run with --reset first to repeat the demo."
  exit 0
fi

python3 - <<'PY'
from pathlib import Path
rules = Path("rules/merchant_rules_ee.yaml")
rules.write_text(rules.read_text(encoding="utf-8")
                 + '  - pattern: "saare pagarid.*"\n    category: Groceries\n', encoding="utf-8")
log = Path("CHANGELOG.md")
text = log.read_text(encoding="utf-8")
entry = ("## CHG-2026-016 (live)\n- EE: rule for new merchant Saare Pagarid (bakery chain) as Groceries; "
         "about 120 transactions per week were landing in Uncategorised.\n\n")
i = text.index("## ")
log.write_text(text[:i] + entry + text[i:], encoding="utf-8")
PY

git add rules/merchant_rules_ee.yaml CHANGELOG.md
git commit -q -m "CHG-2026-016 EE: add rule for new merchant Saare Pagarid (bakery chain)"
git push -q origin main
echo "Pushed: $(git log -1 --format='%h %ad %s' --date=format:'%Y-%m-%d %H:%M')"
echo "$(gh repo view --json url --jq .url)/commit/$(git rev-parse HEAD)"
