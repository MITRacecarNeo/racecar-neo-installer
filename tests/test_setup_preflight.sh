# shellcheck shell=bash
# RC27-17: setup.sh must stop early, with alternatives, on systems the toolchain cannot support.

test_ubuntu_2004_stops_before_changing_anything() {
    make_fresh_installer
    fake_os_release ubuntu 20.04 focal
    hide_commands 'python3.9*'
    run_setup '3\n3\n'                           # 3) linux, 3) prereq
    [ "$(rc)" != 0 ] || fail "setup must stop on Ubuntu 20.04"
    assert_contains "$SB/out" "Ubuntu 20.04 is too old"
    assert_contains "$SB/out" "wsl --install -d Ubuntu-22.04"
    assert_no_file "$NEO/RacecarNeo-Simulator"   # a re-run would be blocked by this folder
    assert_no_file "$NEO/racecar-venv"
    assert_no_file "$SB/state/sudo_calls"
}

test_ubuntu_2204_and_2404_pass_check() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    run_setup '' --check
    assert_eq "$(rc)" 0
    assert_contains "$SB/out" "\[OK\] Fake ubuntu 22.04"
    fake_os_release ubuntu 24.04 noble
    run_setup '' --check
    assert_eq "$(rc)" 0
    assert_no_file "$NEO/RacecarNeo-Simulator"
}

test_ubuntu_derivative_on_focal_stops() {
    make_fresh_installer
    fake_os_release linuxmint 20.3 focal ubuntu
    hide_commands 'python3.9*'
    run_setup '' --check
    [ "$(rc)" != 0 ] || fail "Mint 20 (focal) must stop"
    assert_contains "$SB/out" "based on Ubuntu focal"
}

test_macos_11_stops_with_alternatives() {
    make_fresh_installer
    fake_macos 11.7.10
    run_setup '2\n3\n'                           # 2) mac, 3) prereq
    [ "$(rc)" != 0 ] || fail "setup must stop on macOS 11"
    assert_contains "$SB/out" "macOS 11.7.10 is too old"
    assert_contains "$SB/out" "macOS 12"
    assert_no_file "$NEO/RacecarNeo-Simulator"
}

test_macos_14_passes_check() {
    make_fresh_installer
    fake_macos 14.6.1
    run_setup '' --check
    assert_eq "$(rc)" 0
    assert_contains "$SB/out" "\[OK\] macOS 14.6.1"
}

test_wsl1_is_explained_with_conversion_command() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    fake_proc "Linux version 4.4.0-19041-Microsoft (Microsoft@Microsoft.com)" "4.4.0-19041-Microsoft"
    WSL_DISTRO_NAME=Ubuntu-22.04 run_setup '' --check
    assert_eq "$(rc)" 0 "(WSL1 is a warning, not a stop)"
    assert_contains "$SB/out" "WSL 1"
    assert_contains "$SB/out" "wsl --set-version Ubuntu-22.04 2"
}

test_wsl2_is_recognised() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    fake_proc "Linux version 5.15.167.4-microsoft-standard-WSL2" "5.15.167.4-microsoft-standard-WSL2"
    run_setup '' --check
    assert_eq "$(rc)" 0
    assert_contains "$SB/out" "WSL 2"
    assert_not_contains "$SB/out" "set-version"
}

test_low_disk_space_stops() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    fake_free_mb 800
    run_setup '3\n3\n'
    [ "$(rc)" != 0 ] || fail "setup must stop with 800 MB free"
    assert_contains "$SB/out" "Not enough free disk space"
    assert_no_file "$NEO/RacecarNeo-Simulator"
}

test_ignore_preflight_turns_stop_into_warning() {
    make_fresh_installer
    fake_os_release ubuntu 20.04 focal
    hide_commands 'python3.9*'
    RACECAR_IGNORE_PREFLIGHT=1 run_setup '' --check
    assert_eq "$(rc)" 0
    assert_contains "$SB/out" "continuing anyway"
}
