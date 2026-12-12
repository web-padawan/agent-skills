# Present and post

Give the review below. Render each finding of the frozen list as a Conventional Comment:

```
## Review: <PR title> (#<number>)

<2–3 sentences: what the PR does and how.>

**Result**: Looks good / Needs attention
<census by label: N issues (K blocking), N questions, N notes, N chores>

### Findings

[A] `path/to/file.ext:42` (valid: run)
**issue (behavior, blocking):** <the frozen claim>
<the one-line fix; verification when not obvious>

[B] `path/to/third.ext:88` (valid: unverified)
**question (behavior):** <the frozen claim, worded as a question?>
<what was checked, and what could not be>

### Notes

- `path/to/other.ext:17` **note (reuse):** <the frozen claim> (missing: trigger, break)

### Already on the PR

<N> findings match existing threads (<K> bot, <M> human) and are not offered for posting.
confirms: <thread ids>
contradicts: <one line each: the thread, and what the review found instead>
not reproduced: <open threads that no pass matched, each with your verdict>

### Dropped at triage

<one line: N findings dropped, and the reason classes. Names only, no claims.>
```

- Every finding carries its decorations, per the table of review-rules.md §6.
- The census counts only findings that are not `already raised` and not `dropped`. Omit
  **Already on the PR** when the PR has no thread.
- Give `Needs attention` whenever any `issue` exists, blocking or not. Give `Looks good` only
  when every finding is a `question`, a `note` or a `chore`. Then say that the code looks good.
- Name the `summary-only` findings. They go in the review body.

## Comment shape

Every comment is a [Conventional Comment](https://conventionalcomments.org). Render it from
the frozen list in this shape:

```
**<label> (<decorations>):** <subject — the frozen claim, one sentence>

<discussion — the one-line fix, then how it was verified when that is not obvious>
```

- The label line is bold, ends with a colon, and is the first line of the message.
- The subject is the claim as triage froze it. Do not soften or expand it here.
- The discussion is one short paragraph at most. It gives the fix, and the verification when
  a reader would otherwise have to trust you. Leave no trace of how you found the finding.
- Put every code element in backticks. A backtick also prevents an accidental user mention.
- Say why the problem matters. Name the scenario or the environment where it occurs.
- Use a matter-of-fact tone. Describe the code, not the author.

Good comments:

- `**issue (logic, blocking):** The null check on line 26 does not prevent the NPE — `userId` can still be null after validation.`
- `**issue (behavior, blocking):** The new SQL query on line 45 is vulnerable to injection.` with `Use a parameterized query.` as the discussion.
- `**question (behavior):** Does `removeAll()` still reach the guard the fix restored? I could not find a caller that exercises it.`

Bad comments:

- "Consider adding a public field" (when the diff already adds a public field)
- "This naming is wrong... actually it's correct" (self-contradictory) <!-- prose-ok -->
- `**issue (blocking):** This might leak the listener.` (an unverified claim posted as an issue, so it is a `question`)

## Post question

Send the review as text in a message of its own. Ask the post question in the next message,
as one `AskUserQuestion` with the header `Post`. The open dialog can hide the text above it.
So the question text carries the census, and the label and anchor of each finding that can
post:

```
Post these as comments on the PR? 1 issue (1 blocking), 1 note:
issue (behavior, blocking) `Foo.java:42`; note (reuse) `Bar.java:17`.
```

The options. Drop an option that would post nothing, or that would post the same as another:

- `Post without notes and chores`: one review, with a thread per `issue` and `question`.
- `Post all`: one review, with a thread per finding.
- `No — chat only`.

A free answer wins over the options. Set the status of each excluded finding to
`dropped excluded by reviewer`.

## Post

Call `${CLAUDE_PLUGIN_ROOT}/scripts/post-review.sh` with the findings file of Triage and the
head SHA of Load.

1. When the reviewer asked for a summary, write what clearing the findings earns to a file,
   and pass it as `--summary`. The script writes the census line itself.
2. Run the script once with `--dry-run`. Read the bodies that it prints.
3. Run it again without `--dry-run`. Give the link of each posted thread and of the review.

The script posts no `confirms` verdict, and posts a `contradicts` or `not fixed` verdict as a
reply into its thread. It refuses the whole batch on a bad label, status or anchor, and when
the head moved and a commented file changed. Then fix the batch, or review the new head. A
finding within two lines of an existing thread is skipped: triage that thread, then set `dup`
on the finding.
