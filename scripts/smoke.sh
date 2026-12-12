#!/usr/bin/env bash
# smoke.sh — exercise the scripts that rewrite a working tree, inside a throwaway repository.
#
# Usage:
#   smoke.sh
#
# Builds a git repository under ${TMPDIR:-/tmp}/smoke-<time> with a main branch and a feature
# branch of three commits. Then runs ab.sh, fixup-into.sh and float-to-tip.sh against it and
# checks their exit codes and their effect on the tree. Runs dev-server.sh and `ab.sh --port`
# against a fake web-dev-server (a python3 http.server) and checks that they return through a
# pipe, restore on SIGTERM, and leave no shell behind. Checks the post-review.sh refusals,
# the diff-facts.sh facts on fixtures and the owner gate of its fact packs, the bash-guard.py
# decisions, the lanes, and the prose-check.sh hits on a fixture and on the markdown of this
# plugin. Also checks that every script in this directory answers --help with exit 0.
#
# Exit codes: 0 all checks passed · 1 a check failed.
set -uo pipefail

SCRIPTS=$(cd "$(dirname "$0")" && pwd)
WORK="${TMPDIR:-/tmp}/smoke-$(date +%Y%m%d-%H%M%S)"
WORK="${WORK//\/\//\/}"
FAILED=0

check() {
  # $1 description, $2 expected exit code, then the command
  local desc="$1" want="$2" got
  shift 2
  "$@" > "$WORK/last.log" 2>&1
  got=$?
  if [ "$got" = "$want" ]; then
    echo "ok    $desc"
  else
    echo "FAIL  $desc (exit $got, want $want)"
    sed 's/^/      | /' "$WORK/last.log" | tail -12
    FAILED=$((FAILED + 1))
  fi
}

expect() {
  # $1 description, $2 expected text, $3 actual text
  if [ "$2" = "$3" ]; then
    echo "ok    $1"
  else
    echo "FAIL  $1 (got '$3', want '$2')"
    FAILED=$((FAILED + 1))
  fi
}

bounded() {
  # $1 seconds, then the command. Exit 124 when the command still runs after that time.
  local secs="$1" pid i
  shift
  "$@" & pid=$!
  for ((i = 0; i < secs * 4; i++)); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.25
  done
  if kill -0 "$pid" 2>/dev/null; then
    pkill -P "$pid" 2>/dev/null
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    return 124
  fi
  wait "$pid"
}

mkdir -p "$WORK"
echo "work: $WORK"

echo "== help"
for f in "$SCRIPTS"/*.sh "$SCRIPTS"/facts/*.sh "$SCRIPTS"/../owners/*/facts/*.sh; do
  [ -e "$f" ] || continue
  case "$(basename "$f")" in smoke.sh) continue ;; esac
  check "$(basename "$f") --help" 0 "$f" --help
done
for f in "$SCRIPTS"/probe.cjs "$SCRIPTS"/probe-compare.cjs "$SCRIPTS"/visual-diffstat.cjs; do
  check "$(basename "$f") --help" 0 node "$f" --help
done

echo "== repository"
REPO="$WORK/repo"
git init -q -b main "$REPO"
cd "$REPO" || exit 1
git config user.email smoke@example.com
git config user.name smoke
git config commit.gpgsign false
git config rebase.autosquash true
printf 'one\n' > a.txt
git add a.txt && git commit -q -m "base"
git checkout -q -b feature
printf 'one\ntwo\n' > a.txt && git commit -qam "add two"
printf 'x\n' > b.txt && git add b.txt && git commit -q -m "add b"
printf 'one\ntwo\nthree\n' > a.txt && git commit -qam "add three"
TREE=$(git rev-parse 'HEAD^{tree}')

echo "== ab.sh"
check "ab.sh differs when the ref changes the output" 1 \
  "$SCRIPTS/ab.sh" --ref main --path a.txt -- cat a.txt
expect "ab.sh restored the path" "" "$(git status --porcelain)"
check "ab.sh identical when the command ignores the path" 0 \
  "$SCRIPTS/ab.sh" --ref main --path a.txt -- cat b.txt
check "ab.sh refuses an unknown ref" 2 \
  "$SCRIPTS/ab.sh" --ref nope --path a.txt -- cat a.txt
printf 'dirty\n' >> a.txt
check "ab.sh compares a dirty path with HEAD" 1 \
  "$SCRIPTS/ab.sh" --ref HEAD --path a.txt --out-dir "$WORK/ab-dirty" -- cat a.txt
expect "ab.sh side A has the HEAD file" "one two three" "$(tr '\n' ' ' < "$WORK/ab-dirty/A.log" | sed 's/ $//')"
expect "ab.sh side B has the dirty file" "one two three dirty" "$(tr '\n' ' ' < "$WORK/ab-dirty/B.log" | sed 's/ $//')"
expect "ab.sh kept the uncommitted change" "one two three dirty" "$(tr '\n' ' ' < a.txt | sed 's/ $//')"
expect "ab.sh deleted the snapshot ref" "" "$(git rev-parse --verify --quiet refs/worktree/ab-snapshot)"
git add a.txt
check "ab.sh compares a staged path with main" 1 \
  "$SCRIPTS/ab.sh" --ref main --path a.txt -- cat a.txt
expect "ab.sh kept the staged change" "M  a.txt" "$(git status --porcelain)"
git reset -q -- a.txt
"$SCRIPTS/ab.sh" --ref main --path a.txt -- sleep 60 > "$WORK/ab-term.log" 2>&1 & AB=$!
for _ in $(seq 1 120); do grep -q '^== A:' "$WORK/ab-term.log" 2>/dev/null && break; sleep 0.25; done
kill "$AB" 2>/dev/null
wait "$AB"
expect "ab.sh exits 130 on SIGTERM during A" 130 "$?"
expect "ab.sh restored the dirty path on SIGTERM" " M a.txt" "$(git status --porcelain)"
expect "ab.sh restored the dirty content on SIGTERM" "one two three dirty" "$(tr '\n' ' ' < a.txt | sed 's/ $//')"
git update-ref refs/worktree/ab-snapshot HEAD
check "ab.sh refuses while a snapshot ref is left" 2 \
  "$SCRIPTS/ab.sh" --ref main --path a.txt -- cat a.txt
expect "ab.sh kept the dirty path after the refusal" " M a.txt" "$(git status --porcelain)"
git update-ref -d refs/worktree/ab-snapshot
git checkout -q -- a.txt
# Two side branches: d/b.txt exists only in ab-ref, d/c.txt exists only in ab-files.
git checkout -q -b ab-ref
mkdir d && printf 'a\n' > d/a.txt && printf 'b\n' > d/b.txt && git add d && git commit -q -m "add d"
git checkout -q -b ab-files
git rm -q d/b.txt && printf 'c\n' > d/c.txt && git add d/c.txt && git commit -q -m "replace d/b with d/c"
check "ab.sh swaps the files that only one side has" 1 \
  "$SCRIPTS/ab.sh" --ref ab-ref --path d --out-dir "$WORK/ab-files" -- ls d
expect "ab.sh side A has only the ref files" "a.txt b.txt" "$(tr '\n' ' ' < "$WORK/ab-files/A.log" | sed 's/ $//')"
expect "ab.sh side B has only the HEAD files" "a.txt c.txt" "$(tr '\n' ' ' < "$WORK/ab-files/B.log" | sed 's/ $//')"
expect "ab.sh restored the added and deleted files" "" "$(git status --porcelain)"
printf 'mine\n' > d/b.txt
check "ab.sh refuses an untracked file that only the ref has" 2 \
  "$SCRIPTS/ab.sh" --ref ab-ref --path d -- ls d
grep -q "untracked d/b.txt" "$WORK/last.log"
expect "ab.sh names the untracked file" 0 "$?"
expect "ab.sh kept the untracked file" "mine" "$(cat d/b.txt)"
rm d/b.txt
git checkout -q feature && git branch -q -D ab-files ab-ref

echo "== dev-server.sh"
if command -v python3 >/dev/null; then
  # A fake web-dev-server: ps must show that name, so it is a python script, not a wrapper.
  mkdir -p node_modules/.bin dev
  cat > node_modules/.bin/web-dev-server <<'FAKE'
#!/usr/bin/env python3
import http.server, sys
port = int(sys.argv[sys.argv.index('--port') + 1])
http.server.ThreadingHTTPServer.allow_reuse_address = True
http.server.ThreadingHTTPServer(('', port), http.server.SimpleHTTPRequestHandler).serve_forever()
FAKE
  chmod +x node_modules/.bin/web-dev-server
  printf 'smoke\n' > dev/index.html
  printf 'node_modules/\ndev/\n' > .git/info/exclude
  PORT=8791
  while [ -n "$(lsof -ti "tcp:$PORT" -sTCP:LISTEN 2>/dev/null)" ]; do PORT=$((PORT + 1)); done
  check "dev-server.sh ensure returns through a pipe" 0 \
    bounded 30 bash -c "\"$SCRIPTS/dev-server.sh\" ensure --port $PORT --check a.txt | cat"
  expect "dev-server.sh left no shell behind" "" "$(pgrep -f "dev-server.sh ensure --port $PORT")"
  check "dev-server.sh restart returns through a pipe" 0 \
    bounded 30 bash -c "\"$SCRIPTS/dev-server.sh\" restart --port $PORT --check a.txt | cat"
  check "ab.sh --port restarts the server and differs" 1 \
    bounded 60 "$SCRIPTS/ab.sh" --ref main --path a.txt --port "$PORT" -- curl -s "localhost:$PORT/a.txt"
  expect "ab.sh --port restored the path" "" "$(git status --porcelain)"
  "$SCRIPTS/ab.sh" --ref main --path a.txt --port "$PORT" -- sleep 60 > "$WORK/interrupt.log" 2>&1 & AB=$!
  for _ in $(seq 1 120); do grep -q '^== A:' "$WORK/interrupt.log" 2>/dev/null && break; sleep 0.25; done
  kill "$AB" 2>/dev/null
  wait "$AB"
  expect "ab.sh --port exits 130 on SIGTERM during A" 130 "$?"
  expect "ab.sh --port restored the path on SIGTERM" "" "$(git status --porcelain)"
  check "dev-server.sh stop" 0 "$SCRIPTS/dev-server.sh" stop --port "$PORT"
  expect "dev-server.sh stop freed the port" "" "$(lsof -ti "tcp:$PORT" -sTCP:LISTEN 2>/dev/null)"
else
  echo "skip  dev-server.sh checks, python3 not found"
fi

echo "== fixup-into.sh"
printf 'x\ny\n' > b.txt
check "fixup-into.sh folds a path into an earlier commit" 0 \
  "$SCRIPTS/fixup-into.sh" --grep "add b" b.txt
expect "fixup-into.sh kept three commits" "3" "$(git rev-list --count main..HEAD)"
expect "fixup-into.sh put y into the add b commit" "x
y" "$(git show "$(git log --format=%H --grep='add b' main..HEAD)":b.txt)"
expect "fixup-into.sh left no fixup commit" "0" "$(git log --format=%s main..HEAD | grep -c '^fixup!')"
check "fixup-into.sh refuses a commit on main" 2 \
  "$SCRIPTS/fixup-into.sh" main --staged
check "fixup-into.sh refuses when nothing is staged" 2 \
  "$SCRIPTS/fixup-into.sh" --grep "add b" --staged
printf 'one\nTWO\n' > a.txt
check "fixup-into.sh aborts on a conflict" 1 \
  "$SCRIPTS/fixup-into.sh" --grep "add two" a.txt
expect "fixup-into.sh kept the fixup on the tip" "fixup! add two" "$(git log -1 --format=%s)"
git reset -q --hard HEAD~1

echo "== float-to-tip.sh"
TREE=$(git rev-parse 'HEAD^{tree}')
check "float-to-tip.sh moves a commit to the tip" 0 \
  "$SCRIPTS/float-to-tip.sh" --grep "add b"
expect "float-to-tip.sh tip is add b" "add b" "$(git log -1 --format=%s)"
expect "float-to-tip.sh tree unchanged" "$TREE" "$(git rev-parse 'HEAD^{tree}')"
check "float-to-tip.sh reports nothing to do on the tip" 0 \
  "$SCRIPTS/float-to-tip.sh" --grep "add b"
check "float-to-tip.sh aborts on a conflict" 1 \
  "$SCRIPTS/float-to-tip.sh" --grep "add two"
expect "float-to-tip.sh branch unchanged after abort" "add b" "$(git log -1 --format=%s)"
printf 'dirty\n' >> a.txt
check "float-to-tip.sh refuses a dirty tree" 2 \
  "$SCRIPTS/float-to-tip.sh" --grep "add three"
git checkout -q -- a.txt

echo "== post-review.sh"
# shellcheck source=lib/conventional-label.sh
. "$SCRIPTS/lib/conventional-label.sh"
check "the label check refuses praise, which the review never posts" 1 \
  check_conventional_label "**praise:** clean tests"
check "the label check accepts a decorated issue" 0 \
  check_conventional_label "**issue (logic, blocking):** wrong branch"
check "the label check refuses a nitpick, which triage records as a note" 1 \
  check_conventional_label "**nitpick:** spacing"
check "the label check accepts a note" 0 \
  check_conventional_label "**note (reuse):** a helper exists"
printf '{"findings": []}\n' > "$WORK/post.json"
check "post-review.sh refuses a run without --head" 2 \
  "$SCRIPTS/post-review.sh" --findings "$WORK/post.json" --dry-run
POST_HEAD=$(printf 'a%.0s' {1..40})
post_json() {  # post_json <name> <findings JSON array>
  printf '{"findings": %s}\n' "$2" > "$WORK/post-$1.json"
}
post_json status '[{"file": "a", "line": 1, "message": "**issue (logic, blocking):** x", "status": "maybe"}]'
check "post-review.sh refuses a status outside the vocabulary" 2 \
  "$SCRIPTS/post-review.sh" --head "$POST_HEAD" --findings "$WORK/post-status.json" --dry-run
post_json nodup '[{"file": "a", "line": 1, "message": "**issue (logic, blocking):** x", "status": "already raised (bot, 5)"}]'
check "post-review.sh refuses an already raised finding without a dup thread" 2 \
  "$SCRIPTS/post-review.sh" --head "$POST_HEAD" --findings "$WORK/post-nodup.json" --dry-run
post_json verdict '[{"file": "a", "line": 1, "message": "**issue (logic, blocking):** x", "dup": {"id": 5, "verdict": "agrees"}}]'
check "post-review.sh refuses a dup verdict outside the vocabulary" 2 \
  "$SCRIPTS/post-review.sh" --head "$POST_HEAD" --findings "$WORK/post-verdict.json" --dry-run
post_json confirms '[{"file": "a", "line": 1, "message": "**issue (logic, blocking):** x", "dup": {"id": 5, "verdict": "confirms"}}]'
check "post-review.sh refuses a run where every finding confirms a thread" 2 \
  "$SCRIPTS/post-review.sh" --head "$POST_HEAD" --findings "$WORK/post-confirms.json" --dry-run
# A fake gh: PR 1 at $POST_HEAD, no threads, src/a.js with the hunks 1-4 and 21-25 and a
# binary file without a patch.
mkdir -p "$WORK/fakegh"
cat > "$WORK/fakegh/gh" <<'GH'
#!/usr/bin/env bash
jqx=""; prev=""
for a in "$@"; do [ "$prev" = --jq ] && jqx=$a; prev=$a; done
case "$*" in
  "pr view"*) out="{\"id\": \"PR_1\", \"number\": 1, \"headRefOid\": \"$FAKE_HEAD\", \"url\": \"https://github.com/o/r/pull/1\"}" ;;
  *pulls/1/files*) out='[{"filename": "src/a.js", "patch": "@@ -1,3 +1,4 @@\n a\n+b\n c\n d\n@@ -20,2 +21,5 @@ x\n e\n+f\n+g\n+h\n i"}, {"filename": "shot.png"}]' ;;
  *pulls/1/comments*) out='[]' ;;
  *) echo "fake gh: unexpected call: $*" >&2; exit 1 ;;
esac
if [ -n "$jqx" ]; then printf '%s' "$out" | jq -r "$jqx"; else printf '%s\n' "$out"; fi
GH
chmod +x "$WORK/fakegh/gh"
post_fake() {  # post_fake <name> — a dry run of post-review.sh against the fake gh
  PATH="$WORK/fakegh:$PATH" FAKE_HEAD="$POST_HEAD" "$SCRIPTS/post-review.sh" --head "$POST_HEAD" \
    --findings "$WORK/post-$1.json" --dry-run
}
post_json inhunk '[{"file": "src/a.js", "line": 22, "message": "**issue (logic):** x"}, {"file": "shot.png", "line": 1, "message": "**note:** y"}]'
check "post-review.sh takes a line anchor in a hunk, and a file without a patch" 0 post_fake inhunk
post_json outside '[{"file": "src/a.js", "line": 10, "message": "**issue (logic):** x"}, {"file": "src/b.js", "line": 3, "message": "**issue (logic):** y"}]'
check "post-review.sh refuses a line anchor outside the hunks of the diff" 2 post_fake outside
expect "post-review.sh names the hunks of a refused line anchor" \
  "  finding 0: src/a.js:10 is outside the hunks (1-4, 21-25)|  finding 1: src/b.js:3 is in no file of the diff" \
  "$(grep '^  finding' "$WORK/last.log" | paste -sd'|' -)"
post_json summaryonly '[{"file": "src/a.js", "line": 10, "message": "**issue (logic):** x", "summary_only": true}]'
check "post-review.sh takes a line outside the hunks for a summary-only finding" 0 post_fake summaryonly

echo "== diff-facts.sh"
# Three packages import the changed module, and a unit test asserts CSS.
SCREENING_REPO="$WORK/screening"
git init -q -b main "$SCREENING_REPO"
(
  cd "$SCREENING_REPO" || exit 1
  git config user.email smoke@example.com; git config user.name smoke; git config commit.gpgsign false
  mkdir -p packages/core/src packages/a/src packages/b/src packages/c/src packages/core/test
  printf 'export const M = 1;\n' > packages/core/src/vaadin-core-mixin.js
  printf ':host { color: red; }\n' > packages/core/src/vaadin-core-styles.css
  mkdir -p guidelines && printf '# Testing\n\n- Prefer visual tests over unit tests for CSS.\n' > guidelines/testing.md
  for p in a b c; do
    printf "import { M } from '@vaadin/core/src/vaadin-core-mixin.js';\n" > "packages/$p/src/vaadin-$p.js"
  done
  git add . && git commit -q -m base
  git remote add origin https://github.com/vaadin/web-components.git
  git update-ref refs/remotes/origin/main HEAD
  git checkout -q -b feature
  printf 'export const M = 2;\nconst b = child.$.button;\n' > packages/core/src/vaadin-core-mixin.js
  printf ':host { color: blue; }\n' > packages/core/src/vaadin-core-styles.css
  printf "it('x', () => {\n  expect(getComputedStyle(el).color).to.equal('blue');\n});\n" > packages/core/test/core.test.js
  git add . && git commit -q -m change
)
SCREENING_BASE=$(git -C "$SCREENING_REPO" rev-parse HEAD~1)
SCREENING_HEAD=$(git -C "$SCREENING_REPO" rev-parse HEAD)
(cd "$SCREENING_REPO" && REVIEW_FLOW_DIR="$WORK/none" "$SCRIPTS/diff-facts.sh" --base "$SCREENING_BASE" \
  --head "$SCREENING_HEAD") > "$WORK/diff-facts.log" 2>&1
expect "diff-facts.sh counts three importing packages" \
  "reach: packages/core/src/vaadin-core-mixin.js -> 3 other packages [a b c]" \
  "$(grep '^reach: packages/core/src/vaadin-core-mixin.js' "$WORK/diff-facts.log")"
expect "diff-facts.sh flags CSS that a unit test asserts" \
  "css_unit_assertions: packages/core/test/core.test.js:2" "$(grep '^css_unit_assertions:' "$WORK/diff-facts.log")"
expect "diff-facts.sh names the rule behind the CSS hits" \
  "css_rule: guidelines/testing.md:3" "$(grep '^css_rule:' "$WORK/diff-facts.log")"
expect "diff-facts.sh lists a new test file with its size" \
  "new_test_files: packages/core/test/core.test.js (3 lines) for 5 changed production lines" "$(grep '^new_test_files:' "$WORK/diff-facts.log")"
expect "diff-facts.sh lists a read of the shadow DOM of another element" \
  "shadow_reach: packages/core/src/vaadin-core-mixin.js:2 child.$.button" "$(grep '^shadow_reach:' "$WORK/diff-facts.log")"
expect "diff-facts.sh prints the rule of the shadow DOM read" 1 \
  "$(grep -c '^rule: Each `shadow_reach` entry' "$WORK/diff-facts.log")"

# A Flow repository: the diff syncs a property, and the web component checkout declares it
# with notify and a default at the pinned tag. It also syncs `fileName`, which only another
# package declares, and uses `downloadButtonHidden` and `download()`, which only a commit after
# the tag declares.
FLOWFX="$WORK/flowfx"; WCFX="$WORK/wcfx"
git init -q -b main "$WCFX"
(
  cd "$WCFX" || exit 1
  git config user.email smoke@example.com; git config user.name smoke; git config commit.gpgsign false
  mkdir -p packages/x/src
  printf 'static get properties() {\n  return {\n    zoom: {\n      type: String,\n      value: %s,\n      notify: true,\n    },\n  };\n}\n  open() {\n  }\n' "'a'" > packages/x/src/vaadin-x.js
  mkdir -p packages/y/src
  printf 'static get properties() {\n  return {\n    fileName: {\n      type: String,\n    },\n  };\n}\n' > packages/y/src/vaadin-y.js
  git add . && git commit -q -m wc && git tag v1.0.0
  printf 'static get properties() {\n  return {\n    downloadButtonHidden: {\n      type: Boolean,\n    },\n  };\n}\n  download() {\n  }\n' > packages/x/src/vaadin-x-download-mixin.js
  git add . && git commit -q -m download
)
WCFX_LATER=$(git -C "$WCFX" rev-parse --short main)
git init -q -b main "$FLOWFX"
(
  cd "$FLOWFX" || exit 1
  git config user.email smoke@example.com; git config user.name smoke; git config commit.gpgsign false
  mkdir -p x-flow/src/main/java
  git remote add origin https://github.com/vaadin/flow-components.git
  printf '<project/>\n' > pom.xml
  printf '@NpmPackage(value = "@vaadin/x", version = "1.0.0")\nclass X {}\n' > x-flow/src/main/java/X.java
  git add . && git commit -q -m base
  printf '@NpmPackage(value = "@vaadin/x", version = "1.0.0")\nclass X {\n  @Synchronize(property = "zoom", value = "zoom-changed")\n  String getZoom() { return null; }\n  void setFileName(String f) { getElement().setProperty("fileName", f); }\n  void hideDownload() { getElement().setProperty("downloadButtonHidden", true); }\n  void download() { getElement().callJsFunction("download"); }\n  void open() { getElement().callJsFunction("open"); }\n}\n' > x-flow/src/main/java/X.java
  git add . && git commit -q -m change
)
(cd "$FLOWFX" && REVIEW_WC_DIR="$WCFX" "$SCRIPTS/diff-facts.sh" --base "$(git rev-parse HEAD~1)" \
  --head "$(git rev-parse HEAD)") > "$WORK/diff-facts-flow.log" 2>&1
expect "diff-facts.sh prints the web component declaration of a synced property" \
  "wc_property: zoom -> @vaadin/x@1.0.0 packages/x/src/vaadin-x.js:3 type=String value='a' notify=true" \
  "$(grep '^wc_property: zoom ' "$WORK/diff-facts-flow.log")"
expect "diff-facts.sh does not take the declaration of a property from another package" \
  "wc_property: fileName -> not declared in @vaadin/x@1.0.0 (a native, inherited or connector property)" \
  "$(grep '^wc_property: fileName ' "$WORK/diff-facts-flow.log")"
expect "diff-facts.sh names a property that only a commit after the pinned tag declares" \
  "wc_property: downloadButtonHidden -> not in @vaadin/x@1.0.0, declared after it at main ($WCFX_LATER) packages/x/src/vaadin-x-download-mixin.js:3" \
  "$(grep '^wc_property: downloadButtonHidden ' "$WORK/diff-facts-flow.log")"
expect "diff-facts.sh names a called method that only a commit after the pinned tag declares" \
  "wc_method: download -> not in @vaadin/x@1.0.0, declared after it at main ($WCFX_LATER) packages/x/src/vaadin-x-download-mixin.js:8" \
  "$(grep '^wc_method: download ' "$WORK/diff-facts-flow.log")"
expect "diff-facts.sh prints the declaration of a called method at the pinned tag" \
  "wc_method: open -> @vaadin/x@1.0.0 packages/x/src/vaadin-x.js:10" \
  "$(grep '^wc_method: open ' "$WORK/diff-facts-flow.log")"
expect "diff-facts.sh prints the rule of an API newer than the pinned version" 1 \
  "$(grep -c '^rule: A `declared after it` entry' "$WORK/diff-facts-flow.log")"
expect "diff-facts.sh prints no reach line in a Flow repository" \
  "" "$(grep -E '^(reach|flow_counterpart):' "$WORK/diff-facts-flow.log")"
expect "diff-facts.sh prints the first-sync rule of a notify property" 1 \
  "$(grep -c '^rule: A `wc_property` with `notify=true`' "$WORK/diff-facts-flow.log")"
echo "== bash-guard.py"
GUARD="$SCRIPTS/hooks/bash-guard.py"
guard() {  # guard <agent> <command> — prints deny or allow
  jq -cn --arg a "$1" --arg c "$2" '{tool_name: "Bash", agent_type: $a, tool_input: {command: $c}}' \
    | python3 -I "$GUARD" | grep -q '"permissionDecision": "deny"' && echo deny || echo allow
}
PLUGIN_NAME=$(jq -r .name "$SCRIPTS/../.claude-plugin/plugin.json")
R="$PLUGIN_NAME:change-reviewer"
expect "bash-guard.py allows git show" allow "$(guard $R 'git show abc123:a.js | head -5')"
expect "bash-guard.py allows git diff of two SHAs" allow "$(guard $R 'git diff abc123 def456 -- src/a.js')"
expect "bash-guard.py denies a redirect to a file" deny "$(guard $R 'grep -rn x src > out.txt')"
expect "bash-guard.py denies git checkout" deny "$(guard $R 'git checkout -- a.js')"
expect "bash-guard.py denies sed -i" deny "$(guard $R "sed -i '' s/a/b/ a.js")"
expect "bash-guard.py denies a test run" deny "$(guard $R 'yarn test --group core')"
expect "bash-guard.py denies command substitution" deny "$(guard $R 'echo $(id)')"
expect "bash-guard.py leaves other agents alone" allow "$(guard general-purpose 'rm -rf x')"
expect "bash-guard.py leaves a reviewer of another plugin alone" allow "$(guard other-plugin:code-reviewer 'rm -rf x')"

echo "== lanes"
# The lanes hold JavaScript, TypeScript and Java. A file of another language is neither.
LANES=$( . "$SCRIPTS/lib/lanes.sh"
  for p in src/a.test.ts src/FooTest.java src/FooIT.java src/a.ts src/Foo.java app/views.py src/a.go; do
    if printf '%s\n' "$p" | grep -qE "$TEST_RE"; then printf 'test:%s ' "$p"
    elif printf '%s\n' "$p" | grep -qE "$CODE_RE"; then printf 'code:%s ' "$p"
    else printf 'other:%s ' "$p"; fi
  done)
expect "lib/lanes.sh sorts JavaScript, TypeScript and Java files only" \
  "test:src/a.test.ts test:src/FooTest.java test:src/FooIT.java code:src/a.ts code:src/Foo.java other:app/views.py other:src/a.go " \
  "$LANES"

echo "== fact packs"
# A fixture with one production file and a PNG.
FX="$WORK/fixture"
git init -q -b main "$FX"
git -C "$FX" config user.email smoke@example.com
git -C "$FX" config user.name smoke
git -C "$FX" config commit.gpgsign false
mkdir -p "$FX/src"
printf 'export function a() {\n  return 1;\n}\n' > "$FX/src/a.js"
git -C "$FX" add -A && git -C "$FX" commit -q -m "base"
git -C "$FX" remote add origin "$FX" && git -C "$FX" fetch -q origin main
git -C "$FX" checkout -q -b topic
printf 'export function a() {\n  return 2;\n}\n' > "$FX/src/a.js"
printf '\211PNG\r\n\032\n\000\000\000\rIHDR\000\000\000\020\000\000\000\010\010\006\000\000\000' > "$FX/shot.png"
git -C "$FX" add -A && git -C "$FX" commit -q -m "fix: return two"
FX_HEAD=$(git -C "$FX" rev-parse HEAD)
# The provider contract and the owner gate: a pack of the owner directory runs with the
# contract flags and env, and the same pack under another owner does not run.
mkdir -p "$WORK/config/fixture-owner/facts" "$WORK/config/other-owner/facts"
cat > "$WORK/config/fixture-owner/facts/contract.sh" <<'PACK'
#!/usr/bin/env bash
[ "$1" = --base ] && [ "$3" = --head ] || { echo "error: no --base and --head"; exit 1; }
[ "$FACTS_PROD" = "src/a.js" ] || { echo "error: FACTS_PROD is '$FACTS_PROD'"; exit 1; }
[ -z "$FACTS_TESTS" ] && [ "$FACTS_OWNER" = fixture-owner ] \
  || { echo "error: FACTS_TESTS or FACTS_OWNER is wrong"; exit 1; }
echo "contract: ok"
PACK
chmod +x "$WORK/config/fixture-owner/facts/contract.sh"
git -C "$FX" remote set-url origin https://github.com/fixture-owner/x.git
(cd "$FX" && REVIEW_SKILLS_CONFIG_DIR="$WORK/config" "$SCRIPTS/diff-facts.sh" --base "$(git rev-parse HEAD~1)" \
  --head "$(git rev-parse HEAD)") > "$WORK/owner-facts.log" 2>&1
expect "diff-facts.sh runs a pack of the owner directory with the contract flags and env" \
  "fact_packs: fixture-owner/contract|contract: ok" \
  "$(grep '^fact_packs:' "$WORK/owner-facts.log")|$(grep '^contract:' "$WORK/owner-facts.log")"
mv "$WORK/config/fixture-owner/facts/contract.sh" "$WORK/config/other-owner/facts/contract.sh"
(cd "$FX" && REVIEW_SKILLS_CONFIG_DIR="$WORK/config" "$SCRIPTS/diff-facts.sh" --base "$(git rev-parse HEAD~1)" \
  --head "$(git rev-parse HEAD)") > "$WORK/owner-gate.log" 2>&1
expect "diff-facts.sh does not run the pack of another owner" \
  "fact_packs: none" "$(grep '^fact_packs:' "$WORK/owner-gate.log")"
echo "== past PRs"
# Only docs/retrospective.md cites a past PR or issue. The shorthand link example of
# comment-slop.md is data, not a citation.
PR_HITS=$(cd "$SCRIPTS/.." && grep -rnE '#[0-9]{3,}' agents references skills owners docs scripts \
  README.md CLAUDE.md 2>/dev/null \
  | grep -v -E '^(docs/retrospective\.md|scripts/smoke\.sh|skills/comment-cleanup/references/comment-slop\.md):' \
  || true)
expect "only docs/retrospective.md cites a past PR" "" "$PR_HITS"

echo "== owner names"
# The review core names an owner only in an owner/repo name, for example
# vaadin/web-components. A rule for one owner lives in owners/<owner>/rules.md.
ROOT="$SCRIPTS/.."
OWNER_HITS=$(cd "$ROOT" && grep -rn -i -w -E 'vaadin|lumo|aura' \
  agents references skills/pr-review skills/self-review \
  scripts/diff-facts.sh scripts/gh-context.sh scripts/post-review.sh \
  scripts/lib scripts/hooks $(ls -d scripts/facts 2>/dev/null) 2>/dev/null \
  | grep -v -i -E 'vaadin/[a-z0-9._-]+' || true)
expect "the review core names an owner only in an owner/repo citation" "" "$OWNER_HITS"

echo "== prose-check.sh"
# Lines 6, 7, 10 and 11 hold the hits. Each other line holds a banned word in a place that the
# check skips. Lines 10 and 11 hold a phrase that wraps.
PF="$WORK/prose.md"
cat > "$PF" <<'EOF'
---
description: A robust frontmatter line.
---
# A robust heading isn't checked

The script runs in order to check the text.
It handles the input properly.
Use `in order to` in a code span, and read [the guide](https://example.com/robust).
A robust line with a marker. <!-- prose-ok -->
Make sure that the branch exists. It is worth
noting that it's done; really!
> A robust quote.

| robust | table |

<!--
robust
-->
~~~js
// in order to
~~~
EOF
check "prose-check.sh exits 1 on a ban hit" 1 "$SCRIPTS/prose-check.sh" "$PF"
expect "prose-check.sh reports only the hits of the prose fixture" \
  "$PF:6 | ban | in order to | to|$PF:7 | flag | properly | name the behavior|$PF:10 | ban | It is worth noting | state the fact|$PF:11 | ban | ; | a period, or two sentences|$PF:11 | ban | it's | the full form, for example \`it is\`|$PF:11 | ban | ! | a period" \
  "$("$SCRIPTS/prose-check.sh" "$PF" | paste -sd '|' -)"
expect "prose-check.sh checks only the text field of list-comments.sh lines, across joined lines" \
  "src/robust.js:3 | flag | make sure | name the result, or delete the clause|src/a.js:9 | ban | in order to | to" \
  "$(printf 'src/robust.js:3 | inline | make sure the list is sorted\nsrc/a.js:9 | docblock | /** / * e.g. `in order to` code, in order / * to sync / */\n' \
    | "$SCRIPTS/prose-check.sh" --scope comment - | paste -sd '|' -)"
check "prose-check.sh refuses a comment line in another format" 2 \
  sh -c "printf 'in order to\n' | '$SCRIPTS/prose-check.sh' --scope comment -"
check "prose-check.sh refuses an unknown scope" 2 "$SCRIPTS/prose-check.sh" --scope bogus "$PF"
check "prose-check.sh refuses a missing input" 2 "$SCRIPTS/prose-check.sh"
mkdir -p "$WORK/pc/scripts" "$WORK/pc/references"
cp "$SCRIPTS/prose-check.sh" "$WORK/pc/scripts/"
printf '<!-- block:patterns -->\n| Pattern | Tier | Use instead | Scope |\n| --- | --- | --- | --- |\n| `/a|b/` | ban | x | all |\n<!-- /block -->\n' \
  > "$WORK/pc/references/banned-patterns.md"
check "prose-check.sh refuses a pattern row without 4 cells" 2 "$WORK/pc/scripts/prose-check.sh" "$PF"

# Every markdown file of this plugin obeys the ban tier, except the exempt files of the
# writing rule. A refusal or a crash of the check fails this check too.
PROSE_OUT=$(cd "$ROOT" && find agents references skills owners docs .claude/rules README.md CLAUDE.md \
  -name '*.md' -not -path docs/retrospective.md -not -path references/banned-patterns.md \
  -not -path skills/work-summary/assets/TEMPLATE.md \
  -print0 2>/dev/null | xargs -0 "$SCRIPTS/prose-check.sh" 2>&1)
PROSE_RC=$?
expect "the markdown of this plugin has no ban hit" "0|" \
  "$PROSE_RC|$(printf '%s\n' "$PROSE_OUT" | grep -E ' \| ban \| |^refuse:' || true)"

if [ "$FAILED" = 0 ]; then
  echo "RESULT: ok"
  rm -rf "$WORK"
  exit 0
fi
echo "RESULT: FAIL ($FAILED check(s) failed), files kept in $WORK"
exit 1
