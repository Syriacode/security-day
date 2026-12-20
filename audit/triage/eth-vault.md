| ID | Detector | Slither impact | Where | Verdict | Your severity | Why |
|---|---|---|---|---|---|---|
| ID-0 | low-level-calls | Informational | `src/Vault.sol#L22-L33` (`withdraw`) | ACCEPTED | None | The raw `call` at L31 is deliberate: it forwards all gas, so contract wallets can receive ETH. L32 `if (!ok) revert TransferFailed();` checks the return value, and L28 `balanceOf[msg.sender] = available - amount;` lowers the balance before the call, so reentering cannot withdraw more than the caller's balance. |
| ID-1 | low-level-calls | Informational | `src/Vault.sol#L35-L45` (`withdrawAll`) | ACCEPTED | None | The raw `call` at L43 is deliberate. L44 `if (!ok) revert TransferFailed();` checks the return value, and L40 `balanceOf[msg.sender] = 0;` zeroes the balance before the call, so reentering hits `ZeroAmount` at L38. |

Real issues: 0
