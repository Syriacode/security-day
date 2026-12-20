# Audit report: security-day

> **Draft with gaps.** Every `TODO (from my notes)` marks a fact that is not in the repo yet. Nothing there is guessed.
> This is a learning project, not a professional audit.

## 1. Summary

**Scope**
- `src/vulnerable/VulnerableCrowdfund.sol` and `src/vulnerable/VulnerableRewardsVault.sol` (broken on purpose, never deploy).
- `src/fixed/Crowdfund.sol` and `src/fixed/RewardsVault.sol`.
- Slither run on my six earlier contract repos: eth-vault, multisig-wallet, timelock, base-sepolia-token, upgradeable-stablecoin, permit-yield-vault.

**Method**
- Attack tests in Foundry (`test/CrowdfundAttack.t.sol`, `test/VaultAttack.t.sol`): each attack runs for real on the vulnerable contract, then fails on the fixed one.
- Manual review of the four contracts.
- Slither 0.11.6 (`--filter-paths "lib|test|script"`). Aderyn is not used: it was retired on Nov 17, 2026.
- Claude triage (one headless read-only `claude -p` session per repo), checked by me.

**Findings by severity**

| Severity | Count | IDs |
|---|---|---|
| Critical | 2 | C-01, C-02 |
| High | 0 | none |
| Medium | 0 | none |
| Low | not yet listed | the zero-address check on `initialize` is the only Low named in the project overview |
| Info | not yet listed | the overview names "uses a low-level call" as an example |

**Scan gaps (must be fixed before this report is final)**
- **This repo was not scanned.** `scripts/scan-all.sh` line 10 lists `smart-contract-security`, but this folder is `security-day`, so there is no `audit/slither/` or `audit/triage/` file for it. **TODO (from my notes):** fix the name (or rename the folder), rerun both scripts.
- **timelock was not scanned.** `../timelock` is an empty folder, so there is no report or triage. **TODO (from my notes):** clone it, rerun both scripts.

## 2. Findings

### C-01: Anyone can re-initialize the vault and take its ETH

| | |
|---|---|
| Severity | Critical |
| Where | `src/vulnerable/VulnerableRewardsVault.sol`, `initialize(address owner_)` |
| Status | Fixed in `src/fixed/RewardsVault.sol` |

**Description.** `initialize` has no `initializer` modifier and the contract has no constructor guard. Behind an `ERC1967Proxy`, the deploy calls `initialize(treasury)`, but nothing stops a second call. Whoever calls it last becomes `owner`.

**Impact.** In the attack test the treasury funds the vault with 100 ETH. Mallory calls `initialize(mallory)`, passes the `msg.sender == owner` check, and calls `pay(mallory, 100 ether)`. The vault ends with 0 ETH and Mallory with 100 ETH. The owner also controls `_authorizeUpgrade`, so she could replace the code too. A similar bug class (an uninitialized proxy implementation) was found in Wormhole's bridge in February 2022; a whitehat reported it and Wormhole paid a $10 million bounty.

**Proof.** `test_AttackWorksOnVulnerableVault` in `test/VaultAttack.t.sol`.

**Recommendation.** Use OpenZeppelin `Initializable`: put `initializer` on `initialize`, and call `_disableInitializers()` in the implementation's constructor.

**Status: fixed.** `src/fixed/RewardsVault.sol`. Proven by:
- `test_AttackFailsOnFixedVault`: Mallory's `initialize` reverts with `InvalidInitialization`, `pay` reverts "not owner", the owner is still the treasury and the vault still holds 100 ETH.
- `test_ImplementationCannotBeInitialized`: initializing the bare implementation reverts.
- `test_OwnerCanStillPay`: the treasury can still pay (1 ETH to alice, 99 ETH left).

### C-02: One contributor can freeze every refund

| | |
|---|---|
| Severity | Critical |
| Where | `src/vulnerable/VulnerableCrowdfund.sol`, `refundAll()` |
| Status | Fixed in `src/fixed/Crowdfund.sol` |

**Description.** `refundAll()` pays everyone in one loop and ends each turn with `require(ok, "refund failed")`. A contributor that is a contract can make its `receive()` revert, which reverts the whole transaction. The unbounded loop also grows with each contributor, so gas could become a second way to block it.

**Impact.** Goal 10 ETH; alice 3, bob 4 and Mallory's `RefundBlocker` 0.01. After the deadline `refundAll()` reverts with "refund failed", and `claimFunds()` reverts with "goal not reached". The crowdfund keeps 7.01 ETH, alice has 7 ETH and bob 6 ETH. Nobody can recover the money. Mallory pays 0.01 ETH and gains nothing: griefing. The Akutars NFT auction (April 2022) had the same kind of refund-loop blocker; a second, separate bug there locked 11,539 ETH.

**Proof.** `test_AttackWorksOnVulnerableCrowdfund` in `test/CrowdfundAttack.t.sol`.

**Recommendation.** Pull, don't push: keep `contributions` and let each person call `claimRefund()` for their own money. No loop, so a failure hurts only the caller.

**Status: fixed.** `src/fixed/Crowdfund.sol`, `claimRefund()` (it zeroes the caller's record before the `call`). Proven by:
- `test_AttackFailsOnFixedCrowdfund`: alice and bob are back at 10 ETH each, the blocker's own claim reverts "refund failed", and only 0.01 ETH remains.
- `test_RevertWhen_RefundClaimedTwice`: a second claim reverts "nothing to refund".
- `test_RevertWhen_RefundBeforeDeadline`: a claim before the deadline reverts "crowdfund open".

## 3. Automated analysis (Slither 0.11.6)

### What Slither reported on the two known bugs

Copied from `audit/tool-check.md`. That worksheet is still blank, so these are not filled in.

| Bug (from the attack tests) | Real severity | Did Slither report it? | As what, which impact? |
|---|---|---|---|
| Crowdfund refund DoS | Critical | **TODO (from my notes)** | **TODO (from my notes)** |
| Vault: anyone can re-initialize | Critical | **TODO (from my notes)** | **TODO (from my notes)** |

| Slither's only High | My verdict | Why (name the line) |
|---|---|---|
| reentrancy-eth in `refundAll()` | **TODO (from my notes)** | **TODO (from my notes)** |

### Per-repo results

Findings are from `audit/slither/<repo>.md`; "real issues" is the `Real issues: N` line of `audit/triage/<repo>.md` (Claude's count, not yet confirmed by me).

| Repo | Findings by impact | Real issues after Claude triage | Notes |
|---|---|---|---|
| smart-contract-security (this repo) | not scanned | not triaged | **TODO (from my notes):** fix the name in `scan-all.sh` and rerun |
| eth-vault | 2 Informational (`low-level-calls`) | 0 | Both `call`s check the return value and lower the balance before the call |
| multisig-wallet | 1 Low (`missing-zero-check`), 1 Informational (`low-level-calls`) | 1 | Real: `FeeController` with `admin_ = address(0)` can never call `setFee`; no funds at risk. The `call` in `execute` is intended |
| timelock | not scanned | not triaged | **TODO (from my notes):** clone the repo, rerun. **My verdict on `arbitrary-send-eth` (`Timelock.execute`):** TODO. **My verdict on `incorrect-equality` (`readyAt[id] == 0` in `cancel`):** TODO |
| base-sepolia-token | 1 Low (`timestamp`) | 0 | Accepted: a 24-hour claim cooldown |
| upgradeable-stablecoin | 1 Informational (`assembly`) | 0 | Accepted: the ERC-7201 storage slot pattern |
| permit-yield-vault | 0 | not triaged (no findings) | |

Counts are checked against the `analyzed (... ), N result(s) found` lines in `audit/slither/*.log`: eth-vault 2, multisig-wallet 2, base-sepolia-token 1, upgradeable-stablecoin 1, permit-yield-vault 0.

### Calibration of the Claude triage

The check is whether the triage of **this repo** gets the answers I already know right (reentrancy-eth a false positive, `calls-loop` real and High or Critical, `missing-zero-check` on `initialize` real for a different reason, `src/fixed/` findings all false positive or accepted). **TODO (from my notes):** N of 4 correct. It cannot be counted yet, because this repo was never scanned or triaged.

## 4. Limitations

- No formal verification, and no fuzzing beyond the attack tests.
- Slither only. Aderyn is retired (Nov 17, 2026).
- My six older repos were scanned and triaged, not manually audited. Two of them (this repo and timelock) are not scanned yet, see section 1.
- Local Foundry tests only; nothing deployed or tested on a live network.
- The Slither CI gate (`--fail-medium` on `src/fixed/`) catches new Medium or High patterns, not logic bugs: bug C-01 would have passed it.
- Not a professional audit.
