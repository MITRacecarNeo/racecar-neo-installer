# shellcheck shell=bash
# RC27-02 / RC27-70: macOS setup needs neither Homebrew (python@3.9 disabled 2026-10-15) nor the
# python.org package (sudo): uv installs racecar-venv's Python into the home folder.
# A fake macOS (uname/sw_vers/xcode-select stubs) runs the real mac branch of setup.sh; the fake
# uv (helpers.sh) answers with this machine's pythonX.Y.

_fake_mac_tools() {
    fake_macos 14.6.1
    hide_commands 'uname' 'sed'
    # GNU sed standing in for BSD sed (no GNU-only 'sed -i' without a suffix argument).
    printf '%s\n' '#!/bin/sh' 'if [ "$1" = "-i" ] && [ "$2" = "" ]; then shift 2; exec /bin/sed -i "$@"; fi' \
        'exec /bin/sed "$@"' > "$SB/bin/sed"
    printf '#!/bin/sh\n[ "$1" = -p ] && { echo /Library/Developer/CommandLineTools; exit 0; }\nexit 1\n' > "$SB/bin/xcode-select"
    # Homebrew is installed, but setup must not use it.
    printf '%s\n' '#!/bin/sh' 'echo "brew $*" >> "$SB/state/brew_calls"' 'exit 0' > "$SB/bin/brew"
    chmod +x "$SB/bin/"*
}

test_mac_setup_uses_uv_and_never_homebrew_or_sudo() {
    make_fresh_installer
    _fake_mac_tools
    RACECAR_SKIP_SIM=1 run_setup '2\n3\n'           # 2) mac, 3) prereq
    assert_eq "$(rc)" 0 "(setup.sh exit code)"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_no_file "$SB/state/brew_calls"
    assert_no_file "$SB/state/sudo_calls"
    assert_contains "$SB/state/uv_calls" "python install 3\.10"
    "$NEO/racecar-venv/bin/python3" -c 'import sys; assert sys.version_info[:2] == (3, 10)' || fail "racecar-venv is not Python 3.10"
    assert_file "$(venv_site)/racecar_student.pth"
    assert_contains "$HOME/.zshrc" "RACECAR_ALIASES"
    assert_contains "$HOME/.bashrc" "RACECAR_ALIASES"
}

test_mac_setup_installs_uv_when_missing() {
    make_fresh_installer
    _fake_mac_tools
    mv "$SB/bin/uv" "$SB/uv-binary"
    printf '%s\n' 'mkdir -p "$UV_INSTALL_DIR"' "cp '$SB/uv-binary' \"\$UV_INSTALL_DIR/uv\"" > "$SB/uv-install.sh"
    printf '%s\n' '#!/bin/sh' 'echo "curl $*" >> "$SB/state/curl_calls"' \
        'case "$*" in *astral.sh/uv/[0-9]*/install.sh*) cat "$SB/uv-install.sh"; exit 0 ;; esac' 'exit 22' > "$SB/bin/curl"
    chmod +x "$SB/bin/curl"
    RACECAR_SKIP_SIM=1 run_setup '2\n3\n' --python 3.9
    assert_file "$HOME/.local/bin/uv"
    assert_contains "$SB/state/uv_calls" "python install 3\.9"
    "$NEO/racecar-venv/bin/python3" -c 'import sys; assert sys.version_info[:2] == (3, 9)' || fail "racecar-venv is not Python 3.9"
    assert_no_file "$SB/state/brew_calls"
    assert_no_file "$SB/state/sudo_calls"
}

test_mac_python_failure_stops_with_instructions() {
    make_fresh_installer
    _fake_mac_tools
    : > "$SDIR/constraints/py3.42.txt"                # "tested", but uv cannot provide it
    RACECAR_SKIP_SIM=1 run_setup '2\n3\n' --python 3.42
    assert_contains "$SB/out" "Python 3.42 could not be installed"
    assert_no_file "$NEO/racecar-venv"
    assert_no_file "$SB/state/sudo_calls"
}
