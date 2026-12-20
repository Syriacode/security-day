# security-day

This repo is security-day: Break it, fix it: two vulnerable Solidity contracts with exploits and fixes, Slither and Aderyn scans of my contracts, and a short audit report.

Language: solidity

## How to work with me

- I'm learning, so explain each change and the reasoning behind it.
- Always run the tests after changing code, and show me the output:

```bash
forge build
forge test -vv
forge fmt --check
```

- Never edit a test to make it pass; tell me instead.
- src/vulnerable/ is broken on purpose: never fix it, and never copy its bugs into src/fixed/.
- Slither runs from the venv: source .venv/Scripts/activate first.

## Plan

- `GUIDE.md` holds the step-by-step plan once it's added.

## Environment

- My machine runs Windows with Git Bash. Shell commands are POSIX bash.
