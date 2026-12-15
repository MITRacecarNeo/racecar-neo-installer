# shellcheck shell=bash
# RC27-72: running setup.sh again is safe. It completes an existing installation and changes
# nothing that is already there (labs, library, simulator, racecar-venv, .config, ~/.bashrc).

_native_linux() { fake_proc "Linux version 6.8.0-49-generic" "6.8.0-49-generic"; }

# Every file (not directory) under the install and HOME, except logs, with its checksum.
_tree_sums() {
    ( cd "$HOME" && find . -path ./racecar-neo-installer/racecar-student/scripts/.logs -prune -o ! -type d -print0 \
        | sort -z | xargs -0 sha256sum )
}

test_second_run_changes_nothing_and_all_checks_pass() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _native_linux
    run_setup '' --yes --curriculum prereq
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    _tree_sums > "$SB/before.sums"
    : > "$SB/state/uv_calls"
    touch "$SB/marker"; sleep 1.1
    run_setup '' --yes --curriculum prereq
    assert_eq "$(rc)" 0 "(second run exit code)"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_contains "$SB/out" "already installed"
    _tree_sums > "$SB/after.sums"
    diff "$SB/before.sums" "$SB/after.sums" || fail "the second run changed files"
    changed=$(cd "$HOME" && find . -path ./racecar-neo-installer/racecar-student/scripts/.logs -prune -o ! -type d -newer "$SB/marker" -print)
    [ -z "$changed" ] || fail "the second run rewrote: $changed"
    assert_not_contains "$SB/state/uv_calls" "python install"
    assert_no_file "$SB/state/sudo_calls"
}

test_rerun_completes_a_partial_install_and_keeps_student_work() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    run_setup '3\n3\n'                                   # menus: 3) linux, 3) prereq
    echo "# my lab work" > "$RDIR/labs/lab_a/lab_a.py"
    sed -i 's/^RACECAR_TEAM=.*/RACECAR_TEAM=team7/' "$SDIR/.config"
    rm -rf "$RDIR/library" "$(venv_site)/racecar_student.pth"
    run_setup '3\n3\n'                                   # the student runs it again the same way
    assert_contains "$SB/out" "An existing installation was found"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_dir "$RDIR/library"
    assert_eq "$(cat "$(venv_site)/racecar_student.pth")" "$RDIR/library"
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "my lab work"
    assert_contains "$SDIR/.config" "^RACECAR_TEAM=team7$"
    [ "$(grep -c RACECAR_ALIASES "$HOME/.bashrc")" = 1 ] || fail ".bashrc wired twice"
}

test_rerun_asking_for_another_python_stops_without_changes() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    _native_linux
    run_setup '' --yes --curriculum prereq                # default Python
    _tree_sums > "$SB/before.sums"
    run_setup '' --yes --curriculum prereq --python 3.9
    assert_eq "$(rc)" 2
    assert_contains "$SB/out" "racecar-venv already uses Python 3.10"
    _tree_sums > "$SB/after.sums"
    diff "$SB/before.sums" "$SB/after.sums" || fail "files changed"
}

test_broken_venv_is_created_again() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    _native_linux
    run_setup '' --yes --curriculum prereq
    rm -f "$NEO/racecar-venv/bin/python"*                 # e.g. its Python was deleted
    run_setup '' --yes --curriculum prereq
    assert_contains "$SB/out" "racecar-venv exists but does not work"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    "$NEO/racecar-venv/bin/python3" -c 'import racecar_core' || fail "racecar-venv not usable"
}
