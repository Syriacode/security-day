| ID | Detector | Slither impact | Where | Verdict | Your severity | Why (one sentence that names the deciding line) |
|---|---|---|---|---|---|---|
| ID-0 | missing-zero-check | Low | `src/FeeController.sol#L12-L13` | REAL | Low | If someone deploys with `admin_ = address(0)` by mistake, `admin` is `immutable` (L5) and nothing can change it, so the check `msg.sender != admin` (L17) always reverts and `setFee` can never be called; `feeBps` stays 0 and the only fix is to redeploy (no funds are at risk, because the contract holds none). |
| ID-1 | low-level-calls | Informational | `src/MultiSig.sol#L114` (in `execute`, L102-L116) | ACCEPTED | Informational | A wallet has to make arbitrary calls, so `call` is intended here; the return value is checked at L115 (`if (!ok) revert ExecutionFailed()`), and `t.executed = true` at L110 runs before the call, so re-entering `execute` for the same transaction hits `notExecuted` (L48) and reverts. |

Real issues: 1
