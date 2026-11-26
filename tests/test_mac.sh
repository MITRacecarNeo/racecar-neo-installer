# shellcheck shell=bash
# RC27-02: macOS setup must not depend on Homebrew's python@3.9 (disabled 2026-10-15).
# A fake macOS (uname/sw_vers/xcode-select/brew stubs) runs the real mac branch of setup.sh;
# the "installed" Python 3.9 is this machine's python3.9, hidden from PATH beforehand.

PY39_REAL=$(command -v python3.9 2>/dev/null || true)

_fake_mac_tools() {
    fake_macos 14.6.1
    hide_commands 'python3.9*' 'uname' 'sed'
    # GNU sed standing in for BSD sed (setup.sh uses: sed -i '' ...).
    printf '%s\n' '#!/bin/sh' 'if [ "$1" = "-i" ] && [ "$2" = "" ]; then shift 2; exec /bin/sed -i "$@"; fi' \
        'exec /bin/sed "$@"' > "$SB/bin/sed"
    printf '#!/bin/sh\n[ "$1" = -p ] && { echo /Library/Developer/CommandLineTools; exit 0; }\nexit 1\n' > "$SB/bin/xcode-select"
    # Homebrew as of 2026-10-15: python@3.9 is disabled.
    printf '%s\n' '#!/bin/sh' 'echo "brew $*" >> "$SB/state/brew_calls"' 'case "$*" in' \
        '  "install python@3.9") echo "Error: python@3.9 has been disabled because it is deprecated upstream! It was disabled on 2026-10-15." >&2; exit 1 ;;' \
        '  shellenv) echo "export HOMEBREW_FAKE=1" ;;' \
        '  --prefix) echo /nonexistent-brew ;;' \
        'esac' 'exit 0' > "$SB/bin/brew"
    printf '#!/bin/sh\necho "curl $*" >> "$SB/state/curl_calls"\nexit 22\n' > "$SB/bin/curl"
    chmod +x "$SB/bin/"*
}

# uv already installed: 'uv python find 3.9' answers with this machine's python3.9.
_fake_uv() {
    printf '%s\n' '#!/bin/sh' 'echo "uv $*" >> "$SB/state/uv_calls"' \
        "[ \"\$1 \$2\" = \"python find\" ] && echo '$PY39_REAL'" 'exit 0' > "$SB/bin/uv"
    chmod +x "$SB/bin/uv"
}

test_mac_setup_completes_without_brew_python39() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    make_fresh_installer
    _fake_mac_tools
    _fake_uv
    RACECAR_SKIP_SIM=1 run_setup '2\n3\n'           # 2) mac, 3) prereq
    assert_eq "$(rc)" 0 "(setup.sh exit code)"
    assert_contains "$SB/out" "checks passed"
    assert_not_contains "$SB/state/brew_calls" "install python@3.9"
    assert_contains "$SB/state/uv_calls" "python install 3.9"
    "$NEO/racecar-venv/bin/python3" -c 'import sys; assert sys.version_info[:2] == (3, 9)' || fail "racecar-venv is not Python 3.9"
    assert_file "$(venv_site)/racecar_student.pth"
    assert_contains "$HOME/.zprofile" 'shellenv'
    [ "$(grep -c shellenv "$HOME/.zprofile")" = 1 ] || fail "brew shellenv line duplicated"
}

test_mac_prefers_existing_python39() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    _fake_mac_tools
    _fake_uv
    . "$SCRIPTS_SRC/installer_common.sh"
    got=$(RACECAR_PYTHON39="$PY39_REAL" rc_provision_python39_mac 2>/dev/null)
    assert_eq "$got" "$PY39_REAL"
    assert_no_file "$SB/state/uv_calls"
}

test_mac_installs_uv_into_home_when_missing() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    _fake_mac_tools
    # The official uv installer (curl ... | sh) drops uv into $UV_INSTALL_DIR.
    _fake_uv
    mv "$SB/bin/uv" "$SB/uv-binary"
    printf '%s\n' 'mkdir -p "$UV_INSTALL_DIR"' "cp '$SB/uv-binary' \"\$UV_INSTALL_DIR/uv\"" > "$SB/uv-install.sh"
    printf '%s\n' '#!/bin/sh' 'echo "curl $*" >> "$SB/state/curl_calls"' \
        'case "$*" in *astral.sh/uv/install.sh*) cat "$SB/uv-install.sh"; exit 0 ;; esac' 'exit 22' > "$SB/bin/curl"
    chmod +x "$SB/bin/curl"
    . "$SCRIPTS_SRC/installer_common.sh"
    got=$(RACECAR_PYTHON_PROVIDER=uv rc_provision_python39_mac 2>"$SB/err")
    cat "$SB/err"
    assert_file "$HOME/.local/bin/uv"
    assert_eq "$got" "$PY39_REAL"
}

test_mac_refuses_python_pkg_with_wrong_signature() {
    _fake_mac_tools
    printf '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && echo pkg > "$2"; shift; done\nexit 0\n' > "$SB/bin/curl"
    printf '#!/bin/sh\necho "Status: signed by a developer certificate"\necho "   1. Developer ID Installer: Someone Else (XXXX)"\n' > "$SB/bin/pkgutil"
    chmod +x "$SB/bin/curl" "$SB/bin/pkgutil"
    . "$SCRIPTS_SRC/installer_common.sh"
    if RACECAR_PYTHON_PROVIDER=pkg rc_provision_python39_mac > "$SB/out" 2>&1; then fail "must refuse"; fi
    assert_contains "$SB/out" "not signed by the Python Software Foundation"
    assert_no_file "$SB/state/sudo_calls"
}
