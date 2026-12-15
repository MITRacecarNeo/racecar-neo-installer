# shellcheck shell=bash
# RC27-70: racecar-venv's Python comes from uv on every platform (installed into the home folder):
# no sudo for Python, no deadsnakes PPA, no Homebrew. --python X.Y or RACECAR_PYTHON=X.Y picks it.
# The fake uv (helpers.sh) answers with this machine's pythonX.Y.

_venv_version() { "$NEO/racecar-venv/bin/python3" -c 'import sys; print("%d.%d" % sys.version_info[:2])'; }
_setup_log() { ls "$SDIR"/.logs/setup_*.log | tail -n1; }

test_linux_setup_gets_python_from_uv_without_sudo() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    run_setup '3\n3\n'                               # 3) linux, 3) prereq
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_no_file "$SB/state/sudo_calls"            # system packages present: no sudo at all
    assert_contains "$SB/state/uv_calls" "python install 3.10"
    assert_eq "$(_venv_version)" 3.10
    assert_not_contains "$(_setup_log)" "deadsnakes|add-apt-repository"
}

test_only_missing_system_packages_are_installed_with_apt() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    printf 'ffmpeg\nlibsm6\n' > "$SB/state/apt_missing"
    run_setup '3\n3\n'
    assert_contains "$SB/state/sudo_calls" "apt-get install -y -q ffmpeg libsm6$"
    assert_not_contains "$SB/state/sudo_calls" "python|deadsnakes|add-apt-repository"
}

test_python_flag_picks_the_version() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    run_setup '3\n3\n' --python 3.9
    assert_eq "$(_venv_version)" 3.9
    assert_contains "$SB/state/uv_calls" "python install 3.9"
    assert_contains "$SB/out" "\[PASS\].*Library wired into venv"
}

test_racecar_python_env_picks_the_version() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    RACECAR_PYTHON=3.9 run_setup '3\n3\n'
    assert_eq "$(_venv_version)" 3.9
}

test_malformed_python_version_stops_before_changing_anything() {
    make_fresh_installer
    run_setup '3\n3\n' --python banana
    assert_eq "$(rc)" 2 "(setup.sh exit code)"
    assert_contains "$SB/out" "not a Python version"
    assert_no_file "$NEO/RacecarNeo-Simulator"
    assert_no_file "$NEO/racecar-venv"
}

test_uv_is_installed_into_home_when_missing() {
    . "$SCRIPTS_SRC/installer_common.sh"
    # Astral's installer (curl ... | sh) drops uv into $UV_INSTALL_DIR.
    mv "$SB/bin/uv" "$SB/uv-binary"
    printf '%s\n' 'mkdir -p "$UV_INSTALL_DIR"' "cp '$SB/uv-binary' \"\$UV_INSTALL_DIR/uv\"" \
        'echo "UV_NO_MODIFY_PATH=$UV_NO_MODIFY_PATH" > "$SB/state/uv_installer_env"' > "$SB/uv-install.sh"
    printf '%s\n' '#!/bin/sh' 'echo "curl $*" >> "$SB/state/curl_calls"' \
        'case "$*" in *astral.sh/uv/[0-9]*/install.sh*) cat "$SB/uv-install.sh"; exit 0 ;; esac' 'exit 22' > "$SB/bin/curl"
    chmod +x "$SB/bin/curl"
    got=$(rc_ensure_uv 2>"$SB/err")
    cat "$SB/err"
    assert_eq "$got" "$HOME/.local/bin/uv"
    assert_contains "$SB/state/curl_calls" "astral.sh/uv/${RC_UV_VERSION}/install.sh"   # pinned version
    assert_contains "$SB/state/uv_installer_env" "UV_NO_MODIFY_PATH=1"                  # no rc-file edits
    # A second call finds it and downloads nothing.
    : > "$SB/state/curl_calls"
    got=$(rc_ensure_uv 2>/dev/null)
    assert_eq "$got" "$HOME/.local/bin/uv"
    [ ! -s "$SB/state/curl_calls" ] || fail "uv downloaded again"
}

test_racecar_python_bin_replaces_uv() {
    py310=$(command -v python3.10) || fail "needs python3.10 on the test machine"
    . "$SCRIPTS_SRC/installer_common.sh"
    got=$(RACECAR_PYTHON_BIN="$py310" rc_provision_python 3.10 2>/dev/null)
    assert_eq "$got" "$py310"
    assert_no_file "$SB/state/uv_calls"
    if RACECAR_PYTHON_BIN="$py310" rc_provision_python 3.9 >/dev/null 2>&1; then
        fail "a Python 3.10 must not be accepted as 3.9"
    fi
}
