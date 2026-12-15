# shellcheck shell=bash
# RC27-01: WSL 2 is required; WSL 1 is detected, explained, and gets the documented fallback.
# Kernel strings: WSL 1 "4.4.0-19041-Microsoft", WSL 2 "5.15.167.4-microsoft-standard-WSL2",
# early WSL 2 "4.19.128-microsoft-standard".

_wsl1() { fake_proc "Linux version 4.4.0-19041-Microsoft (Microsoft@Microsoft.com)" "4.4.0-19041-Microsoft"; }
_wsl2() { fake_proc "Linux version 5.15.167.4-microsoft-standard-WSL2" "5.15.167.4-microsoft-standard-WSL2"; }

# Quiet stand-ins for the Windows/network tools diagnose.py calls.
_diag_stubs() {
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/powershell.exe"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/ping"
    printf '#!/bin/sh\necho "${WSLINFO_MODE:-nat}"\n' > "$SB/bin/wslinfo"
    chmod +x "$SB/bin/powershell.exe" "$SB/bin/ping" "$SB/bin/wslinfo"
}

_diagnose() {
    # RACECAR_SIM_IP=127.0.0.1: diagnose.py's UDP probe stays on this machine's loopback and never
    # reaches a RacecarSim on the Windows host (the gateway in WSL2 NAT).
    ( cd / && RACECAR_SIM_IP=127.0.0.1 timeout 60 python3 "$SCRIPTS_SRC/diagnose.py" ) >"$SB/out" 2>&1
    cat "$SB/out"
}

test_diagnose_detects_wsl1_and_prints_conversion_command() {
    _wsl1; _diag_stubs
    WSL_DISTRO_NAME=Ubuntu-22.04 _diagnose
    assert_contains "$SB/out" "WSL 1"
    assert_contains "$SB/out" "wsl --set-version Ubuntu-22.04 2"
    assert_contains "$SB/out" "RACECAR_SIM_IP"
}

test_diagnose_states_wsl2_is_required() {
    _wsl2; _diag_stubs
    _diagnose
    assert_contains "$SB/out" "WSL 2 \(required"
}

test_wsl1_fallback_writes_display_only_when_an_x_server_answers() {
    . "$SCRIPTS_SRC/installer_common.sh"
    printf 'RACECAR_IP=127.0.0.1\n' > "$SB/cfg"
    rc_write_wsl1_fallback "$SB/cfg" > "$SB/out" 2>&1
    assert_contains "$SB/cfg" "^export RACECAR_SIM_IP=127.0.0.1"
    assert_not_contains "$SB/cfg" "DISPLAY"
    assert_contains "$SB/out" "XLaunch"
    # A fake X server on display 42 (TCP 6042).
    python3 -c 'import socket,time; s=socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind(("127.0.0.1",6042)); s.listen(5); time.sleep(15)' &
    xpid=$!
    sleep 1
    rc_write_wsl1_fallback "$SB/cfg" > "$SB/out" 2>&1
    kill "$xpid" 2>/dev/null
    assert_contains "$SB/cfg" "^export DISPLAY=localhost:42.0"
    [ "$(grep -c RACECAR_SIM_IP "$SB/cfg")" = 1 ] || fail "fallback lines duplicated"
    got=$(bash -c '. "$1"; printf "%s|%s" "$RACECAR_SIM_IP" "$DISPLAY"' _ "$SB/cfg")
    assert_eq "$got" "127.0.0.1|localhost:42.0"
}

test_update_scripts_on_wsl1_keeps_display_and_adds_sim_ip() {
    make_install legacy
    printf 'export DISPLAY=localhost:42.0\n' >> "$SDIR/.config"     # Oct 2025 Windows .config
    _wsl1
    run_update scripts
    assert_contains "$SDIR/.config" "^export DISPLAY=localhost:42.0"
    assert_contains "$SDIR/.config" "^export RACECAR_SIM_IP=127.0.0.1"
    assert_contains "$SB/out" "wsl --set-version"
}

test_update_scripts_on_wsl2_drops_old_xlaunch_display() {
    make_install legacy
    printf 'export DISPLAY=localhost:42.0\n' >> "$SDIR/.config"     # breaks WSLg on WSL 2
    _wsl2
    run_update scripts
    assert_not_contains "$SDIR/.config" "DISPLAY"
    assert_not_contains "$SDIR/.config" "RACECAR_SIM_IP"
}

_relay_wanted() {
    ( export RACECAR_CONFIG_LOADED=TRUE; . "$SCRIPTS_SRC/racecar_tool.sh"; _racecar_relay_wanted )
}

test_relay_used_on_wsl2_nat_including_early_wsl2_kernels() {
    _diag_stubs
    _wsl2
    _relay_wanted || fail "relay must be used on WSL2 NAT"
    fake_proc "Linux version 4.19.128-microsoft-standard" "4.19.128-microsoft-standard"
    _relay_wanted || fail "relay must be used on an early WSL2 kernel (4.19 microsoft-standard)"
}

test_relay_not_used_on_wsl1() {
    _diag_stubs
    _wsl1
    if _relay_wanted; then fail "relay must not be used on WSL1"; fi
}
