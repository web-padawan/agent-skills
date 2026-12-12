---
name: self-review
description: Self-review the current branch (or its open PR) before opening or updating a PR. Detects the change type — bug fix, feature, refactor, chore — and runs three review passes in one parallel batch: a change pass (scope, behavior, the consumers of each public change, logic, fix correctness), a code pass (conventions, reuse, maintainability, comments) and a tests pass. A large feature gets a second round that looks for what the first missed. Never edits code — classifies findings A (must fix before merge) / B (follow-up) / note (no user meets it) and writes a FINDINGS.md fix list with a ready / needs-work verdict. Use on your own branch; not for reviewing someone else's PR (pr-review).
argument-hint: "[parent-PR-or-issue-url] [--fix|--feature|--refactor|--chore] [--rounds N]"
disable-model-invocation: true
allowed-tools: Read, Write, Glob, Grep, Task, Agent, SendMessage, AskUserQuestion, Bash(git:*), Bash(gh:*), Bash(yarn:*), Bash(npm:*), Bash(npx:*), Bash(pnpm:*), Bash(mvn:*), Bash(*/scripts/gh-context.sh:*), Bash(*/scripts/diff-facts.sh:*), Bash(*/scripts/ab.sh:*)
---

# Self-Review

You review your own current branch before it becomes a PR or updates a PR. The optional
input `$0` is the parent PR or issue that is the source of this branch.

Three rules outrank everything else:

- **Every step is read-only.** Never edit a tracked file.
- **Leave `HEAD` and the index exactly as you found them.** Never run commit, amend, push,
  `git add`, `stash`, `reset --hard`, or `git clean`.
- **This skill creates only the report.** It goes in the report directory, inside the git
  directory.

| Reference | Covers |
| --- | --- |
| [`../../references/review-rules.md`](../../references/review-rules.md) | Steps 1 to 6: the facts, the prompt template, the roll call, triage, tiers |
| [`references/report.md`](references/report.md) | Step 7: the report, the verdict |

Relative paths resolve from this file. If a read fails, use
`${CLAUDE_PLUGIN_ROOT}/references/<name>.md` or
`${CLAUDE_PLUGIN_ROOT}/skills/self-review/references/<name>.md`.

## Steps

1. **Load.** Resolve the plugin root to a literal path. Stop with the reason in these cases:
   - The branch is `main`, `master` or `maintenance/*`. Self-review runs on a topic branch.
   - `HEAD` is detached. Ask the user to check out the branch first.
   - `git status --porcelain --untracked-files=no` is not empty. Ask the user to commit or
     stash first.

   The head is `git rev-parse HEAD`. Keep it as `head0` too. The base is
   `git merge-base origin/<default branch> HEAD`. The report directory is
   `git rev-parse --path-format=absolute --git-path self-review`. The report is
   `<report directory>/<branch, with / as ->-FINDINGS.md`.

   Follow review-rules.md §1. A type flag of the user sets the type. When the user gave `$0`,
   read it with `${CLAUDE_PLUGIN_ROOT}/scripts/gh-context.sh <URL>`.
2. **Facts and leads.** Follow review-rules.md §2. When the user gave `$0`, its one-line
   summary is a Settled fact.
3. **Fan out.** Follow review-rules.md §3 and §4. Run all three passes.
4. **Assert nothing changed.** `git status --porcelain --untracked-files=no` must still be
   empty. If a pass edited anyway, restore those tracked files with `git checkout -- <path>`.
   Delete the files that the pass created, by path. Keep only its output as findings. Leave
   every untracked file that existed before alone.
5. **Triage.** Follow review-rules.md §5 and §6. Self-review keeps the notes. A kept finding
   is `confirmed`, or `accepted` when it needs no action: a false positive or a deliberate
   choice. Give each finding an id, `F1`, `F2` and so on.

   On a **fix**, prove the regression test when its test command is cheap. Run the changed
   tests against the production files of the base:
   `${CLAUDE_PLUGIN_ROOT}/scripts/ab.sh --ref <base> --path <prod file> ... -- <test command>`.
   A test that fails on A and passes on B is the regression test. No such test is an A
   finding of the category `tests`.
6. **Second round.** Run a second round when the user passed `--rounds N` above 1, or when
   a feature changes more than about 300 production lines. Run it only when this round added
   a confirmed A or B finding. Run step 3 again with the same prompts. At the end of each
   prompt, add:

   ```
   Reported in an earlier round:
   - <file>:<line> <claim>
   ```

   List every finding of the frozen list there, also the accepted ones and the notes. Do not
   load again, because the head did not change. Triage the new findings into the same list.
   Stop after N rounds, or after 2 rounds without `--rounds`. Also stop after a round with no
   new A or B finding.
7. **Report and verdict.** Follow report.md.
