# shellcheck shell=bash
# RC27-NEW: setup.sh must work when the installer folder's path contains spaces
# (e.g. ~/My Projects/racecar-neo-installer, or a Windows-style "Documents/BWSI 2027").

test_config_survives_a_path_with_spaces() {
    NEO="$HOME/My Projects/racecar-neo-installer"; RDIR="$NEO/racecar-student"; SDIR="$RDIR/scripts"
    make_fresh_installer
    run_setup '3\n3\n'                               # 3) linux, 3) prereq
    assert_file "$SDIR/.config"
    got=$(bash -c '. "$1" && printf "%s" "$RACECAR_ABSOLUTE_PATH"' _ "$SDIR/.config" 2>&1)
    assert_eq "$got" "$RDIR" "(RACECAR_ABSOLUTE_PATH after sourcing .config)"
    assert_contains "$SB/out" "\[PASS\].*Racecar tool is working"
    # A new shell must load the racecar tool without errors.
    out=$(HOME="$HOME" bash -c '. "$HOME/.bashrc" && racecar test' 2>&1)
    printf '%s\n' "$out" | grep -q "successfully" || fail "racecar test in a new shell: $out"
    printf '%s\n' "$out" | grep -qi "command not found\|No such file" && fail "errors in a new shell: $out"
    true
}

test_update_scripts_repairs_unquoted_path_with_spaces() {
    NEO="$HOME/My Projects/racecar-neo-installer"; RDIR="$NEO/racecar-student"; SDIR="$RDIR/scripts"
    make_install                                      # .config written the old way (unquoted)
    run_update scripts
    got=$(bash -c '. "$1" && printf "%s" "$RACECAR_ABSOLUTE_PATH"' _ "$SDIR/.config" 2>&1)
    assert_eq "$got" "$RDIR" "(RACECAR_ABSOLUTE_PATH after update.sh scripts)"
}
