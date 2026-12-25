# Review rules

`self-review` and `pr-review` share these rules. The skill file of each names the steps
that differ. The passes read [`pass-rules.md`](pass-rules.md) and their agent file.

## 1 Load

Write each fact as a literal value. Shell variables do not survive between tool calls, and
the passes never see them. Write the plugin root as a literal path too.

- **Anchors**: `base` and `head` as full SHAs. The skill file says how to get them.
- **Checked out**: `yes` when `git rev-parse HEAD` equals `head`. Otherwise `no`.
- **Shape**: run `git diff --stat <base> <head>` and `git log --oneline --reverse <base>..<head>`.
  Sort the files into the lanes of pass-rules.md, and count the production lines.
- **Conventions docs**: list each of these files that exists, in this order:
  `.github/review-instructions.md`, `.github/copilot-instructions.md`, `CONVENTIONS.md`,
  `AGENTS.md`, `CONTRIBUTING.md` and `CODING_STANDARDS.md`. Each pass already has the
  `CLAUDE.md` of the checkout in its context.
- **Owner rules**: the owner is the owner of the `upstream` remote, else of `origin`. When
  `<plugin root>/owners/<owner>/rules.md` exists, read it once. Its rules extend this file.
- **Diff facts**: run `<plugin root>/scripts/diff-facts.sh --base <base> --head <head>`. Each
  line after `=== DIFF_FACTS ===` is a Settled fact. Keep each `rule:` line with its facts.
- **Type**: set `fix`, `feature`, `refactor` or `chore`. Use the first source that applies:
  1. the type flag of the user
  2. a parent issue or PR: `bug` means fix, and `enhancement` means feature
  3. the Conventional Commits prefix of the PR title or of the commits, also with a scope or
     a `!`: `feat` is feature, `fix` is fix, `refactor` and `perf` are refactor, and `test`,
     `docs`, `chore`, `build` and `ci` are chore
  4. the diff shape, per the list below
- The diff shape gives the type:
  - a new export, public property, method or type declaration: feature
  - edits inside existing logic plus a test: fix
  - the same behavior moved or renamed: refactor
  - only tests, docs or build files: chore
- **Passes**: change, code and tests, for every author and every size. When no test file,
  no code file and no binary file changed, drop the tests pass and say so.

## 2 Facts and leads

Before the fan-out, verify what a pass would otherwise derive, at a call or two each.

- **Settled facts**: facts that you verified, one line each, with the evidence (`file:line`,
  a SHA, the command). Examples are CI at the head, the behavior of a shared helper, the
  pre-change behavior, and a consumer in another repository. A stale PR body is a Settled
  fact too.
- A note of the PR body that explains a choice is a Settled fact, for example a `[!NOTE]`
  block. Quote it, so that no pass reports the choice again.
- CI is a Settled fact. Name each red check, and say when it also fails on the base branch.
  When CI was not read, say that its state is unknown.
- State only the fact. Write "CI does not run the module with its own config", not "do not
  report the CI gap".
- Verify a fact before it becomes a Settled fact. An inference is a lead.
- **Open leads**: suspicions that you did not resolve. Each lead names one owner pass, as
  `[owner: change|code|tests]`. Other passes leave the lead alone.

## 3 Fan out

Launch every pass in one message, so that triage waits for one barrier. Use one Agent call
per pass, with the `subagent_type` and the `model` of this table. Omit `name`. A named agent
ends its turn idle, and its report does not return.

| Pass | `subagent_type` | `model` | Lane |
| --- | --- | --- | --- |
| change | `agent-skills:change-reviewer` | `opus` | production |
| code | `agent-skills:code-reviewer` | `opus` | production, and the comments beside it |
| tests | `agent-skills:test-reviewer` | `sonnet` | tests, and production for coverage |

Each prompt is this template. Fill every `<...>` and change nothing else. Write `- none` for
an empty slot. The Settled facts and Open leads are the same in every prompt.

The two `cat` commands carry literal absolute paths. The first one lists `pass-rules.md`, then
the owner rules when they exist. In the prompt of the code pass, it also lists
`<plugin root>/references/comments.md`. The second one lists the conventions docs. Omit it
when the repository has none.

```
Run these commands first, before you read the diff. They print the rules that you apply:
1. `cat <plugin root>/references/pass-rules.md <owner rules> <comment policy>`
2. `cat <conventions docs>`

Review: <PR URL, or the branch name>
Change type: <fix|feature|refactor|chore>
Base: `<base SHA>` · Head: `<head SHA>` · Checked out: <yes|no>
Intent: <the problem and the change, in one to three sentences>
Your lane: <the lane of the table>
Effort ceiling: about 25 tool calls. It is a ceiling, not a target.

Settled facts:
- <fact> (<evidence>)
Open leads:
- [owner: <pass>] <lead>

Your findings are the deliverable. Return them as your final report.
Do not write them to a file, and do not end your turn without them.
```

When the plugin agents are not available, use `general-purpose`. Then paste the body of
`agents/<name>.md` before the prompt.

A launch can be asynchronous. Then each report arrives as a notification. Wait for it, and do
not poll a listing tool. Write at most one line for each notification, for example
`Done: tests. Waiting on: change.` While you wait, check only what the passes cannot reach: a
consumer in another repository, a parent issue, a release note, a browser check.

## 4 Roll call

Before triage, print one line per pass with its finding count, for example
`change ✅ 5 findings`. A pass that returned no finding line and no `NO FINDINGS` lost its
report. Launch it again once. If it fails again, answer the questions of its agent file
yourself, and tag those findings `self-run`. Name a self-run pass in the review.

Each comment on the `drop:` line of the code pass is one finding of the category `comments`.
Its source is the comment policy.

## 5 Triage

Triage gives each finding two verdicts. **Valid** says whether the claim is true. **Useful**
says whether a user meets the defect, and when the author fixes it: `A`, `B` or `note`.

1. **Verify.** Set the valid verdict:
   - `run`: a test, a probe or a command showed the defect. Name the run.
   - `read`: the code proves the claim. Cite the line. Open the code outside the hunk first.
   - `unverified`: neither. Name the part that you could not check.
2. Drop a finding that the verification disproves.
3. Run the code when a run is cheap. A run beats a second read:
   - Run a test or a probe on the head when it is checked out, or in a temporary worktree.
   - For a fix, prove the regression test. Run the changed tests against the production files
     of the base: `<plugin root>/scripts/ab.sh --ref <base> --path <prod file> ... -- <test command>`.
     A test that fails on A and passes on B is the regression test. No such test is an A
     finding of the category `tests`.
   - Use a browser probe for a CSS or shadow DOM claim.
   - For a temporary worktree, run `git worktree add --detach <dir> <head>`. When the
     checkout has `node_modules`, link it into the worktree. Remove the worktree after the run.
   - Never run code of a fork head.
4. **Dedup.** The same file, line and claim from several passes is one finding. Keep the
   clearest wording. Two passes on one defect is a cross-check, not waste.
5. **Check the threads** of the PR.
   - A finding that makes the claim of an existing thread gets the status
     `already raised (<author>, <id>)`, with your verdict on the thread: `confirms` or
     `contradicts`. It never posts as a new comment.
   - A finding that a reply dismissed gets `dismissed (<author>, <id>)` and never posts.
   - A thread that a reply calls fixed, where the head does not fix it, gets `not fixed`.
   - Verify each open thread that no pass reproduced. A bot claim is a lead, not a fact.
6. **Add your own findings**, tagged `[orchestrator]`. An owned lead with no finding and no
   `lead cleared:` line is yours now.
7. **Ask three questions** of each finding. Write each answer in one clause:
   - **Trigger**: which input, action or state starts the defect?
   - **Break**: what goes wrong?
   - **Exposure**: how does a user meet it? A user is an end user, or a developer who calls
     the released code.
8. **Judge usefulness.** When all three answers exist, set the tier of §6: A or B. When an
   answer is missing, the finding is a `note`. Write `none` for the missing answer in its entry.
   A finding with a written source needs no answers, per §6.
   Example: "Extract the loop into a helper" has no trigger and no break, so it is a note.
9. Drop a finding that the author cannot act on:
   - rigor that the codebase does not follow
   - a pre-existing issue, a generic observation, or a restatement of the code
   - a question about the process of the author, or a CI gap that predates the change
   - a test that pins a vendor default, because it breaks on a version update
10. A finding that reverts a commit of the branch is intentional by default. Keep it only as
    a `question (design)`, or as a note.
11. **Label** each kept finding per §6.
12. **Freeze the list.** Each entry holds the file, the line, the useful verdict, the valid
    verdict, the category, the label, the status, the claim, the three answers, a one-line
    fix and the verification. The file is in the diff, and the line is in a hunk. Otherwise
    move the finding to the diff line that motivates it, or mark it `summary-only`. Every
    rendering comes from this list.

Each rendering reuses the lines of the list:

- Put every identifier in backticks.
- Write one short sentence per claim, with the one detail that makes it concrete.
- Assume that the author knows the code. Do not tell the trace again.

## 6 Tiers and labels

The tier is the useful verdict of a finding with all three answers of §5:

- **A: fix before merge.** Wrong behavior, a regression, a test that lets a real bug through,
  or a public API mistake that ships permanently. Also a lint or test failure, and an a11y or
  security break.
- **B: fix soon, a follow-up PR is fine.** A real defect that does not block the merge, for
  example a rare input or a coverage gap away from the core behavior.
- **note: no user meets it, and no written source asks for it.** Style, comment noise, member
  ordering, phrasing, technical debt, structure and "this should be split" recommendations. A
  note never blocks.

**A written source makes a finding B.** The source is a rule of a conventions doc, a rule of
the owner rules, a row of the comment policy, or a sibling module that shows the pattern. The
finding cites it with `src:`, and triage opened the source. Example: "the setter accepts a
negative size, and the setters of both sibling modules throw" is B. A finding of taste with no
source stays a note.

For new public API, a later breaking change is the break. The developer who calls the API
is the exposure. A red CI check answers all three questions. A `chore` needs no answers.

**Tie-breaker between A and B:** can a follow-up PR fix this without a breaking change or a
user-visible bug? No means A. The tie-breaker never overrides an explicit A below.

**The valid verdict caps the tier.** An `unverified` finding is B at most. A note needs no
verification.

**CI is authoritative.** A green check retires its class of finding. A red lint or test check
is A, with the check named in the claim. An advisory check is not an A. A pending check caps
a claim that depends on it at B.

The change type moves the A line:

- **feature**: anything in the new public surface that a later fix could not correct without
  a breaking change is A. That includes naming, defaults, event or data shape, and missing
  a11y wiring. A stated requirement with no implementation is A. Code that contradicts a
  promise of the new API docs is A, also on an experimental API. Internal debt stays B.
- **fix**: a symptom-only fix is A. A missing or non-failing regression test is A. The same
  bug in a released sibling is A. A fix that reverses a behavior that a test pins on purpose
  is A.
- **refactor**: any unexplained observable behavior change is A, also a weakened or deleted
  assertion in an existing test. New public API in a refactor is B at least.
- **chore**: nothing is A unless CI would fail.

Each category moves the line too:

- `api`: a promise with consumers that a later change cannot retract without a breaking change
  is A. With no consumer yet, it is B. A path to released behavior with no test is A.
- `scope`, `reuse`, `maintainability` and `comments` are notes without a written source.
- `conventions`: a violation that a CI check enforces is A. Without a written source, it is a
  note.
- `comments`: an API doc that is wrong about the code is B, because a developer reads it.
- `tests`: answer the three questions for a bug that the head has now. The trigger is an
  input that the shipped code mishandles, and the test does not catch it. Name that input.
- `tests`: a future regression is not a trigger. Example: "a regression that drops
  `url.search` goes unnoticed" is a note. For a fix, the bug of the fix is the trigger.
- `tests`: a test that lets a real bug through is A. An assertion that contradicts the intent
  is A. A path that another suite pins is B.
- `tests`: isolation, flakiness, fixture economy, structure and over-testing are notes without
  a written source.

A reader of the PR gets a [Conventional Comment](https://conventionalcomments.org), never a
tier letter:

| Valid | Tier | Label | Decorations |
| --- | --- | --- | --- |
| `run` or `read` | A | `issue` | `(<category>, blocking)` |
| `run` or `read` | B | `issue` | `(<category>, non-blocking)` |
| `unverified` | A or B | `question` | `(<category>)` |
| any | A or B, a human decides: AT verdict, design intent, semver call, parity | `question` | `(a11y)`, `(design)`, `(semver)` or `(parity)` |
| any | note | `note` | `(<category>)` |
| none | a process step, not a code change | `chore` | `(blocking)` when merge depends on it |

- Use only these labels. The first decoration is a category of an agent file. Use at most two
  decorations.
- An `issue` needs a source that contradicts the diff: a test, a convention, an API doc, the
  pre-change code, or a measurement. Without one, the finding is a `question` or a `note`.
- A `question` asks. Its discussion says what you checked and what you could not check.
- Pair every `issue` with its one-line fix.
- Never post `praise`.

## 7 Second round

Run a second round once, when the change has more than 300 production lines and the first
round confirmed an A or B finding. Launch only the change pass, with the same prompt. At the
end of the prompt, add:

```
Reported in an earlier round:
- <file>:<line> <claim>
```

List every finding of the frozen list there, also the accepted ones, the dropped ones and the
notes. Do not load again, because the head did not change. Triage the new findings into the
same list.
