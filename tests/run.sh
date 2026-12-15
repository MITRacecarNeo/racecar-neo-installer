#!/usr/bin/env bash
# Installer test runner. Hermetic: every test gets its own HOME, fake GitHub remotes (git
# url.insteadOf) and stub commands; nothing is downloaded and nothing outside the sandbox is
# written. Needs bash, git and python3 (with venv) on Linux or WSL, and python3.9 and python3.10 on
# PATH (for example from actions/setup-python): the sandboxes see those interpreters (the tested
# Pythons of tests/helpers.sh test_constraints), never the machine's uv.
#
#   bash tests/run.sh                 # all tests
#   bash tests/run.sh update          # only tests/test_update*.sh
#   SCRIPTS_SRC=/path/to/old/scripts bash tests/run.sh   # run the tests against other scripts
set -u
TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_DIR="$(dirname "$TESTS_DIR")"
export SCRIPTS_SRC="${SCRIPTS_SRC:-$REPO_DIR/racecar-student/scripts}"
TEST_ROOT="${TEST_ROOT:-$(mktemp -d "${TMPDIR:-/tmp}/racecar-installer-tests.XXXXXX")}"
mkdir -p "$TEST_ROOT"
export TEST_ROOT
# shellcheck source=tests/helpers.sh
. "$TESTS_DIR/helpers.sh"

filter="${1:-}"
total=0; failed=0; failed_names=""
for file in "$TESTS_DIR"/test_*"${filter}"*.sh; do
    [ -f "$file" ] || continue
    for t in $(grep -oE '^test_[A-Za-z0-9_]+' "$file" | sort -u); do
        total=$((total + 1))
        out="$TEST_ROOT/$t.out"
        # shellcheck disable=SC1090
        if ( . "$file"; sandbox_new "$t"; "$t" ) >"$out" 2>&1; then
            echo "PASS  $(basename "$file" .sh)::$t"
        else
            failed=$((failed + 1)); failed_names="$failed_names $t"
            echo "FAIL  $(basename "$file" .sh)::$t"
            sed 's/^/      | /' "$out" | tail -n 25
        fi
    done
done
echo "----"
echo "$((total - failed)) of $total tests passed (scripts under test: $SCRIPTS_SRC)"
[ "$failed" -eq 0 ] || { echo "Failed:$failed_names"; exit 1; }
