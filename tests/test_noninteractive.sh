# shellcheck shell=bash
# RC27-71: setup.sh --yes [--os auto|windows|mac|linux] [--curriculum ...] [--python X.Y] runs
# with no prompts; --os auto detects the platform (WSL: windows); --system-deps installs only the
# Ubuntu packages (the root part of install.ps1).

_native_linux() { fake_proc "Linux version 6.8.0-49-generic" "6.8.0-49-generic"; }
_wsl2() { fake_proc "Linux version 5.15.167.4-microsoft-standard-WSL2" "5.15.167.4-microsoft-standard-WSL2"; }

test_yes_installs_with_no_menu_and_no_input() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _native_linux
    run_setup '' --yes --curriculum prereq            # nothing on stdin
    assert_eq "$(rc)" 0 "(setup.sh exit code)"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_not_contains "$SB/out" "1\) windows|#\?"   # no select menu was shown
    assert_contains "$SB/out" "Operating system: linux \(detected\)"
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.5"
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "fresh prereq template"
}

test_os_auto_picks_windows_in_wsl() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    _wsl2
    fake_windows_profile 'C:\Users\nina'               # wslpath cannot map it: stops before writing
    run_setup '' --yes --os auto --curriculum outreach
    assert_contains "$SB/out" "Operating system: windows \(detected\)"
    assert_contains "$SB/state/cmd_calls" "USERPROFILE"
    assert_no_file "$NEO/RacecarNeo-Simulator"
}

test_detect_platform_prefers_the_installed_simulator() {
    # installer_common.sh reads RACECAR_PROC_DIR when it is sourced.
    _wsl2; . "$SCRIPTS_SRC/installer_common.sh"
    assert_eq "$(rc_detect_platform "$SB/none")" windows
    _native_linux; . "$SCRIPTS_SRC/installer_common.sh"
    assert_eq "$(rc_detect_platform "$SB/none")" linux
    mkdir -p "$SB/neo/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.5"
    _wsl2; . "$SCRIPTS_SRC/installer_common.sh"
    assert_eq "$(rc_detect_platform "$SB/neo")" linux "(a WSL student who installed the Linux sim)"
    fake_macos 14.6.1
    assert_eq "$(rc_detect_platform "$SB/none")" mac
}

test_yes_without_curriculum_stops_and_lists_the_choices() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    run_setup '' --yes --os linux
    assert_eq "$(rc)" 2
    assert_contains "$SB/out" "--yes needs --curriculum"
    assert_contains "$SB/out" "prereq +- BWSI"
    assert_no_file "$NEO/RacecarNeo-Simulator"
    assert_no_file "$NEO/racecar-venv"
}

test_bad_os_or_curriculum_value_stops() {
    make_fresh_installer
    run_setup '' --yes --os windoze --curriculum prereq
    assert_eq "$(rc)" 2
    assert_contains "$SB/out" "--os must be auto, windows, mac or linux"
    run_setup '' --yes --os linux --curriculum advanced
    assert_eq "$(rc)" 2
    assert_contains "$SB/out" "--curriculum must be"
    assert_no_file "$NEO/RacecarNeo-Simulator"
}

test_curriculum_flag_skips_only_that_menu() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    run_setup '3\n' --curriculum outreach              # 3) linux from the menu
    assert_contains "$SB/out" "3\) linux"
    assert_not_contains "$SB/out" "3\) prereq"
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "fresh outreach template"
}

test_system_deps_installs_packages_only() {
    make_fresh_installer
    printf 'ffmpeg\n' > "$SB/state/apt_missing"
    run_setup '' --system-deps
    assert_eq "$(rc)" 1 "(the sudo stub fails)"
    assert_contains "$SB/state/sudo_calls" "apt-get install -y -q ffmpeg$"
    assert_no_file "$SDIR/.logs"                       # root must not create files the student owns
    assert_no_file "$NEO/RacecarNeo-Simulator"
    assert_no_file "$NEO/racecar-venv"
}
