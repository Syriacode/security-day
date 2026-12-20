# Phase 4 — Security day: break it, fix it, scan it (step-by-step guide)

> Read the **Project overview** first, on its own, before you open a terminal. It teaches today's ideas with small
> examples you can work out on paper. The steps start at Step 0.
>
> **Two days.** **Part A** (day 1, Steps 0–2, about 2.5 hours): two contracts with real bugs, an attack test for
> each that **works**, then both fixed **at the same time in two Claude Code sessions** (git worktrees), and the attack
> tests flip to "attack fails". **Part B** (day 2, Steps 3–5, about 2.5 hours): **Slither** on these contracts (what
> did it catch, what did it miss?), Slither on **all** your contract repos, each report triaged by its own **headless
> `claude -p` session running in parallel**, and a short **audit report**.
> On day 2, re-read this overview and answer **Check your understanding** at the end **before** you start Part B.
>
> Size cap: 6 steps, one function you type by hand (`claimRefund()`), one big idea: **finding bugs on purpose**
> (by attack tests, by a tool, and by reading). **One change to the plan:** the roadmap says "Slither/Aderyn", but
> Cyfrin retired Aderyn on Nov 17, 2026 (no supported install any more), so this guide uses Slither only.

---

## Project overview

### 1. What this project is and why it matters

Until now, you built contracts and tested that they work. Today you do the other half of the job: you **attack**
contracts, **fix** them, and **report** what you found, like an auditor. You'll build one new repo,
`smart-contract-security`, with:

1. **Two vulnerable contracts**, each with one bug that has cost real money, and an **attack test** that proves the bug.
2. **A fixed version** of each, where the same attack test now **fails** (and a "break it on purpose" check).
3. **Slither** (a free static analyzer) run on these contracts and on all your old contract repos, with every finding
   triaged as real, false positive or accepted.
4. **`AUDIT.md`**, a short audit report: scope, findings with severity, what the tool caught and missed.

**Why it matters for jobs:** "smart contract security review" and "write findings: exploitability, impact, fix" are in
your Job map (BNY *Blockchain Security Engineer*, Rain, Morgan Stanley, Coinbase Stablecoins). "Which tools do you use,
and what do they miss?" is a standard interview question. After today you'll answer it with your own numbers.

**What you built before that helps (plain recap):**
- **ETH Vault (Week 1 Mon):** `deposit`/`withdraw` with ETH and the **checks → effects → interactions** order: update
  your records *before* you send ETH, so a re-entering caller finds nothing left to take. Today's fix uses it again.
- **Upgradeable stablecoin:** a **proxy** (`ERC1967Proxy`) that holds the storage and the money, and an
  **implementation** that holds the code; the proxy runs the implementation's code with `delegatecall`. Because a
  constructor only sets the implementation's *own* storage, setup goes in an **`initialize()`** function that the proxy
  calls once. Your stablecoin used OpenZeppelin's `initializer` modifier there. Today you see what happens without it.
- **Timelock (Week 1 Thu):** your **security-reviewer subagent** and the severity scale you gave it (Critical, High,
  Medium, Low, Info). The audit report uses the same scale.
- **Ship CourseMate to AWS (Level up 25):** `claude -p` as a read-only second reader. Today you run several at once.

### 2. The ideas you need today (work these on paper)

#### 2a. Bug 1: one contributor blocks every refund (denial of service)

A crowdfund: people send ETH; if the goal isn't reached by the deadline, everyone gets their money back. The vulnerable
version refunds **everyone in one loop**, sending ETH to each contributor ("push" payments):

```text
 refundAll():  for each contributor:  contributions[c] = 0;  send contributions to c;  require(sent ok)
```

Sending ETH to a **contract** runs that contract's `receive()` function, and that code can do anything, including
`revert`. Work it on paper. Goal 10 ETH, deadline passed, contributors in this order:

```text
 i   contributor          amount     what happens in refundAll()
 0   alice                3 ETH      sent ✓
 1   bob                  4 ETH      sent ✓
 2   RefundBlocker        0.01 ETH   its receive() reverts → require fails → the WHOLE transaction reverts
                                     → alice's and bob's refunds are undone too
 total raised 7.01 ETH < 10 ETH goal, so the creator can't claim it either.   Result: 7.01 ETH locked forever.
```

The attacker (Mallory) pays 0.01 ETH and gains nothing; everyone else loses everything. Hurting others without profit is
called **griefing**. A long contributor list can cause the same failure: a loop of 10,000 sends needs more gas than a
block allows.

**It really happened.** In April 2022 the Akutars NFT auction refunded bidders in a loop. Someone bid from a contract
that refused refunds and blocked the refund process until the team publicly acknowledged the bug
([BlockSec](https://blocksec.com/blog/how-akutar-nft-loses-34-m-usd)). A second, separate bug then locked
11,539 ETH (about $34M) in the contract for good ([Halborn](https://www.halborn.com/blog/post/explained-the-akutars-nft-incident-april-2022)).

**The fix: pull, don't push.** Keep the record of who is owed what, and let each person **claim** their own refund.
Same numbers, fixed version:

```text
 alice calls claimRefund()     → 3 ETH sent to alice ✓
 bob calls claimRefund()       → 4 ETH sent to bob ✓
 RefundBlocker.claimRefund()   → its own receive() reverts → only ITS refund fails. 0.01 ETH stays, its own problem.
```

One failure now hurts only the one who causes it, and no loop means no gas limit problem.

#### 2b. Bug 2: anyone can call `initialize()` again (broken access control)

The vulnerable rewards vault sits behind a proxy and is set up like this:

```solidity
function initialize(address owner_) external {   // no `initializer` modifier
    owner = owner_;
}
```

The deploy calls `initialize(treasury)` through the proxy, so `owner = treasury`. But nothing stops a **second** call.
Storage of the proxy, on paper:

```text
 step                                     owner        vault balance
 deploy + initialize(treasury)            treasury     0
 treasury funds the vault                 treasury     100 ETH
 mallory: initialize(mallory)             mallory      100 ETH        ← anyone can do this
 mallory: pay(mallory, 100 ETH)           mallory      0              ← and now passes "msg.sender == owner"
```

Mallory also controls upgrades now (`_authorizeUpgrade` checks the owner), so she could swap in any code she likes.

**The fix: OpenZeppelin's `Initializable`.** It keeps a small counter, `_initialized`, in storage:

```text
 call                                          _initialized before   result
 initialize(treasury) through the proxy        0                     runs; _initialized becomes 1
 initialize(mallory) through the proxy         1                     reverts: InvalidInitialization()
 initialize(mallory) on the implementation     max (set by the       reverts: InvalidInitialization()
   itself (not through the proxy)              constructor's _disableInitializers())
```

The last row matters too. The implementation is a contract of its own, with its own (empty) storage. If anyone can
initialize *it*, they own it. In February 2022 a whitehat found exactly that in Wormhole's bridge: an uninitialized
implementation that an attacker could have taken over and destroyed, which would have locked user funds; Wormhole paid
a $10 million bug bounty ([Immunefi](https://immunefi.com/blog/bug-fix-reviews/wormhole-uninitialized-proxy-bugfix-review/)).
OpenZeppelin's rule today: call `_disableInitializers()` in the implementation's constructor, always.

#### 2c. Static analysis: what a tool like Slither can and can't see

**Slither** reads your Solidity **without running it** (static analysis). It has about 100 **detectors**; each one is a
pattern rule ("an external call inside a loop", "ETH sent to an address the caller chose", "`block.timestamp` in a
comparison"). Each finding gets an **impact** (High, Medium, Low, Informational, Optimization) and a **confidence**.

A pattern isn't a bug. Two ways a tool can be wrong:

```text
                              the code really has the bug     the code is safe
 tool reports it              true positive ✓                 FALSE POSITIVE (noise you must check)
 tool says nothing            FALSE NEGATIVE (missed bug)     true negative ✓
```

**Predict now, check in Step 3:** Slither knows "external call in a loop". Does it know "this `initialize()` has no
guard"? And will it rate the crowdfund bug High, as it deserves?

**Triage** is deciding, for each finding: **REAL** (someone can trigger it and something is lost or broken),
**FALSE POSITIVE** (the pattern is there, but a check makes it safe; you name the check), or **ACCEPTED** (true but
harmless or intended, e.g. "uses `block.timestamp`" in a contract with a 7-day deadline, where a few seconds of validator
drift don't matter).

#### 2d. Severity: how bad is a finding?

The same scale as your security-reviewer subagent, based on **impact** (what's lost) and **likelihood** (who can do it):

| Severity | Meaning | Today's example |
|---|---|---|
| Critical | funds or control lost, and **anyone** can do it | both bugs: frozen refunds (2a), stolen vault (2b) |
| High | the main security promise breaks, but it needs a special condition | — |
| Medium | needs unusual conditions | — |
| Low | minor | `initialize()` accepts the zero address |
| Info | design note, no attack | "uses a low-level call" |

Frozen forever counts as lost: nobody can ever get the 7.01 ETH back, even though nobody stole it.

#### 2e. Parallel sessions: git worktrees and `claude -p` with `&`

Two Claude Code sessions editing the **same folder** at once would overwrite each other's files. A **git worktree** is a
second (third, …) working folder of the **same repo**, each on its own branch, sharing one history:

```text
 smart-contract-security/                         branch main        ← window ①: you, merging
 ├─ .claude/worktrees/fix-crowdfund/              branch worktree-fix-crowdfund   ← window ②: Claude session 1
 └─ .claude/worktrees/fix-vault/                  branch worktree-fix-vault       ← window ③: Claude session 2
```

`claude -w fix-vault` (short for `--worktree`) creates that folder and branch, starting from `origin/main` (so push
first!), and starts Claude Code inside it. When both sessions have committed, you **merge** both branches into `main`.
It only works without conflicts if the two jobs touch **different files**, so we split the work that way.

For read-only jobs, you don't need worktrees: in bash, `command &` starts a command **in the background** and moves on,
and `wait` waits for all of them. So this runs three headless Claude sessions **at the same time**:

```bash
(cd ../timelock && claude -p "triage this" --permission-mode plan < report.md > triage.md) &
(cd ../eth-vault && claude -p "triage this" --permission-mode plan < report.md > triage.md) &
(cd ../multisig-wallet && claude -p "triage this" --permission-mode plan < report.md > triage.md) &
wait
```

`--permission-mode plan` means each session can read files and answer, but can't edit or run anything (Level up 25).

### 3. What we'll build (the parts and how they fit)

```text
 src/vulnerable/  (broken ON PURPOSE, never deploy)      src/fixed/
 ┌───────────────────────────────┐                       ┌───────────────────────────────────────┐
 │ VulnerableCrowdfund           │  same attack test →   │ Crowdfund                             │
 │   refundAll(): push loop  ✗   │  works here, fails ─▶ │   claimRefund(): pull  ← you type it  │
 │ VulnerableRewardsVault        │  on the fixed one     │ RewardsVault                          │
 │   initialize(): no guard  ✗   │                       │   Initializable + initializer         │
 └───────────────────────────────┘                       │   constructor: _disableInitializers() │
                                                         └───────────────────────────────────────┘
 test/CrowdfundAttack.t.sol   RefundBlocker (the attacker contract) + 4 tests
 test/VaultAttack.t.sol       ERC1967Proxy deploys + 4 tests

 scripts/scan-all.sh   Slither on this repo and your 6 contract repos  → audit/slither/<repo>.md
 scripts/triage.sh     one `claude -p` per report, in parallel        → audit/triage/<repo>.md
 AUDIT.md              the report: scope, findings, tool results, triage summary
```

Why keep the vulnerable versions? So the tests can prove *both* sides: the attack works on the old code and fails on
the new. That's also what makes the repo convincing to an interviewer.

### 4. How we'll test it

- **Attack tests** in Foundry: each attack runs for real (an attacker contract, real ETH amounts from section 2) and
  asserts the damage on the vulnerable contract, then asserts "attack fails" on the fixed one.
- **Break it on purpose:** remove the `initializer` modifier, then `_disableInitializers()`, and watch the right tests fail.
- **Slither in CI:** a second CI job runs Slither on `src/fixed/` and fails on any Medium or High finding.
- **Measure the triager before trusting it** (Level up 9): Claude's triage of *this* repo is checked against answers
  you already know (section 2), before you trust its triage of your other repos.

### 5. New words (short definitions)

- **Denial of service (DoS):** making a contract unusable for others. **Griefing:** harming others without profit.
- **Push vs. pull payment:** the contract sends money to people vs. people claim their own money.
- **Access control:** who may call what. **Unprotected initializer:** an `initialize()` anyone can call (again).
- **`initializer` / `_disableInitializers()`:** OpenZeppelin's guard that lets `initialize()` run once / never.
- **Static analysis:** checking code without running it. **Detector:** one pattern rule in Slither.
- **False positive / false negative:** a reported "bug" that isn't one / a real bug that wasn't reported.
- **Triage:** sorting findings into real, false positive and accepted. **Severity:** how bad a real finding is.
- **Audit report:** scope, method, findings (each with severity, description, impact, proof, fix, status), limitations.
- **Git worktree:** an extra working folder of the same repo on its own branch. **Merge:** combine branches.
- **`claude -w <name>`:** start Claude Code in a new worktree. **`&` / `wait`:** run in background / wait for all.
- **venv:** a Python virtual environment, a private folder of Python packages for one project (`.venv/`).
- **Aderyn:** Cyfrin's static analyzer, the one the roadmap named; **retired Nov 17, 2026**
  ([Cyfrin](https://github.com/cyfrin/aderyn)). Its archive stays online, but there's no supported way to install it.

### 6. Today's Claude Code technique: parallel sessions

You've already used **parallel subagents** (reserve service): one session that hands out jobs. Today is different:
**separate sessions** that each have a full context and their own folder.
- **Interactive, with edits → worktrees.** `claude -w <name>` per job. You can talk to each session, and the edits
  can't collide. Best when the jobs are independent and each needs your attention (you type a function in one while
  Claude works in the other).
- **Headless, read-only → `claude -p` + `&`.** No conversation, one answer per session, saved to a file. Best for the
  same question asked of many inputs (one Slither report per repo).
- **Neither** when jobs share files, or when one job needs the other's result first.

### 7. Time

| Part | Steps | Real time (about) |
|---|---|---|
| A (day 1) | 0 repo + OpenZeppelin + Slither, 1 two vulnerable contracts + attack tests, 2 both fixes in parallel worktrees | 2.5 h |
| B (day 2) | 3 Slither on this repo + CI gate, 4 Slither on all repos + parallel triage, 5 AUDIT + README + INTERVIEW | 2.5 h |

---

## How to use this guide with Claude Code

Every step has **Learn**, **Predict** (write your guess down first), **Prompt** (type it into Claude Code in **plan
mode**: `Shift+Tab` until you see `⏸ plan mode on`; read the plan, then approve), **You check** (open the file and
function named), **Done when** and **Commit**. Inside Claude Code, `!` runs a command yourself, for example
`!forge test -vv`. Test counts should match the guide exactly; gas numbers, addresses and Slither's line numbers may
differ a little.

---

# Part A (day 1): break it, then fix it twice at once

## Step 0 — The repo, OpenZeppelin and Slither (about 30 min)

**Learn.** `/new-project` creates the repo with Foundry and CI. Then you add OpenZeppelin (for `Initializable`,
`UUPSUpgradeable` and `ERC1967Proxy`) and install **Slither** into a **venv** inside the repo. Slither is a Python
program that calls `forge build` itself, so it needs Foundry on your PATH (it is) and the venv **activated** in each
new Git Bash window.

In Git Bash, in the folder where you keep your project repos (the one with `timelock`, `eth-vault`, …):

```bash
forge --version
py --version
claude -n security-day
```

**What you should see:** `forge Version: 1.x…`, `Python 3.10` or newer, then Claude Code with the session name
`security-day`.

**Prompt:**
> /new-project Security day

Accept the name **`smart-contract-security`** (type it if Claude proposes another) and the language **`solidity`**.
Approve the `gh repo create` and `git push` prompts. When CI is green, `/exit` and run:

```bash
cd smart-contract-security
forge install OpenZeppelin/openzeppelin-contracts@v5.5.0
py -m venv .venv
source .venv/Scripts/activate
py -m pip install slither-analyzer==0.11.6
slither --version
```

**What you should see:** `Installed openzeppelin-contracts tag=v5.5.0@fcbae53…`, your prompt starts with `(.venv)`,
pip ends with `Successfully installed … slither-analyzer-0.11.6 …`, and `slither --version` prints `0.11.6`.

Save **this file** as `GUIDE.md` in the `smart-contract-security` folder. Then:

```bash
claude -n security-day
```

**Prompt (plan mode):**
> Delete the sample Counter files (src/Counter.sol, test/Counter.t.sol, script/Counter.s.sol). Add to .gitignore:
> `.venv/`, `.claude/worktrees/`, `audit/**/*.log`, `audit/**/*.err`. In CLAUDE.md, under "How to work with me", add:
> "Never edit a test to make it pass; tell me instead.", "src/vulnerable/ is broken on purpose: never fix it, and never
> copy its bugs into src/fixed/.", and "Slither runs from the venv: `source .venv/Scripts/activate` first." Run forge
> build. Then commit GUIDE.md, the OpenZeppelin submodule (.gitmodules, lib/, foundry.lock), .gitignore, CLAUDE.md and
> the deletions together, and push.

**You check:** `!git status` is clean, and `!git status --ignored --short` lists `.venv/` as ignored (`!! .venv/`).
The venv must never be committed: it's hundreds of MB of Windows-only files.

**Done when:** `!forge build` prints `Compiler run successful!` (or "No files changed").

**Commit:** `Add GUIDE.md, OpenZeppelin v5.5.0 and Slither venv rules, remove sample Counter`

---

## Step 1 — Two vulnerable contracts, and attacks that work (about 50 min)

**Learn.** You're the attacker today. Claude writes the two broken contracts exactly as section 2 describes them, and
the attack tests. Your job is to find the bug line in each **before** you run anything, then prove it with a test.
The attacker in bug 1 is a small contract, `RefundBlocker`, with a `receive()` that always reverts. Bug 2 needs no
attacker contract at all: Mallory just calls `initialize`. Both contracts go in `src/vulnerable/` with a
`DO NOT DEPLOY` comment.

**Predict** (write it down): in the crowdfund attack, after `refundAll()` reverts, what is `alice.balance`? (She
started with 10 ETH and contributed 3.) What's the crowdfund's balance?

**Prompt (plan mode):**
> Create two deliberately vulnerable contracts for a security lab (pragma ^0.8.24, MIT, NatSpec "DO NOT DEPLOY"), and
> mark each bug with a `// BUG:` comment:
> 1. src/vulnerable/VulnerableCrowdfund.sol: creator, goal, deadline (constructor(goal_, duration)), totalRaised,
>    mapping contributions, address[] contributors. contribute() payable (before deadline, value > 0, push to
>    contributors on first contribution). claimFunds(): creator only, after deadline, totalRaised >= goal, sends the whole
>    balance. refundAll(): after deadline, totalRaised < goal, loops over contributors: set contribution to 0, send it
>    with call, `require(ok, "refund failed")`. Use require strings: "crowdfund closed", "send some ETH", "not
>    creator", "crowdfund open", "goal not reached", "goal reached", "transfer failed".
> 2. src/vulnerable/VulnerableRewardsVault.sol: `is UUPSUpgradeable` (OpenZeppelin), `address public owner`, event
>    Paid. initialize(address owner_) external with NO initializer modifier and no constructor. receive() payable.
>    pay(address payable to, uint256 amount): require owner ("not owner"), emit, send with call ("payment failed").
>    _authorizeUpgrade requires owner.
>
> Tests, exactly these names, amounts in ether:
> - test/CrowdfundAttack.t.sol: a `RefundBlocker` contract with `attack(address crowdfund)` payable that calls
>   contribute, and a receive() that reverts "no refunds, thanks". `CrowdfundAttackTest`: creator, alice, bob, mallory
>   from makeAddr; deal alice and bob 10 ether, mallory 1 ether. test_AttackWorksOnVulnerableCrowdfund: goal 10 ether,
>   7 days; alice 3, bob 4, mallory's blocker 0.01; warp 7 days; refundAll reverts "refund failed"; claimFunds by
>   creator reverts "goal not reached"; crowdfund balance is 7.01 ether, alice 7 ether, bob 6 ether. Messages on asserts.
> - test/VaultAttack.t.sol: test_AttackWorksOnVulnerableVault: deploy the implementation and an ERC1967Proxy that
>   calls initialize(treasury); deal the vault 100 ether; mallory calls initialize(mallory) then pay(mallory, 100 ether);
>   assert owner is mallory, mallory has 100 ether, vault has 0.
> Run forge fmt and forge test -vv.

**You check:**
- Open `src/vulnerable/VulnerableCrowdfund.sol`, function `refundAll()`. Find the one line that lets a single
  contributor stop everyone. (It's `require(ok, "refund failed");` inside the loop.) Ask Claude: *"If I deleted that
  require, would the crowdfund be safe? What would happen to the blocker's 0.01 ETH, and why is that still bad
  practice?"*
- Open `src/vulnerable/VulnerableRewardsVault.sol`, function `initialize`. Compare it with `initialize` in your
  upgradeable stablecoin's `src/StableCoin.sol`. Which word is missing?
- Read the attack as a trace (Level up 26):

```text
!forge test --mt test_AttackWorksOnVulnerableCrowdfund -vvvv
```

**What you should see** (addresses differ):

```text
    ├─ [25217] VulnerableCrowdfund::refundAll()
    │   ├─ [0] alice::fallback{value: 3000000000000000000}()
    │   │   └─ ← [Stop]
    │   ├─ [0] bob::fallback{value: 4000000000000000000}()
    │   │   └─ ← [Stop]
    │   ├─ [349] RefundBlocker::receive{value: 10000000000000000}()
    │   │   └─ ← [Revert] no refunds, thanks
    │   └─ ← [Revert] refund failed
```

Alice and Bob **were** paid inside the transaction, then the revert undid everything. That's why `alice.balance` is
7 ether at the end, not 10. Compare with your Predict.

- Now the vault: `!forge test --mt test_AttackWorksOnVulnerableVault -vvvv`. Find
  `VulnerableRewardsVault::initialize(mallory: …) [delegatecall]` under `ERC1967Proxy::fallback`. The word
  `delegatecall` is the proxy running the implementation's code on the **proxy's** storage: that's where `owner` changes.

**Done when:** `!forge test -vv` ends with `2 tests passed, 0 failed` (both attacks work) and `!forge fmt --check`
prints nothing. Then push: worktrees start from `origin/main`, so Step 2 needs this commit on GitHub.

**Commit:** `Add two vulnerable contracts with working attack tests`, then `!git push`.

---

## Step 2 — Fix both at once, in two worktrees (about 60 min)

**Learn.** Two independent fixes, in different files:

| Job | Files it may touch | Who writes it |
|---|---|---|
| fix-crowdfund | `src/fixed/Crowdfund.sol`, `test/CrowdfundAttack.t.sol` | you type `claimRefund()`, Claude the rest |
| fix-vault | `src/fixed/RewardsVault.sol`, `test/VaultAttack.t.sol` | Claude |

No shared file, so two sessions can work at once and the merge can't conflict. You start the vault session first, so
Claude works on it **while** you type your function in the other window. You'll have three Git Bash windows open, all
starting in the `smart-contract-security` folder:

- **Window ①:** your existing `security-day` session (main folder, branch `main`). Leave it open; you merge here later.
- **Window ②:** `claude -w fix-crowdfund`
- **Window ③:** `claude -w fix-vault`

A worktree is a fresh checkout, so its `lib/` submodules can be empty. Each session runs
`git submodule update --init` first.

**Window ③** (start it first):

```bash
cd smart-contract-security
claude -w fix-vault
```

**What you should see:** Claude Code starts, and the status line or `!pwd` shows
`…/smart-contract-security/.claude/worktrees/fix-vault`. `!git branch --show-current` prints `worktree-fix-vault`.

**Prompt (plan mode):**
> You're in a worktree for one job: fix the vault. Only create or edit src/fixed/RewardsVault.sol and
> test/VaultAttack.t.sol. First run git submodule update --init. Then create src/fixed/RewardsVault.sol: same as
> src/vulnerable/VulnerableRewardsVault.sol but `is Initializable, UUPSUpgradeable`, a constructor that calls
> _disableInitializers() (with the `/// @custom:oz-upgrades-unsafe-allow constructor` comment), and `initializer` on
> initialize. In test/VaultAttack.t.sol keep the existing test and add a helper _deployFixed() (implementation, proxy
> with initialize(treasury), 100 ether) and three tests:
> 1. test_AttackFailsOnFixedVault: mallory's initialize reverts with Initializable.InvalidInitialization.selector; her
>    pay reverts "not owner"; owner is still treasury; the vault still has 100 ether
> 2. test_ImplementationCannotBeInitialized: a bare RewardsVault (no proxy); initialize(mallory) reverts with
>    InvalidInitialization
> 3. test_OwnerCanStillPay: treasury pays alice 1 ether; alice has 1 ether, the vault 99
> Run forge fmt and forge test -vv, then commit "Fix the vault: initializer + _disableInitializers".

Approve the plan, then switch to window ② while it works.

**Window ②:**

```bash
cd smart-contract-security
claude -w fix-crowdfund
```

**Prompt (plan mode):**
> You're in a worktree for one job: fix the crowdfund. Only create or edit src/fixed/Crowdfund.sol and
> test/CrowdfundAttack.t.sol. First run git submodule update --init. Then create src/fixed/Crowdfund.sol from
> src/vulnerable/VulnerableCrowdfund.sol with three changes: contract name Crowdfund, no contributors array (and no push
> in contribute), and no refundAll(). Where refundAll was, leave only the comment
> `// claimRefund(): typed by hand`. Stop there and tell me when it builds; I'll type the function myself.

**Do it yourself.** Open the file **in the worktree**, not the one in the main folder:
`smart-contract-security/.claude/worktrees/fix-crowdfund/src/fixed/Crowdfund.sol`. (Typing it in
`smart-contract-security/src/fixed/` is the classic worktree mistake: that file doesn't exist there yet, and your
edit would land on the wrong branch.) Replace the comment with this function. Type it, don't paste it:

```solidity
    /// @notice If the goal was missed, each contributor pulls their own refund.
    function claimRefund() external {
        require(block.timestamp >= deadline, "crowdfund open");
        require(totalRaised < goal, "goal reached");
        uint256 amount = contributions[msg.sender];
        require(amount > 0, "nothing to refund");
        contributions[msg.sender] = 0;
        (bool ok,) = msg.sender.call{value: amount}("");
        require(ok, "refund failed");
    }
```

Line by line:
- **The two time/goal checks** are the same as in `refundAll()`: refunds only after the deadline, and only if the goal
  was missed.
- **`amount = contributions[msg.sender]`:** each caller can only ever touch **their own** record. That's the whole fix:
  no loop over other people.
- **`require(amount > 0, …)`:** a second claim finds 0 and stops.
- **`contributions[msg.sender] = 0;` before the `call`:** checks → effects → interactions (ETH Vault). If the
  receiver re-enters `claimRefund()` from its `receive()`, it finds 0.
- **`require(ok, "refund failed")`:** now it only reverts **this caller's** claim. A RefundBlocker blocks itself.

Then in window ②: `!forge fmt && forge build` → `Compiler run successful!`

**Predict:** in the fixed crowdfund with the same three contributors, what's the crowdfund's balance after alice and
bob claim and the blocker tries? Who loses money?

**Prompt (plan mode), window ②:**
> I typed claimRefund in src/fixed/Crowdfund.sol; review it but don't change it. In test/CrowdfundAttack.t.sol, add a
> `claim(address crowdfund)` function to RefundBlocker that calls Crowdfund(crowdfund).claimRefund(), keep the existing
> test, and add three tests:
> 1. test_AttackFailsOnFixedCrowdfund: same setup and amounts as the vulnerable test, on a Crowdfund; after the
>    deadline alice and bob claim, blocker.claim reverts "refund failed"; alice and bob have 10 ether each again; the
>    crowdfund keeps only 0.01 ether
> 2. test_RevertWhen_RefundClaimedTwice: alice contributes 3, claims after the deadline, a second claim reverts
>    "nothing to refund"
> 3. test_RevertWhen_RefundBeforeDeadline: alice contributes 3, claims before the deadline → "crowdfund open"
> Run forge fmt and forge test -vv, then commit "Fix the crowdfund: pull refunds with claimRefund (typed by hand)".

**You check (both windows):**
- In each window, `!git log --oneline -3` shows its own commit on its own branch, and `!git status` is clean.
- `!git diff main --stat` in window ③ lists only `src/fixed/RewardsVault.sol` and `test/VaultAttack.t.sol`; in window
  ② only `src/fixed/Crowdfund.sol` and `test/CrowdfundAttack.t.sol`. That's the "no shared files" promise, checked.
- Each window's `!forge test` shows `5 tests passed` (its 4 tests + the other contract's vulnerable test).

**Merge.** In **window ①** (main folder, branch `main`):

```text
!git merge --no-edit worktree-fix-vault
!git merge --no-edit worktree-fix-crowdfund
!forge test -vv
```

**What you should see:** the first merge says `Fast-forward`, the second makes a merge commit (`Merge made by the 'ort'
strategy`) with no conflicts, and the tests end with `8 tests passed, 0 failed`.

Now close the worktree sessions: `/exit` in windows ② and ③. Claude Code asks whether to keep or remove each worktree;
choose **remove**. The work is safe: it's merged into `main`. Then in window ①: `!git worktree list` shows only the
main folder.

**Break it on purpose** (window ①; Level up 2):

> In @src/fixed/RewardsVault.sol, remove the word `initializer` from initialize. Don't touch the tests. Run forge test
> and tell me which tests fail and why. Then put it back, and this time delete only the _disableInitializers(); line.
> Run forge test again, tell me which tests fail, then restore the file exactly and run forge test.

**What you should see:** without `initializer`, 2 tests fail (`test_AttackFailsOnFixedVault` and
`test_ImplementationCannotBeInitialized`, both `next call did not revert as expected`). Without
`_disableInitializers()`, only `test_ImplementationCannotBeInitialized` fails: the proxy is still safe, the bare
implementation isn't. After the restore, all 8 pass. Ask Claude: *"With OpenZeppelin v5's UUPSUpgradeable, could
Mallory do real damage by owning the bare implementation? Look at onlyProxy in UUPSUpgradeable.sol."* (The honest
answer: v5 blocks upgrades called on the implementation directly, so the damage is limited here; Wormhole's code had no
such check. You still disable initializers, because you don't rely on one library detail for safety.)

**Done when:** `!forge test -vv` shows `8 tests passed, 0 failed`, `!git diff` is empty, and after `!git push` CI is green.

**Commit:** the merge commit is your commit for this step; just `!git push`.

> **Stop here. Part A is done when** 8 tests pass on `main`, everything is pushed, CI is green and `git worktree list`
> shows only the main folder. Ask Claude in window ①: *"Write a 5-line 'where we are' note for tomorrow: what's built,
> what the tests prove, and that Part B starts with Slither."* Copy it somewhere, then `/exit`.

---

# Part B (day 2): scan it, triage it, report it

**Before you start:** re-read sections 2c, 2d and 2e and answer **Check your understanding** below. Then, in the
repo folder:

```bash
source .venv/Scripts/activate
claude --resume security-day
```

**First prompt after a resume** (Level up 21):
> Check git status and the last commits against yesterday's note. Then run forge test and show me the summary.

## Step 3 — Slither on your own contracts, and a CI gate (about 40 min)

**Learn.** You know exactly where the two bugs are. That makes this repo the perfect test **of the tool**: did Slither
find them, and how did it rate them? Slither runs `forge clean` and `forge build` itself, then runs its detectors.
`--filter-paths "lib|test|script"` hides findings in OpenZeppelin, forge-std and your tests (they're not in scope).

**Predict:** write down, for each bug, "found / not found" and the impact you expect Slither to give it.

In window ① (venv active):

```text
!slither . --filter-paths "lib|test|script"
```

**What you should see:** after the build lines, findings grouped by `Detector:`, ending with
`INFO:Slither:. analyzed (14 contracts with 102 detectors), 25 result(s) found`. 14 of them are in `src/vulnerable/`,
11 in `src/fixed/`. To see the impact of each detector, add `--checklist`:

```text
!slither . --filter-paths "lib|test|script" --checklist --show-ignored-findings 2>/dev/null | grep -A7 "^Summary"
```

```text
Summary
 - [reentrancy-eth](#reentrancy-eth) (1 results) (High)
 - [missing-zero-check](#missing-zero-check) (4 results) (Low)
 - [calls-loop](#calls-loop) (1 results) (Low)
 - [timestamp](#timestamp) (6 results) (Low)
 - [low-level-calls](#low-level-calls) (6 results) (Informational)
 - [cache-array-length](#cache-array-length) (1 results) (Optimization)
 - [immutable-states](#immutable-states) (6 results) (Optimization)
```

**Triage three findings by hand** (this is the skill; don't ask Claude yet). Find them in the full output:
1. **`reentrancy-eth` (High)** on `VulnerableCrowdfund.refundAll()`. Slither sees "state written after an external
   call" (the *next* loop turn sets `contributions[...] = 0` after this turn's `call`). Can a re-entering contributor
   get paid twice? Check: is its own record already 0 when it's paid? Can it call `contribute()` after the deadline?
2. **`calls-loop` (Low)** on the same function: "external calls inside a loop". Is this section 2a's bug?
3. **`missing-zero-check` (Low)** on `VulnerableRewardsVault.initialize(address).owner_`. Is "zero address" the real
   problem with this function?

Then create `audit/tool-check.md` **yourself** (it's your judgment, so type it) with this table filled in:

```markdown
| Bug (from the attack tests) | Real severity | Did Slither report it? | As what, which impact? |
|---|---|---|---|
| Crowdfund refund DoS | Critical | | |
| Vault: anyone can re-initialize | Critical | | |

| Slither's only High | My verdict | Why (name the line) |
|---|---|---|
| reentrancy-eth in refundAll() | | |
```

<details><summary>Compare after you've filled it in</summary>The refund DoS: reported, but only as <code>calls-loop</code>,
impact <b>Low</b>. The re-initialize bug: <b>not reported</b>; the only finding on that function is a Low zero-address
check, which misses the point (anyone can call it at all). The High <code>reentrancy-eth</code>: a <b>false
positive</b>; each contributor's record is set to 0 before its own call, and <code>contribute()</code> reverts after the
deadline, so re-entering pays nothing extra. So the tool's only High was noise, one Critical was labelled Low, and the
other Critical was invisible. That's why audits use tests and humans, not only tools.</details>

**Prompt (plan mode):** add the CI gate.
> Add a second job `slither` to .github/workflows/ci.yml, next to `test`: ubuntu-latest, permissions contents read,
> checkout with submodules recursive and persist-credentials false, foundry-rs/foundry-toolchain@v1, then
> `pipx install slither-analyzer==0.11.6`, then `slither . --filter-paths "lib|test|script|vulnerable" --fail-medium`
> with a comment saying src/vulnerable/ is excluded because it's broken on purpose. Don't change the test job.

**You check:** the gate must pass on the fixed code and fail on the vulnerable code. Run both:

```text
!slither . --filter-paths "lib|test|script|vulnerable" --fail-medium > /dev/null 2>&1; echo "fixed only: exit $?"
!slither . --filter-paths "lib|test|script" --fail-medium > /dev/null 2>&1; echo "with vulnerable: exit $?"
```

**What you should see:** `fixed only: exit 0` and `with vulnerable: exit 255` (any non-zero number means "fail"). A
gate you've never seen fail proves nothing. Note what the gate is: "no *new* Medium or High patterns in shipped code",
not "no bugs". Bug 2 would have passed it.

**Done when:** both exits are as above, `!git status` shows only `.github/workflows/ci.yml` and
`audit/tool-check.md`, and after the push both CI jobs (`test`, `slither`) are green.

**Commit:** `Add a Slither CI gate and my tool check of the two known bugs`, then `!git push`.

---

## Step 4 — Slither on all your repos, triaged in parallel (about 55 min)

**Learn.** Two scripts, both Claude-written, both run by **you** in a plain Git Bash window:
- `scripts/scan-all.sh` runs Slither in each repo next to this one and saves one report per repo. Deterministic: same
  input, same output.
- `scripts/triage.sh` starts one `claude -p` per report **in the background** (`&`), all at the same time, read-only
  (`--permission-mode plan`), each **inside its own repo folder** so it can read that repo's code. Then `wait`.

Why run `triage.sh` outside Claude Code? It starts Claude sessions; running them from inside another Claude session
only adds a layer that can ask for permissions. Keep it simple: a terminal runs the fan-out.

Your repos must be next to this one: `../eth-vault`, `../multisig-wallet`, `../timelock`, `../base-sepolia-token`,
`../upgradeable-stablecoin`, `../permit-yield-vault`. If one is missing, clone it with
`gh repo clone Syriacode/<name> -- --recurse-submodules` in the parent folder.

**Prompt (plan mode):**
> Write two bash scripts (set -euo pipefail, comments for a learner) to run from this repo's folder:
> 1. scripts/scan-all.sh: REPOS=(smart-contract-security eth-vault multisig-wallet timelock base-sepolia-token
>    upgradeable-stablecoin permit-yield-vault). Exit with a clear message if `slither` isn't on PATH ("run source
>    .venv/Scripts/activate first"). For each repo: if ../$repo/foundry.toml is missing print "$repo: SKIPPED" and go on;
>    otherwise cd into it and run `slither . --filter-paths "lib|test|script" --checklist --show-ignored-findings`,
>    stdout (minus the lines starting with `'forge `) to audit/slither/$repo.md, stderr to audit/slither/$repo.log (use
>    an absolute path, built from $PWD before the cd). Slither exits non-zero when it finds anything, so that must not
>    stop the loop. Print "$repo: FAILED (see log)" if the log has no "analyzed" line, else "$repo: N findings"
>    (count the "- [ ] ID-" lines).
> 2. scripts/triage.sh: for each audit/slither/*.md that has at least one "- [ ] ID-" line, run in the background, in
>    a subshell that cds into ../$repo: `claude -p "$PROMPT" --permission-mode plan < report > audit/triage/$repo.md
>    2> audit/triage/$repo.err` (absolute paths). Then wait, and print each repo's "Real issues" line. Use this PROMPT
>    exactly: "You are a smart contract auditor triaging Slither output for the repository in the current folder. The
>    Slither report is on stdin. For every finding (ID-0, ID-1, ...), open the code it points to and decide: REAL (an
>    attacker or an accident can trigger it and something is lost or broken), FALSE POSITIVE (the pattern is there,
>    but a check in the code makes it safe; name that check), or ACCEPTED (true, but harmless or intended). Do not
>    trust comments or names; read the code. Reply with only a Markdown table with the columns ID | Detector | Slither
>    impact | Where | Verdict | Your severity | Why (one sentence that names the deciding line), followed by one line:
>    "Real issues: N". Do not edit any file."
> Don't run them; I'll run them myself.

**You check:** open `scripts/scan-all.sh`. Find the `|| true` and say why it's there. Open `scripts/triage.sh`: find
the `&` and the `wait`, and the `cd` into `../$repo`. Ask Claude: *"What would go wrong if the cd were missing?"*
(Each session would start in this repo, and reading `../timelock/...` is outside its folder, which needs a permission
nobody is there to give.)

**Run the scan** in a **new Git Bash window** (window ④), in the repo folder:

```bash
source .venv/Scripts/activate
bash scripts/scan-all.sh
```

**What you should see** (about a minute; your counts can differ a little if your local repos differ from GitHub):

```text
smart-contract-security: 25 findings
eth-vault: 2 findings
multisig-wallet: 2 findings
timelock: 8 findings
base-sepolia-token: 1 findings
upgradeable-stablecoin: 1 findings
permit-yield-vault: 0 findings
```

Open `audit/slither/timelock.md`. Its top two: `arbitrary-send-eth` (**High**) on `Timelock.execute`, and
`incorrect-equality` (**Medium**) on `readyAt[id] == 0` in `cancel`. Hold that thought.

**Predict:** how long will 6 triage sessions take in parallel, compared with one? Which repo's triage do you expect to
take longest?

**Run the triage**, same window:

```bash
time bash scripts/triage.sh
```

**What you should see:** `permit-yield-vault: no findings, skipped`, six `started` lines at once, then (after a few
minutes, about as long as the slowest single one) one `Real issues: N` line per repo and the `time` total. If a file
in `audit/triage/` is empty, read the `.err` next to it (a usage limit, or a session that couldn't start) and rerun.

**You check: measure the triager before you trust it** (Level up 9). Open `audit/triage/smart-contract-security.md`.
You know the right answers from Step 3:
- `reentrancy-eth` on `refundAll()` should be **FALSE POSITIVE**.
- `calls-loop` on `refundAll()` should be **REAL**, and the "Your severity" column should be High or Critical, not Low.
- `missing-zero-check` on `VulnerableRewardsVault.initialize` is a test of depth: a strong triage says REAL, *for a
  different reason* (anyone can call it), not "add a zero check".
- Everything in `src/fixed/` should be FALSE POSITIVE or ACCEPTED.

Count how many of these it got right. If it missed the DoS or called the reentrancy real, say so in `AUDIT.md`
(Step 5); don't fix the triage by hand to make it look good.

**Then check its most important call yourself:** open `audit/triage/timelock.md` and `../timelock/src/Timelock.sol`.
- `arbitrary-send-eth` (High): `execute()` sends ETH to a `target` anyone passes in. But the `id` is
  `keccak256(target, value, data, salt)`, and only the **admin** can `queue` an id. Who decides the target, then? Is it
  a bug, or the job of a timelock?
- `incorrect-equality` (Medium): `readyAt[id] == 0` means "not queued". Could anyone make `readyAt[id]` equal 0 for a
  queued action, or nonzero for one that isn't?

Write your own verdict next to Claude's. If you disagree with it, you win, but write down the line that decides it.

**Done when:** `audit/slither/` has 7 reports, `audit/triage/` has 6 triage files, and you've written your verdicts
for the calibration check and the two timelock findings (in `audit/tool-check.md`, under a new heading
"Triage check"). `!git status` shows no `.log` or `.err` files (they're ignored).

**Commit:** `Scan all my contract repos with Slither and triage the reports in parallel`

---

## Step 5 — AUDIT.md, README, INTERVIEW (about 45 min)

**Learn.** The audit report is the deliverable an employer can read in two minutes. A standard finding has: **ID and
title**, **severity**, **where** (file, function), **description**, **impact**, **proof** (the test that shows it),
**recommendation**, and **status** (fixed in which file, proven by which test). Then a short "Automated analysis"
section with numbers, and **limitations** (what you didn't check). Start with a clean context (Level up 26).

```text
/clear
```

**Prompt (plan mode):**
> Read @GUIDE.md (Project overview only), @audit/tool-check.md, the four contracts in src/, the two test files, and the
> files in audit/slither/ and audit/triage/. Write AUDIT.md:
> 1. Summary: scope (src/vulnerable/, src/fixed/, plus Slither on my six earlier contract repos), method (attack tests in
>    Foundry, manual review, Slither 0.11.6, Claude triage checked by me), and a table of findings by severity.
> 2. Findings C-01 "Anyone can re-initialize the vault and take its ETH" and C-02 "One contributor can freeze every
>    refund", each with severity Critical, where, description, impact (with the numbers from the tests), proof (test name),
>    recommendation, status (fixed in src/fixed/..., proven by test ...). Mention Wormhole (C-01) and Akutars (C-02) in one
>    sentence each, as in the overview.
> 3. Automated analysis: what Slither reported on the two known bugs, copied from my tool-check table (not your own
>    view); then one table row per repo: findings by impact, real issues after triage, and my verdicts on the two timelock
>    findings. Say how many of the calibration answers the Claude triage got right, from my notes.
> 4. Limitations: no formal verification or fuzzing beyond the tests; Slither only (Aderyn is retired); my older repos
>    were scanned and triaged, not manually audited; local tests only; not a professional audit.
> Then fill in README.md (keep the title and run commands; add "What it does", "How to run the scans"
> (activate the venv, scan-all.sh, triage.sh), "Design decisions" (vulnerable and fixed side by side; pull payments;
> Initializable + _disableInitializers; Slither gate on fixed code only; triage in parallel with read-only claude -p
> sessions; worktrees for the two fixes), "Known limitations") and replace INTERVIEW.md with 5 questions and model
> answers, spoken style, 4–8 sentences each:
> 1. Walk me through the crowdfund refund bug and how you fixed it.
> 2. What's an unprotected initializer, and why call _disableInitializers() in the constructor?
> 3. What did Slither catch and miss on your two contracts, and what does that tell you about static analysis?
> 4. Slither reports a High in your timelock. How do you decide if it's real?
> 5. How would you run a security review of a small contract system from start to report?
> Use only facts from the files above. Run forge test once at the end.

**You check:**
- In `AUDIT.md`, every number has a source: 7.01 ETH and 100 ETH (tests), 25 / 2 / 2 / 8 / 1 / 1 / 0 findings
  (`audit/slither/`), the calibration score (your notes). Ask Claude to point to the source of any number you can't place.
- The "Automated analysis" verdicts on the timelock match **your** notes, not only Claude's triage.
- Say answer 3 out loud. A strong answer has numbers: "25 findings; the only High was a false positive; one Critical
  was labelled Low; the other wasn't reported at all".

**Done when:** `!forge test` shows `8 tests passed`, `!forge fmt --check` prints nothing, and after you push, both CI
jobs are green: `!gh run watch $(gh run list --branch main --limit 1 --json databaseId --jq '.[0].databaseId') --exit-status`.

**Commit:** `Add AUDIT.md, README and INTERVIEW for the security day`, then `!git push`.

---

## Check your understanding (answer these on day 2, before Part B)

1. A crowdfund has contributors A (2 ETH), B (5 ETH) and a RefundBlocker (1 ETH), in that order, and missed its goal.
   What happens when someone calls the vulnerable `refundAll()`? And with the fixed version, when all three claim?
   <details><summary>Answer</summary>Vulnerable: A and B are paid inside the transaction, the blocker's
   <code>receive()</code> reverts, the <code>require</code> fails, and everything is undone: all 8 ETH stay locked.
   Fixed: A gets 2, B gets 5, the blocker's own claim reverts, so only its own 1 ETH stays in the contract.</details>

2. Why does the order of the blocker in the list not matter for the vulnerable version?
   <details><summary>Answer</summary>One revert anywhere in a transaction undoes the whole transaction, including the
   payments made before it in the loop. First, middle or last, the result is the same.</details>

3. The fixed vault has `initializer` but you forget `_disableInitializers()`. Is the proxy safe? What isn't?
   <details><summary>Answer</summary>The proxy is safe: its <code>_initialized</code> is 1 after the deploy, so a
   second <code>initialize</code> reverts. The bare implementation isn't: its own storage was never initialized, so
   anyone can become its owner. With OpenZeppelin v5's <code>onlyProxy</code> on upgrades, the damage is limited, but
   in Wormhole's code that was the path to destroying the implementation.</details>

4. Slither's only High on your contracts was a false positive, and one Critical bug was reported as Low. Does that mean
   Slither is useless?
   <details><summary>Answer</summary>No. It's fast, free and repeatable, it did point at the DoS line, and as a CI gate
   it stops known bad patterns from coming back. But its impact labels are guesses about a pattern, not about your
   code, and it can't see logic bugs like a missing guard. Use it next to tests and manual review, and triage every
   finding.</details>

5. What's the difference between a false positive and "accepted"?
   <details><summary>Answer</summary>A false positive is a report that isn't true for this code: a check makes it safe
   (name the check). Accepted means it is true, but harmless or intended, like using <code>block.timestamp</code> for a
   7-day deadline.</details>

6. Why could the two fixes run in parallel worktrees, but the scan and the triage couldn't run in parallel with each
   other?
   <details><summary>Answer</summary>The fixes touched different files and didn't need each other's results. The
   triage needs the scan's report as its input, so it must wait for it. Parallel works for independent jobs only.</details>

7. Why did each `claude -p` session run inside its own repo folder, in plan mode?
   <details><summary>Answer</summary>Inside its folder it can read that repo's code without asking for permissions
   (and it loads that repo's <code>CLAUDE.md</code>). Plan mode makes it read-only, so six unattended sessions can't
   change anything in six repos.</details>

---

## Level up

**28. Run Claude in parallel only where the work doesn't overlap, and give each session its own place to write.**
For interactive jobs that edit code, start one session per job with `claude -w <name>` (push first: worktrees start
from `origin/main`), give each a list of files it may touch, run `git submodule update --init` in each, and type in the
**worktree's** copy of a file, not the main folder's. Check `git diff main --stat` before you merge, then remove the
worktrees. For the same read-only question asked of many inputs, use a script: `(cd repo && claude -p "…"
--permission-mode plan < input > output) &` per input, then `wait`. And before you trust a parallel reviewer on
inputs you can't check, run it once on an input whose answers you already know. (Phase 4)

When you've pushed, tell your roadmap chat **"done"** with the repo link.
