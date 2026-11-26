# shellcheck shell=bash
# RC27-03: the curriculum menu explains every option in one line (numbers unchanged).

test_setup_curriculum_menu_explains_each_option() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy
    run_setup '3\n'                     # 3) linux, then end of input at the curriculum menu
    assert_contains "$SB/out" "prereq +- BWSI Autonomous RACECAR prerequisite course"
    assert_contains "$SB/out" "outreach +- introductory course labs"
    assert_contains "$SB/out" "oneshot +- demo and utility scripts"
    assert_contains "$SB/out" "mites +- labs for the MITES Saturday Outreach courses"
    assert_contains "$SB/out" "3\) prereq"           # numbering unchanged (course text says 3: prereq / 2: outreach)
    assert_contains "$SB/out" "2\) outreach"
    [ "$(rc)" != 0 ] || fail "no curriculum chosen: setup must stop"
    assert_no_file "$NEO/RacecarNeo-Simulator"       # and must not have started cloning
}

test_update_labs_menu_explains_each_option() {
    make_install
    run_update_input '1\n' --no-self-update          # 1) labs, then end of input
    assert_contains "$SB/out" "prereq +- BWSI Autonomous RACECAR prerequisite course"
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "my lab work"
}
