# shellcheck shell=bash
# RC27-76: install.ps1 runs setup.sh inside WSL with the Windows profile in RACECAR_WIN_PROFILE
# (through WSLENV), so the simulator goes to <profile>\RacecarNeo-Simulator without asking
# cmd.exe. The "Windows drive" is a sandbox folder here (wslpath stub); nothing reaches Windows.

_fake_windows() {
    fake_proc "Linux version 5.15.167.4-microsoft-standard-WSL2" "5.15.167.4-microsoft-standard-WSL2"
    mkdir -p "$SB/winprofile"
    printf '#!/bin/sh\n[ "$1" = -u ] && { echo "%s"; exit 0; }\nexit 1\n' "$SB/winprofile" > "$SB/bin/wslpath"
    printf '#!/bin/sh\necho nat\n' > "$SB/bin/wslinfo"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/powershell.exe"
    chmod +x "$SB/bin/wslpath" "$SB/bin/wslinfo" "$SB/bin/powershell.exe"
}

test_win_profile_variable_places_the_simulator_without_cmd_exe() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _fake_windows
    RACECAR_WIN_PROFILE='D:\Lab PCs\student' run_setup '' --yes --curriculum prereq
    assert_contains "$SB/out" "Operating system: windows \(detected\)"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_no_file "$SB/state/cmd_calls"
    assert_dir "$SB/winprofile/RacecarNeo-Simulator/RacecarSim_Windows_v2.9.5"
    assert_eq "$(readlink "$NEO/RacecarNeo-Simulator")" "$SB/winprofile/RacecarNeo-Simulator"
    grep -qF 'D:\Lab PCs\student\RacecarNeo-Simulator\RacecarSim_Windows_v2.9.5\RacecarSim.exe' "$SB/out" \
        || fail "the simulator's Windows path is not printed"
    # A second run changes nothing, the symlink included.
    touch "$SB/marker"; sleep 1.1
    RACECAR_WIN_PROFILE='D:\Lab PCs\student' run_setup '' --yes --curriculum prereq
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    changed=$(find "$HOME" "$SB/winprofile" -path "$SDIR/.logs" -prune -o ! -type d -newer "$SB/marker" -print)
    [ -z "$changed" ] || fail "the second run rewrote: $changed"
    [ -z "$(find "$NEO/RacecarNeo-Simulator" -maxdepth 0 -newer "$SB/marker")" ] || fail "symlink re-created"
}
