Summary
 - [low-level-calls](#low-level-calls) (2 results) (Informational)
## low-level-calls
Impact: Informational
Confidence: High
 - [ ] ID-0
Low level call in [Vault.withdraw(uint256)](src/Vault.sol#L22-L33):
	- [(ok,None) = msg.sender.call{value: amount}()](src/Vault.sol#L31)

src/Vault.sol#L22-L33


 - [ ] ID-1
Low level call in [Vault.withdrawAll()](src/Vault.sol#L35-L45):
	- [(ok,None) = msg.sender.call{value: amount}()](src/Vault.sol#L43)

src/Vault.sol#L35-L45


