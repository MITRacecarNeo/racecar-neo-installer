# shellcheck shell=bash
# RC27-NEW: Ubuntu 24.04 WSL images have no busybox; setup.sh used 'busybox dos2unix' on
# racecar_tool.sh, which logged a command failure (post-check 9 FAIL) and left CRLF in place.

test_setup_without_busybox_converts_line_endings_and_logs_no_failure() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    sed -i 's/$/\r/' "$SDIR/racecar_tool.sh"        # as checked out with core.autocrlf=true
    hide_commands 'busybox'
    run_setup '3\n3\n'                               # 3) linux, 3) prereq
    if grep -q "$(printf '\r')" "$SDIR/racecar_tool.sh"; then fail "racecar_tool.sh still has CRLF"; fi
    log=$(ls "$SDIR"/.logs/setup_*.log | tail -n1)
    assert_not_contains "$log" "WARNING: Command exited with code [0-9]+: busybox"
    assert_contains "$SB/out" "\[PASS\].*Racecar tool is working"
}
