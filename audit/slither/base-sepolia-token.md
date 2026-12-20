Summary
 - [timestamp](#timestamp) (1 results) (Low)
## timestamp
Impact: Low
Confidence: Medium
 - [ ] ID-0
[PlayToken.claim()](src/PlayToken.sol#L26-L32) uses timestamp for comparisons
	Dangerous comparisons:
	- [block.timestamp < next](src/PlayToken.sol#L28)

src/PlayToken.sol#L26-L32


