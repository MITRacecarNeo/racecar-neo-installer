# shellcheck shell=bash
# RC27-15: setup.sh ends by saying how to start the simulator (racecar open_sim; on Windows
# the real %USERPROFILE%\RacecarNeo-Simulator folder, not the \\wsl.localhost symlink).

test_windows_sim_start_names_the_profile_folder() {
    . "$SCRIPTS_SRC/installer_common.sh" || fail "installer_common.sh missing"
    mkdir -p "$SB/win/RacecarNeo-Simulator/RacecarSim_Windows_v2.9.5" "$SB/neo"
    ln -s "$SB/win/RacecarNeo-Simulator" "$SB/neo/RacecarNeo-Simulator"
    rc_print_sim_start windows "$SB/neo" 'C:\Users\nina' > "$SB/out"
    cat "$SB/out"
    assert_contains "$SB/out" "racecar open_sim"
    grep -qF 'C:\Users\nina\RacecarNeo-Simulator\RacecarSim_Windows_v2.9.5\RacecarSim.exe' "$SB/out" \
        || fail "Windows simulator path missing"
}

test_linux_setup_ends_with_how_to_start_the_sim() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    run_setup '3\n3\n'                               # 3) linux, 3) prereq
    assert_contains "$SB/out" "racecar open_sim"
    assert_contains "$SB/out" "RacecarNeo-Simulator/RacecarSim_Linux_v2.9.5"
    assert_contains "$SB/out" "racecar sim demo.py"
}
