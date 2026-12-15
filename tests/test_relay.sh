# shellcheck shell=bash
# RC27-NEW: the WSL relay's Windows half and Windows paths in installer messages.

# PowerShell started through WSL interop hangs running a script from \wsl.localhost\..., which
# is where relay_win.ps1 lives for every student who installed in the WSL home (verified on
# Windows 10 / WSL 2). The Windows half must not be
# started with -File <installer path>.
test_relay_starts_windows_half_without_a_script_file() {
    stub_powershell
    ( cd / && timeout 20 python3 "$SCRIPTS_SRC/sim_relay/relay_wsl.py" --check ) >"$SB/out" 2>&1
    assert_file "$SB/state/powershell_args"
    assert_not_contains "$SB/state/powershell_args" "^-File$"
    assert_contains "$SB/state/powershell_args" "^-EncodedCommand$"
    encoded=$(grep -A1 '^-EncodedCommand$' "$SB/state/powershell_args" | tail -n1)
    printf '%s' "$encoded" | base64 -d | iconv -f UTF-16LE -t UTF-8 > "$SB/decoded.ps1"
    cmp -s "$SB/decoded.ps1" "$SCRIPTS_SRC/sim_relay/relay_win.ps1" || fail "encoded command is not relay_win.ps1"
}

test_relay_check_reports_a_failing_windows_half() {
    printf '#!/bin/sh\necho "boom: cannot compile" >&2\nexit 7\n' > "$SB/bin/powershell.exe"
    chmod +x "$SB/bin/powershell.exe"
    ( cd / && timeout 20 python3 "$SCRIPTS_SRC/sim_relay/relay_wsl.py" --check ) >"$SB/out" 2>&1
    echo $? > "$SB/rc"
    assert_eq "$(rc)" 7
    assert_contains "$SB/out" "boom: cannot compile"
}

# echo -e turned "C:\Users\nina\racecar" into "C:\Users" + newline + "ina" + CR + "acecar".
test_update_error_keeps_windows_path_backslashes() {
    make_install
    fake_windows_profile 'C:\Users\nina\racecar'
    run_update_input '3\n1\n' --no-self-update      # 3) sim, 1) windows
    grep -qF 'C:\Users\nina\racecar' "$SB/out" || fail "Windows path mangled in the error message"
}

test_setup_error_keeps_windows_path_backslashes() {
    make_fresh_installer
    fake_windows_profile 'C:\Users\nina\racecar'
    run_setup '1\n3\n'                               # 1) windows, 3) prereq
    grep -qF 'C:\Users\nina\racecar' "$SB/out" || fail "Windows path mangled in the error message"
    assert_no_file "$NEO/RacecarNeo-Simulator"
}

# A relay that is slow to start must not be dropped silently: the warning says why
# (seen once on a loaded machine: the old 10 s wait expired with an empty reason).
test_relay_start_timeout_says_why() {
    mkdir -p "$SB/rt/scripts/sim_relay"
    printf 'import time\ntime.sleep(30)\n' > "$SB/rt/scripts/sim_relay/relay_wsl.py"
    : > "$SB/rt/scripts/sim_relay/relay_win.ps1"
    printf '#!/bin/sh\necho "$2"\n' > "$SB/bin/wslpath"; chmod +x "$SB/bin/wslpath"
    out=$(RACECAR_ABSOLUTE_PATH="$SB/rt" RACECAR_RELAY_START_SECONDS=1 \
          bash -c '. "$1/racecar_tool.sh"; _racecar_relay_start; echo "rc=$?"' _ "$SCRIPTS_SRC" 2>&1)
    printf '%s\n' "$out" > "$SB/out"
    assert_contains "$SB/out" "did not report ready within 1 s"
    assert_contains "$SB/out" "^rc=1$"
}

test_relay_start_default_wait_is_30_seconds() {
    grep -q 'RACECAR_RELAY_START_SECONDS:-30' "$SCRIPTS_SRC/racecar_tool.sh" || fail "default relay wait is not 30 s"
}
