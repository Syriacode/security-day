# security-day

Break it, fix it: two vulnerable Solidity contracts with exploits and fixes, Slither scans of my contracts (Aderyn was retired on Nov 17, 2026), and a short audit report.

Part of my [learning roadmap](https://github.com/Syriacode/Mini-Blockchain/blob/main/ROADMAP.md).

| | |
|---|---|
| Language | solidity |
| Claude Code technique practiced | **parallel sessions** (worktrees), `claude -p` |

## Run it

```bash
forge build
forge test -vv
forge fmt --check
```

## What it does

- `src/vulnerable/` holds two contracts that are broken on purpose (never deploy): `VulnerableCrowdfund` (one contributor can block every refund) and `VulnerableRewardsVault` (anyone can call `initialize()` again).
- `test/CrowdfundAttack.t.sol` and `test/VaultAttack.t.sol` run each attack for real, then show it fails on the fixed versions in `src/fixed/` (`Crowdfund`, `RewardsVault`). 8 tests in total.
- Slither scans and a parallel, read-only Claude triage cover my earlier contract repos (`audit/slither/`, `audit/triage/`).
- `AUDIT.md` is the report; `INTERVIEW.md` has practice questions.

## How to run the scans

```bash
source .venv/Scripts/activate   # Slither lives in the venv
bash scripts/scan-all.sh        # one Slither report per repo -> audit/slither/
bash scripts/triage.sh          # one read-only claude -p per report, in parallel -> audit/triage/
```

The scripts expect the other repos in the parent folder, next to this one.

## Design decisions

- **Vulnerable and fixed side by side**, so the same attack test works on one and fails on the other.
- **Pull payments** (`claimRefund()`): each contributor claims their own refund, so one failing receiver only blocks itself.
- **`Initializable` + `_disableInitializers()`**: `initializer` makes `initialize()` run once; the constructor call locks the bare implementation.
- **Slither gate on fixed code only**: CI runs `slither . --fail-medium` and excludes `src/vulnerable/` because it is broken on purpose.
- **Triage in parallel** with read-only `claude -p` sessions (`--permission-mode plan`), each inside its own repo folder.
- **Worktrees for the two fixes**: the vault and crowdfund fixes touched different files, so they ran in two Claude Code sessions and merged without conflicts.

## Known limitations

- No formal verification or fuzzing beyond the attack tests; local tests only.
- Slither only (Aderyn is retired).
- Older repos were scanned and triaged, not manually audited.
- `AUDIT.md` still has `TODO (from my notes)` gaps: this repo and timelock were not scanned yet, and `audit/tool-check.md` is blank.
- Not a professional audit.

## How I used Claude Code

### What I delegated

### What I reviewed

### A bug I caught

### Something I changed by hand

### What I'd do differently
