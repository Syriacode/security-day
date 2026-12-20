#!/usr/bin/env bash
# triage.sh: ask Claude (headless) to triage every Slither report that has findings.
# Run it from the security-day folder, after scan-all.sh:
#   bash scripts/triage.sh

set -euo pipefail

# Absolute paths, built before any cd (a relative path breaks after cd).
ROOT="$PWD"
IN="$ROOT/audit/slither"
OUT="$ROOT/audit/triage"
mkdir -p "$OUT"

# A quoted heredoc ('EOF') keeps the text exactly as written: no $ expansion, no quote escaping.
# read -d '' reads up to the end of the heredoc; it returns non-zero at EOF, hence "|| true".
read -r -d '' PROMPT <<'EOF' || true
You are a smart contract auditor triaging Slither output for the repository in the current folder. The Slither report is on stdin. For every finding (ID-0, ID-1, ...), open the code it points to and decide: REAL (an attacker or an accident can trigger it and something is lost or broken), FALSE POSITIVE (the pattern is there, but a check in the code makes it safe; name that check), or ACCEPTED (true, but harmless or intended). Do not trust comments or names; read the code. Reply with only a Markdown table with the columns ID | Detector | Slither impact | Where | Verdict | Your severity | Why (one sentence that names the deciding line), followed by one line: "Real issues: N". Do not edit any file.
EOF

# If no *.md file matches, make the glob expand to nothing instead of the literal text "*.md".
shopt -s nullglob

pids=()
repos=()

for report in "$IN"/*.md; do
  repo=$(basename "$report" .md)

  # Skip reports with no findings: nothing to triage, and no reason to spend a model call.
  if ! grep -q -- "- \[ \] ID-" "$report"; then
    continue
  fi

  # Run in the background (&) so the repos are triaged in parallel.
  # The ( ... ) subshell cds into the repo so Claude can open the code the report points to.
  # --permission-mode plan: Claude may read files but not edit them.
  # The report goes in on stdin (<); the answer comes out on stdout (>), errors on stderr (2>).
  (
    cd "$ROOT/../$repo"
    claude -p "$PROMPT" --permission-mode plan <"$report" >"$OUT/$repo.md" 2>"$OUT/$repo.err"
  ) &

  # $! is the process id of the job we just started; remember it so we can wait for it.
  pids+=("$!")
  repos+=("$repo")
done

# Wait for each job one by one. Under set -e a failed "wait" would end the script,
# so "|| echo" turns a failure into a message and the other jobs are still collected.
for i in "${!pids[@]}"; do
  wait "${pids[$i]}" || echo "${repos[$i]}: claude exited with an error (see audit/triage/${repos[$i]}.err)"
done

# Print the summary line each triage ends with. grep exits 1 if the line is missing,
# so "|| true" keeps going, and ${line:-...} supplies a fallback message.
for repo in "${repos[@]}"; do
  line=$(grep -m1 "Real issues:" "$OUT/$repo.md" || true)
  echo "$repo: ${line:-no 'Real issues' line (see audit/triage/$repo.err)}"
done
