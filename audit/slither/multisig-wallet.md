Summary
 - [missing-zero-check](#missing-zero-check) (1 results) (Low)
 - [low-level-calls](#low-level-calls) (1 results) (Informational)
## missing-zero-check
Impact: Low
Confidence: Medium
 - [ ] ID-0
[FeeController.constructor(address).admin_](src/FeeController.sol#L12) lacks a zero-check on :
		- [admin = admin_](src/FeeController.sol#L13)

src/FeeController.sol#L12


## low-level-calls
Impact: Informational
Confidence: High
 - [ ] ID-1
Low level call in [MultiSig.execute(uint256)](src/MultiSig.sol#L102-L116):
	- [(ok,None) = t.to.call{value: t.value}(t.data)](src/MultiSig.sol#L114)

src/MultiSig.sol#L102-L116


