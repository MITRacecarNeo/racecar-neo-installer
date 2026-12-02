# shellcheck shell=bash
# RC27-14: WSL2 mirrored networking. Default unchanged (no relay); RACECAR_SIM_RELAY=1 opts in,
# RACECAR_SIM_RELAY=0 opts out; diagnose.py reports mirrored mode with advice.

_mirrored_env() {
    fake_proc "Linux version 5.15.167.4-microsoft-standard-WSL2" "5.15.167.4-microsoft-standard-WSL2"
    printf '#!/bin/sh\necho "${WSLINFO_MODE:-mirrored}"\n' > "$SB/bin/wslinfo"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/powershell.exe"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/ping"
    chmod +x "$SB/bin/wslinfo" "$SB/bin/powershell.exe" "$SB/bin/ping"
}
_wanted() { ( export RACECAR_CONFIG_LOADED=TRUE; . "$SCRIPTS_SRC/racecar_tool.sh"; _racecar_relay_wanted ); }

test_mirrored_default_keeps_direct_path() {
    _mirrored_env
    if _wanted; then fail "default behaviour in mirrored mode must stay: no relay"; fi
}

test_mirrored_relay_opt_in_and_opt_out() {
    _mirrored_env
    RACECAR_SIM_RELAY=1 _wanted || fail "RACECAR_SIM_RELAY=1 must force the relay in mirrored mode"
    if RACECAR_SIM_RELAY=0 _wanted; then fail "RACECAR_SIM_RELAY=0 must disable the relay"; fi
    if WSLINFO_MODE=nat RACECAR_SIM_RELAY=0 _wanted; then fail "RACECAR_SIM_RELAY=0 must disable the relay in NAT too"; fi
    WSLINFO_MODE=nat _wanted || fail "NAT default must use the relay"
    if RACECAR_SIM_RELAY=1 RACECAR_SIM_IP=10.0.0.5 _wanted; then fail "explicit RACECAR_SIM_IP must win"; fi
}

test_diagnose_reports_mirrored_mode_with_advice() {
    _mirrored_env
    # RACECAR_SIM_IP=127.0.0.1: diagnose.py's UDP probe stays on this machine's loopback and never
    # reaches a RacecarSim on the Windows host (the gateway in WSL2 NAT).
    ( cd / && RACECAR_SIM_IP=127.0.0.1 timeout 60 python3 "$SCRIPTS_SRC/diagnose.py" ) >"$SB/out" 2>&1
    assert_contains "$SB/out" "mirrored"
    assert_contains "$SB/out" "RACECAR_SIM_RELAY=1 racecar sim"
    assert_contains "$SB/out" "networkingMode=mirrored"
}
