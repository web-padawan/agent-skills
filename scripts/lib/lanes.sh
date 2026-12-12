# lanes.sh: sourced by diff-facts.sh. The test and code patterns, and the file lanes of a
# diff.
#
# Reads: BASE, HEAD
# Sets: TEST_RE, CODE_RE, CHANGED, BINARY_FILES, TEST_FILES, PROD_FILES
#
# The lists of files hold one path per word, each followed by a space.

# The lanes match references/pass-rules.md, so a pass reads only its own material: the
# test diff is most of a branch's line count.
TEST_RE='(^|/)(test|tests|__tests__|it)/|\.(test|spec)\.[cm]?[jt]sx?$|Test\.java$|IT\.java$|Tests?\.kt$'
# A file that a test can cover. Load drops the tests pass when the diff has none.
# The review skills support JavaScript, TypeScript and Java (with Kotlin) projects.
CODE_RE='\.([cm]?[jt]sx?|java|kt|css|scss|html|sh)$'

lanes_split() {  # lanes_split — CHANGED, BINARY_FILES, TEST_FILES and PROD_FILES of BASE..HEAD
  CHANGED=""
  TEST_FILES=""
  PROD_FILES=""
  BINARY_FILES=""
  if [ -n "$BASE" ]; then
    CHANGED=$(git diff --name-only --no-renames "$BASE..$HEAD" 2>/dev/null || echo "")
  fi
  if [ -n "$CHANGED" ]; then
    # Binaries get their own lane: named, not diffed (a patch would only hold a
    # `Bin N -> M bytes` stub), and never dropped — screenshot baselines are evidence.
    BINARY_FILES=$(git diff --numstat "$BASE..$HEAD" 2>/dev/null | awk -F'\t' '$1 == "-" && $2 == "-" { print $3 }' | tr '\n' ' ' || true)
    local text_changed="$CHANGED" bin
    if [ -n "$BINARY_FILES" ]; then
      for bin in $BINARY_FILES; do
        text_changed=$(printf '%s\n' "$text_changed" | grep -vxF "$bin" || true)
      done
    fi
    TEST_FILES=$(printf '%s\n' "$text_changed" | grep -E "$TEST_RE" | tr '\n' ' ' || true)
    PROD_FILES=$(printf '%s\n' "$text_changed" | grep -vE "$TEST_RE" | tr '\n' ' ' || true)
  fi
  return 0
}
