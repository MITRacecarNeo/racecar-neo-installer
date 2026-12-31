# shellcheck shell=bash
# RC27-102: where apt cannot install python3.9 from the deadsnakes PPA (Ubuntu 26.04 on amd64: apt
# reads the PPA's amd64v3 index, which has no python3.9), setup.sh installs Python 3.9 with uv, as
# on macOS, or stops before downloading anything when uv cannot be used either. Ubuntu 22.04 and
# 24.04 keep the deadsnakes PPA, with the same apt commands as before.
# Fake apt: fake_apt (helpers.sh). Fake uv: 'uv python find 3.9' answers with this machine's
# python3.9, which is hidden from PATH beforehand (as in test_mac.sh).

PY39_REAL=$(command -v python3.9 2>/dev/null || true)

_fake_uv() {
    printf '%s\n' '#!/bin/sh' 'echo "uv $*" >> "$SB/state/uv_calls"' \
        "[ \"\$1 \$2\" = \"python find\" ] && echo '$PY39_REAL'" 'exit 0' > "$SB/bin/uv"
    chmod +x "$SB/bin/uv"
}

# sudo records the command and succeeds (helpers' sudo fails), so every post-setup check can pass.
_sudo_ok() {
    printf '%s\n' '#!/bin/sh' 'echo "sudo $*" >> "$SB/state/sudo_calls"' 'exit 0' > "$SB/bin/sudo"
    chmod +x "$SB/bin/sudo"
}

_venv_is_python39_with_library() {
    "$NEO/racecar-venv/bin/python3" -c 'import sys; assert sys.version_info[:2] == (3, 9), sys.version' \
        || fail "racecar-venv is not Python 3.9"
    (cd / && "$NEO/racecar-venv/bin/python3" -c 'import racecar_core, racecar_utils') \
        || fail "the library is not importable from racecar-venv"
}

test_ubuntu_2604_check_says_python39_comes_from_uv() {
    make_fresh_installer
    fake_os_release ubuntu 26.04 resolute
    fake_apt none none ok                        # the PPA is read; no python3.9 for this system
    _fake_uv
    hide_commands 'python3.9*'
    run_setup '' --check
    assert_eq "$(rc)" 0
    assert_contains "$SB/out" "\[OK\] Fake ubuntu 26.04"
    assert_contains "$SB/out" "install Python 3.9 with uv"
    assert_no_file "$SB/state/sudo_calls"
}

test_ubuntu_2604_setup_installs_python39_with_uv_without_the_ppa() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    make_fresh_installer
    fake_os_release ubuntu 26.04 resolute
    fake_apt none none ok
    _fake_uv
    _sudo_ok
    hide_commands 'python3.9*'
    run_setup '3\n3\n'                           # 3) linux, 3) prereq
    assert_eq "$(rc)" 0 "(setup.sh exit code)"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_not_contains "$SB/state/sudo_calls" "deadsnakes|python3\.9"
    assert_contains "$SB/state/sudo_calls" "apt install -y ffmpeg libsm6 libxext6 curl"
    assert_contains "$SB/state/uv_calls" "python install 3.9"
    _venv_is_python39_with_library
}

test_ubuntu_2604_stops_before_cloning_when_uv_cannot_be_downloaded() {
    make_fresh_installer
    fake_os_release ubuntu 26.04 resolute
    fake_apt none none ok
    hide_commands 'python3.9*'                   # no python3.9 and no uv
    printf '#!/bin/sh\necho "curl $*" >> "$SB/state/curl_calls"\nexit 7\n' > "$SB/bin/curl"
    chmod +x "$SB/bin/curl"                      # astral.sh cannot be reached
    run_setup '3\n3\n'
    [ "$(rc)" != 0 ] || fail "setup must stop when neither the PPA nor uv can provide Python 3.9"
    assert_contains "$SB/out" "\[STOP\] Python 3.9 cannot be installed"
    assert_contains "$SB/out" "wsl --install -d Ubuntu-22.04"
    assert_contains "$SB/out" "modern-python"
    assert_contains "$SB/out" "Setup stopped before changing anything"
    assert_no_file "$NEO/RacecarNeo-Simulator"   # a re-run would be blocked by this folder
    assert_no_file "$RDIR/labs"
    assert_no_file "$NEO/racecar-venv"
    assert_no_file "$SB/state/sudo_calls"
}

test_ubuntu_setup_falls_back_to_uv_when_apt_cannot_install_python39() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    make_fresh_installer
    fake_os_release ubuntu 26.04 resolute
    fake_apt none none offline                   # preflight cannot tell: setup tries the PPA first
    _fake_uv
    _sudo_ok
    hide_commands 'python3.9*'                   # ... and apt installs no python3.9
    run_setup '3\n3\n'
    assert_eq "$(rc)" 0 "(setup.sh exit code)"
    assert_contains "$SB/state/sudo_calls" "add-apt-repository ppa:deadsnakes/ppa"
    assert_contains "$SB/state/sudo_calls" "apt install -y ffmpeg libsm6 libxext6 curl"
    assert_contains "$SB/out" "trying uv instead"
    assert_contains "$SB/state/uv_calls" "python install 3.9"
    _venv_is_python39_with_library
}

test_python39_source_reads_the_ppa_without_changing_anything() {
    fake_os_release ubuntu 26.04 resolute
    export TMPDIR="$SB/tmp"; mkdir -p "$TMPDIR"
    . "$SCRIPTS_SRC/installer_common.sh"
    fake_apt none 3.9.25-1+fake1 ok;    assert_eq "$(rc_python39_source)" apt "(PPA has python3.9)"
    fake_apt none none ok;              assert_eq "$(rc_python39_source)" uv "(PPA read, no python3.9)"
    fake_apt none none noindex;         assert_eq "$(rc_python39_source)" uv "(no index for this release)"
    fake_apt none none offline;         assert_eq "$(rc_python39_source)" unknown "(PPA unreachable)"
    assert_contains "$SB/state/apt_calls" "^apt-get -c .* update$"     # a temporary apt state
    rm -f "$SB/state/apt_calls"
    fake_apt 3.9.25-1+fake1 none offline
    assert_eq "$(rc_python39_source)" apt "(already installable: the PPA was added before)"
    assert_no_file "$SB/state/apt_calls"         # ... so nothing is downloaded
    fake_apt none none ok
    assert_eq "$(RACECAR_PYTHON_PROVIDER=apt rc_python39_source)" apt "(override)"
    assert_no_file "$SB/state/sudo_calls"
    [ -z "$(ls -A "$TMPDIR")" ] || fail "temporary apt state left behind: $(ls -A "$TMPDIR")"
}

# Ubuntu 22.04 and 24.04: the apt commands setup.sh ran before RC27-102 (plus python3.9-tk, RC27-104),
# and no uv.
_keeps_the_deadsnakes_ppa() { # VERSION_ID UBUNTU_CODENAME
    make_fresh_installer
    fake_os_release ubuntu "$1" "$2"             # default fake_apt: the PPA has python3.9
    _fake_uv
    _sudo_ok
    run_setup '3\n3\n'
    assert_eq "$(rc)" 0 "(setup.sh exit code)"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_eq "$(cat "$SB/state/sudo_calls")" "$(printf '%s\n' 'sudo apt update' \
        'sudo apt install -y python-is-python3 python3-pip' 'sudo add-apt-repository ppa:deadsnakes/ppa' \
        'sudo apt update' 'sudo apt install -y python3.9 python3.9-venv python3.9-tk ffmpeg libsm6 libxext6')"
    assert_no_file "$SB/state/uv_calls"
    assert_not_contains "$SB/out" "with uv"
    _venv_is_python39_with_library
}

test_ubuntu_2204_keeps_the_deadsnakes_ppa() { _keeps_the_deadsnakes_ppa 22.04 jammy; }
test_ubuntu_2404_keeps_the_deadsnakes_ppa() { _keeps_the_deadsnakes_ppa 24.04 noble; }
