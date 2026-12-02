# shellcheck shell=bash
# RC27-104: racecar-venv needs tkinter (outreach utility/hsv-p_tuner.py). Ubuntu's deadsnakes
# python3.9 has it in a separate package, python3.9-tk; uv's Python 3.9 includes it. setup.sh and
# update.sh report it, with the command that adds it.

# racecar-venv's Python without tkinter, as with deadsnakes python3.9 but no python3.9-tk.
_hide_tkinter_in_venv() {
    echo "import sys; sys.modules['tkinter'] = None" > "$(venv_site)/zz_no_tkinter.pth"
}

# A deadsnakes-like Python 3.9 in /usr without tkinter (only what rc_tkinter_hint asks).
_fake_usr_python39_without_tk() {
    printf '%s\n' '#!/bin/sh' 'case "$2" in' \
        '  "import tkinter") echo "ModuleNotFoundError: No module named '"'"'tkinter'"'"'" >&2; exit 1 ;;' \
        '  *base_prefix*) echo /usr ;;' '  *version_info*) echo 3.9 ;;' 'esac' > "$SB/py39-no-tk"
    chmod +x "$SB/py39-no-tk"
}

test_setup_reports_tkinter() {
    make_fresh_installer
    run_setup '3\n3\n'                               # 3) linux, 3) prereq
    assert_contains "$SB/out" "\[PASS\].*tkinter available"
}

test_update_warns_with_the_apt_command_when_tkinter_is_missing() {
    make_install
    _hide_tkinter_in_venv
    run_update all --os linux
    assert_contains "$SB/out" "\[WARN\].*tkinter is missing"
    assert_contains "$SB/out" "hsv-p_tuner.py"
}

test_tkinter_hint_names_the_deadsnakes_package() {
    _fake_usr_python39_without_tk
    . "$SCRIPTS_SRC/installer_common.sh"
    if out=$(rc_tkinter_hint "$SB/py39-no-tk"); then fail "a Python without tkinter must be reported"; fi
    assert_eq "$out" "install it with: sudo apt install python3.9-tk"
    out=$(rc_tkinter_hint "$(command -v python3.9)") || fail "the test python3.9 has tkinter: $out"
    assert_eq "$out" ""
}
