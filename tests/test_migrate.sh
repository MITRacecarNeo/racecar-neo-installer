# shellcheck shell=bash
# RC27-75: update.sh moves racecar-venv to another Python only when asked ('update.sh python',
# or 'update.sh all --python X.Y'): it recreates racecar-venv, installs the tested packages,
# re-wires the library and never touches labs. A plain 'update.sh all' keeps the venv.
# make_install gives a Python 3.9 racecar-venv; the sandbox default is 3.10 (helpers.sh).

_venv_version() { "$NEO/racecar-venv/bin/python3" -c 'import sys; print("%d.%d" % sys.version_info[:2])'; }
_labs_sums() { ( cd "$RDIR/labs" && find . -type f -print0 | sort -z | xargs -0 sha256sum ); }

test_all_without_python_flag_keeps_the_venv() {
    make_install
    cp "$NEO/racecar-venv/pyvenv.cfg" "$SB/pyvenv.before"
    run_update all --os linux
    assert_eq "$(rc)" 0
    assert_eq "$(_venv_version)" 3.9
    cmp -s "$NEO/racecar-venv/pyvenv.cfg" "$SB/pyvenv.before" || fail "racecar-venv was recreated"
    assert_contains "$SB/out" "racecar-venv uses Python 3.9; new installs use Python 3.10"
    assert_contains "$SB/out" "update.sh\" python"
}

test_python_action_moves_the_venv_and_keeps_labs() {
    make_install
    _labs_sums > "$SB/labs.before"
    run_update python --no-self-update
    assert_eq "$(rc)" 0 "(update.sh python exit code)"
    assert_eq "$(_venv_version)" 3.10
    assert_contains "$SB/out" "racecar-venv now uses Python 3.10 \(before: 3.9\)"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_eq "$(cat "$(venv_site)/racecar_student.pth")" "$RDIR/library"
    ( cd / && "$NEO/racecar-venv/bin/python3" -c 'import racecar_core, racecar_utils' ) || fail "library not importable"
    assert_contains "$SB/state/uv_calls" "-c $SDIR/constraints/py3.10.txt"
    _labs_sums > "$SB/labs.after"
    diff "$SB/labs.before" "$SB/labs.after" || fail "labs changed"
    ls "$SDIR"/.logs/racecar-venv-python3.9-packages_*.txt >/dev/null 2>&1 || fail "old package list not kept"
    assert_no_file "$NEO/racecar-venv.python3.9.old"
    # Running it again changes nothing.
    run_update python --no-self-update
    assert_contains "$SB/out" "already uses Python 3.10: nothing to change"
}

test_all_with_python_flag_updates_and_moves_after_one_reexec() {
    make_install
    run_update all --os linux --python 3.10
    assert_eq "$(rc)" 0
    [ "$(grep -c 'Re-running the updated update.sh' "$SB/out")" = 1 ] || fail "expected exactly one re-exec"
    assert_contains "$SB/out" "update.sh all --no-self-update --os linux --python 3.10"
    assert_eq "$(_venv_version)" 3.10
    assert_eq "$(lib_protocol)" 2
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.5"
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "my lab work"
}

test_failed_move_puts_the_old_venv_back() {
    make_install
    cp "$NEO/racecar-venv/pyvenv.cfg" "$SB/pyvenv.before"
    # uv can install Python, but installing the packages fails (e.g. the network drops).
    make_fake_uv "$SB/uv-real"
    printf '%s\n' '#!/bin/sh' '[ "$1" = pip ] && { echo "error: network unreachable" >&2; exit 2; }' \
        'exec "$SB/uv-real" "$@"' > "$SB/bin/uv"
    chmod +x "$SB/bin/uv"
    run_update python --no-self-update
    [ "$(rc)" != 0 ] || fail "update.sh python must fail"
    assert_contains "$SB/out" "previous racecar-venv \(Python 3.9\) was put back unchanged"
    assert_eq "$(_venv_version)" 3.9
    cmp -s "$NEO/racecar-venv/pyvenv.cfg" "$SB/pyvenv.before" || fail "old racecar-venv not restored"
    ( cd / && "$NEO/racecar-venv/bin/python3" -c 'import racecar_core' ) || fail "restored venv does not work"
}

test_python_flag_is_refused_with_other_actions_and_untested_versions() {
    make_install
    run_update library --python 3.10 --no-self-update
    assert_eq "$(rc)" 2
    assert_contains "$SB/out" "--python goes with 'all' or 'python'"
    run_update python --python 3.8 --no-self-update
    [ "$(rc)" != 0 ] || fail "untested Python must be refused"
    assert_contains "$SB/out" "Python 3.8 is not tested"
    assert_eq "$(_venv_version)" 3.9
}
