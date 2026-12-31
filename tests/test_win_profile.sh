# shellcheck shell=bash
# RC27-58: the Windows user folder (%USERPROFILE%) of students with non-ASCII user names.
# cmd.exe prints %USERPROFILE% in the console code page (737 on Greek Windows, also with
# 'chcp 65001'), so wslpath gets a folder that does not exist; PowerShell can print UTF-8.
# Stubs: powershell.exe answers with UTF-8, cmd.exe with the code page 737 bytes of the same
# name, and wslpath maps C:\ to $SB/c.

GREEK=$(printf '\316\223\316\271\317\216\317\201\316\263\316\277\317\202')   # UTF-8
GREEK_CP737=$(printf '\202\240\351\250\232\246\252')                          # same name, CP737
BS=$(printf '\134')
WIN_USERS="C:${BS}Users${BS}"

# _fake_windows <profile name as PowerShell prints it|-> <as cmd.exe prints it>
# '-' = no powershell.exe on PATH.
_fake_windows() {
    if [ "$1" != - ]; then
        printf '%s%s\r\n' "$WIN_USERS" "$1" > "$SB/ps_answer"
        printf '%s\n' '#!/bin/sh' 'echo "powershell.exe $*" >> "$SB/state/powershell_calls"' \
            'cat "$SB/ps_answer"' > "$SB/bin/powershell.exe"
        chmod +x "$SB/bin/powershell.exe"
    fi
    printf '%s%s\r\n' "$WIN_USERS" "$2" > "$SB/cmd_answer"
    printf '%s\n' '#!/bin/sh' 'echo "cmd.exe $*" >> "$SB/state/cmd_calls"' \
        'cat "$SB/cmd_answer"' > "$SB/bin/cmd.exe"
    # wslpath -u C:\a\b -> $SB/c/a/b; wslpath -w $SB/c/a/b -> C:\a\b.
    cat > "$SB/bin/wslpath" <<'STUB'
#!/bin/sh
bs=$(printf '\134')
case "$1" in
    -u) case "$2" in [Cc]:"$bs"*) ;; *) exit 1 ;; esac
        printf '%s/c/%s\n' "$SB" "$(printf '%s' "$2" | cut -c4- | tr "$bs" /)" ;;
    -w) case "$2" in "$SB"/c/*) ;; *) exit 1 ;; esac
        printf 'C:%s%s\n' "$bs" "$(printf '%s' "${2#"$SB"/c/}" | tr / "$bs")" ;;
    *) exit 1 ;;
esac
STUB
    chmod +x "$SB/bin/cmd.exe" "$SB/bin/wslpath"
}

_wsl2_kernel() { fake_proc "Linux version 5.15.167.4-microsoft-standard-WSL2" "5.15.167.4-microsoft-standard-WSL2"; }

_profile() { . "$SCRIPTS_SRC/installer_common.sh"; rc_win_profile_wsl > "$SB/out" 2>&1; echo $? > "$SB/rc"; cat "$SB/out"; }

test_win_profile_greek_name_comes_from_powershell() {
    _fake_windows "$GREEK" "$GREEK_CP737"
    mkdir -p "$SB/c/Users/$GREEK"
    _profile
    assert_eq "$(rc)" 0
    assert_eq "$(cat "$SB/out")" "$SB/c/Users/$GREEK"
    assert_contains "$SB/state/powershell_calls" "UTF8"
    assert_no_file "$SB/state/cmd_calls"
}

test_win_profile_ascii_name_comes_from_powershell() {
    _fake_windows nina nina
    mkdir -p "$SB/c/Users/nina"
    _profile
    assert_eq "$(rc)" 0
    assert_eq "$(cat "$SB/out")" "$SB/c/Users/nina"
    assert_file "$SB/state/powershell_calls"
}

# Without PowerShell, cmd.exe is still used for ASCII names...
test_win_profile_ascii_name_from_cmd_without_powershell() {
    _fake_windows - nina
    mkdir -p "$SB/c/Users/nina"
    _profile
    assert_eq "$(rc)" 0
    assert_eq "$(cat "$SB/out")" "$SB/c/Users/nina"
    assert_contains "$SB/state/cmd_calls" "USERPROFILE"
}

# ...but its code page answer for a non-ASCII name is never turned into a path.
test_win_profile_non_ascii_cmd_answer_stops_with_override_hint() {
    _fake_windows - "$GREEK_CP737"
    mkdir -p "$SB/c/Users/$GREEK" "$SB/c/Users/$GREEK_CP737"
    _profile
    assert_eq "$(rc)" 1
    assert_contains "$SB/out" "RACECAR_WIN_PROFILE"
}

test_win_profile_missing_folder_stops_with_override_hint() {
    _fake_windows nina nina
    _profile
    assert_eq "$(rc)" 1
    grep -qF 'C:\Users\nina' "$SB/out" || fail "the Windows path is not named"
    assert_contains "$SB/out" "RACECAR_WIN_PROFILE"
}

test_win_profile_override_comes_first() {
    _fake_windows nina nina
    mkdir -p "$SB/c/Users/$GREEK"
    export RACECAR_WIN_PROFILE="$WIN_USERS$GREEK"
    _profile
    assert_eq "$(rc)" 0
    assert_eq "$(cat "$SB/out")" "$SB/c/Users/$GREEK"
    assert_no_file "$SB/state/powershell_calls"
    assert_no_file "$SB/state/cmd_calls"
}

# End to end: update.sh all --os windows puts the simulator in the Greek-named profile.
test_update_sim_windows_greek_profile() {
    make_install
    _wsl2_kernel
    _fake_windows "$GREEK" "$GREEK_CP737"
    mkdir -p "$SB/c/Users/$GREEK"
    run_update all --os windows --no-self-update
    assert_eq "$(rc)" 0 "(update.sh exit code)"
    assert_dir "$SB/c/Users/$GREEK/RacecarNeo-Simulator/RacecarSim_Windows_v2.9.5"
    [ "$(readlink "$NEO/RacecarNeo-Simulator")" = "$SB/c/Users/$GREEK/RacecarNeo-Simulator" ] \
        || fail "RacecarNeo-Simulator does not point at the profile folder"
}

test_setup_windows_greek_profile() {
    make_fresh_installer
    _wsl2_kernel
    fake_os_release ubuntu 22.04 jammy
    _fake_windows "$GREEK" "$GREEK_CP737"
    mkdir -p "$SB/c/Users/$GREEK"
    run_setup '1\n3\n'                               # 1) windows, 3) prereq
    assert_dir "$SB/c/Users/$GREEK/RacecarNeo-Simulator/RacecarSim_Windows_v2.9.5"
    grep -qF "$WIN_USERS$GREEK${BS}RacecarNeo-Simulator${BS}RacecarSim_Windows_v2.9.5${BS}RacecarSim.exe" "$SB/out" \
        || fail "setup does not name the Windows simulator folder"
}
