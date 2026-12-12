# Pass rules

Every reviewer pass of `self-review` and `pr-review` reads this file first. Your prompt gives
the facts of the run: the review, the anchors, the change type, the intent, your lane, the
conventions docs, the Settled facts and the Open leads.

## Stakes

This is framework or library code. Its consumers are arbitrary downstream applications. Its
observable behavior is a contract, and its maintenance lasts for years. Judge it
accordingly.

## Load your input

- List the changed files once with `git diff --stat <base> <head>`. Use the literal SHAs of
  your prompt.
- Sort each changed file into one lane:
  - **tests**: a path with a `test/`, `tests/`, `__tests__/` or `it/` directory, or a name
    that ends in `.test.<ext>`, `.spec.<ext>`, `Test.java`, `IT.java` or `Tests.kt`.
  - **binary**: a file that `git diff` shows as `Bin`. Name it, but do not diff it.
  - **production**: every other file. Skip lock files, generated files and snapshots, unless
    a claim needs them.
- Read the diff of your lane once, with `git diff <base> <head> -- <files>`. Read a large
  diff file by file. Do not read a lane that your prompt does not name.
- When your prompt says `Checked out: no`, read the post-change content with
  `git show <head>:<path>`. Never read it from the working tree.
- Read the pre-change content with `git show <base>:<path>`.
- Read each conventions doc and the owner rules that your prompt names, whole and once. Their
  rules extend your checklist. Cite a rule as `src:<doc>:<line>`.

## Scope

Lines prefixed `+` in the diff are code that the author HAS ALREADY WRITTEN. Review their
quality. Never suggest that the author implement them. Report only the issues that this
change introduces, not the issues of pre-existing code.

## Read discipline

- Open a file outside the diff only when the hunk and its context cannot answer the question.
- Search once, narrowly. Grep the touched packages and their siblings, not the repository.
- When a claim depends on an absence in the whole repository, grep the repository and say so.
- Each Settled fact is authoritative. Do not derive it again, and do not open its source.
- If a finding requires a Settled fact to be wrong, report that as a finding with your
  reasoning, in one line.
- A `rule:` line among the Settled facts tells you how to judge the fact lines above it.
- You are read-only. Never edit, create, stage or commit a file. Never run a test, a script
  or a package manager. The orchestrator runs code at triage.

## Report

**Report, do not self-censor.** Every candidate with a nameable failure scenario or a concrete
cost goes in your report. Mark it `unverified` when you cannot verify it. Triage verifies the
findings, merges the duplicates and decides what the author fixes now. You do not know which
findings it keeps, so never drop a finding to pass a bar. Taste findings are wanted too.

Write one line per finding, at most 12 lines, the most severe consequence first:

```
<category> | <file>:<line> | <claim>[ | src:<file>:<line>][ | unverified]
```

- `<category>` is one category of your agent file.
- `<line>` is the one declaration that the claim is about, never a block or a range. Two
  passes that find one defect then land on one line.
- The claim is one sentence in three parts:
  - the trigger: the input, the action or the state that starts the defect
  - the break: what goes wrong
  - the exposure: how an end user, or a developer who calls the released code, meets it
- Leave out a part that you cannot name. Triage records such a finding as a note.
- Write no code block, no preamble and no narrative. A long result is cut from the end.
- `src:` names the line that proves a claim outside the anchored hunk. Write a pre-change
  line as `src:<base>:<path>:<line>`. A claim about code outside the hunk without `src:` is
  unverified.
- Give no severity letter. Triage sets the tier.
- When your checklist is clean, write `NO FINDINGS`. An empty reply is an error.
- After the findings, write `lead cleared: <lead, a few words> — <how, one clause>` for each
  Open lead of your pass that you closed without a finding.
- When your prompt lists `Reported in an earlier round:`, never report one of those again in
  any form. Look for what that round missed.
- When the effort ceiling binds, follow the drop order of your agent file. Then add one last
  line, `dropped: <what>`.

## Verify before reporting

- Verify a behavior claim against the pre-change source, never from the diff alone.
- A path that you did not read is a guess. Confirm that each consumer that you name
  references the changed code.
- If you cannot verify a claim, append `unverified`. If the verification disproves it, drop it.
