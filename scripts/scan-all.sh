#!/usr/bin/env bash
# scan-all.sh: run Slither on each sibling Foundry repo and save one report per repo.
# Run it from the security-day folder, with the venv active:
#   source .venv/Scripts/activate && bash scripts/scan-all.sh

# -e: stop on the first failing command.   -u: using an unset variable is an error.
# -o pipefail: a pipeline fails if ANY command in it fails (not just the last one).
set -euo pipefail

REPOS=(smart-contract-security eth-vault multisig-wallet timelock base-sepolia-token upgradeable-stablecoin permit-yield-vault)

# Stop early, with a clear message, if Slither isn't installed in this shell.
if ! command -v slither >/dev/null 2>&1; then
  echo "slither not found: run source .venv/Scripts/activate first" >&2
  exit 1
fi

# Build absolute paths from $PWD NOW, before we cd into other repos.
# A relative path like audit/slither would point somewhere else after the cd.
OUT="$PWD/audit/slither"
mkdir -p "$OUT"

for repo in "${REPOS[@]}"; do
  # A Foundry project always has foundry.toml; no file means nothing for Slither to build.
  if [ ! -f "../$repo/foundry.toml" ]; then
    echo "$repo: SKIPPED"
    continue
  fi

  # The ( ... ) subshell is a child shell: the cd inside it does not affect our loop.
  # Slither exits non-zero when it finds anything, so "|| true" stops set -e from
  # ending the whole script. The report goes to stdout, progress/errors go to stderr (.log).
  # grep -v drops Slither's "'forge ..." progress lines from the report. grep exits 1 when
  # it prints nothing, so it also gets "|| true" (pipefail would otherwise count that as failure).
  (
    cd "../$repo"
    slither . --filter-paths "lib|test|script" --checklist --show-ignored-findings 2>"$OUT/$repo.log" || true
  ) | { grep -v "^'forge " || true; } >"$OUT/$repo.md"

  # Slither prints a line containing "analyzed" when it finished the analysis.
  # No such line in the log means it crashed (compile error, wrong solc, ...).
  if ! grep -q "analyzed" "$OUT/$repo.log"; then
    echo "$repo: FAILED (see log)"
    continue
  fi

  # Each finding in the checklist report starts with "- [ ] ID-<number>".
  # grep -c prints the count, but exits 1 when the count is 0, hence "|| true".
  count=$(grep -c -- "- \[ \] ID-" "$OUT/$repo.md" || true)
  echo "$repo: $count findings"
done
