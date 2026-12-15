# shellcheck shell=bash
# RC27-13 / RC27-12: update.sh must be safe for any installer age.
# Every test starts from make_install: sim v2.9.0, library protocol 1, labs with student work.

# --- (1) 'all', self-update, re-exec --------------------------------------------------------

test_all_updates_scripts_sim_library_and_never_labs() {
    make_install
    rm -rf "$SDIR/sim_relay"            # scripts from before 7 Nov 2026 have no relay
    run_update all --os linux
    assert_eq "$(rc)" 0 "(exit code of update.sh all)"
    assert_file "$SDIR/sim_relay/relay_wsl.py"
    assert_file "$SDIR/sim_relay/relay_win.ps1"
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.5"
    assert_no_file "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.0"
    assert_eq "$(lib_protocol)" 2
    assert_file "$RDIR/labs/lab_a/lab_a.py"
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "my lab work"
    assert_file "$RDIR/labs/my_notes.txt"
    [ -z "$(ls -d "$RDIR"/labs_backup_* 2>/dev/null)" ] || fail "'all' must not touch labs"
}

test_self_update_reexecs_new_update_sh_exactly_once() {
    make_install
    run_update library
    [ "$(grep -c 'Re-running the updated update.sh' "$SB/out")" = 1 ] || fail "expected exactly one re-exec"
    assert_eq "$(rc)" 1 "(library-only update leaves a v2.9.0 sim: mismatch must fail)"
    assert_eq "$(lib_protocol)" 2
}

test_no_self_update_flag_skips_download_of_scripts() {
    make_install
    rm -rf "$SDIR/sim_relay"
    run_update library --no-self-update
    assert_not_contains "$SB/out" "Re-running the updated update.sh"
    assert_no_file "$SDIR/sim_relay/relay_wsl.py"
}

test_interactive_menu_still_works_and_all_is_option_5() {
    make_install
    run_update_input '5\n3\n'
    assert_eq "$(rc)" 0
    assert_contains "$SB/out" "5\) all"
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.5"
    assert_eq "$(lib_protocol)" 2
}

test_interactive_menu_keeps_old_numbers_2_is_library() {
    make_install
    run_update_input '2\n'
    assert_contains "$SB/out" "2\) library"
    assert_eq "$(lib_protocol)" 2
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.0"
}

# --- (2) refuse to update the sim while RacecarSim runs --------------------------------------

test_sim_update_refused_while_sim_running_linux() {
    make_install
    touch "$SB/state/sim_running"
    run_update sim --os linux
    [ "$(rc)" != 0 ] || fail "update.sh must fail while RacecarSim runs"
    assert_contains "$SB/out" "RacecarSim is still running"
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.0"
}

test_sim_update_refused_while_sim_running_windows() {
    make_install
    touch "$SB/state/sim_running"
    run_update sim --os windows
    [ "$(rc)" != 0 ] || fail "update.sh must fail while RacecarSim.exe runs"
    assert_contains "$SB/out" "RacecarSim is still running"
    assert_no_file "$SB/state/cmd_calls"     # stopped before touching the Windows drive
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.0"
}

test_all_refused_while_sim_running_changes_nothing() {
    make_install
    touch "$SB/state/sim_running"
    run_update all --os linux
    [ "$(rc)" != 0 ] || fail "update.sh all must fail while RacecarSim runs"
    assert_contains "$SB/out" "RacecarSim is still running"
    assert_eq "$(lib_protocol)" 1
}

# --- (3) library update writes the .pth and reinstalls requirements ---------------------------

test_library_update_writes_pth_and_reinstalls_requirements() {
    make_install legacy                 # Oct 2025 install: no .pth
    run_update library --no-self-update
    assert_file "$(venv_site)/racecar_student.pth"
    assert_eq "$(cat "$(venv_site)/racecar_student.pth")" "$RDIR/library"
    assert_contains "$SB/state/uv_calls" "pip install --python $NEO/racecar-venv/bin/python3 -r .*requirements.txt"
    ( cd / && "$NEO/racecar-venv/bin/python3" -c "import racecar_core; assert racecar_core.PROTOCOL == 2" ) \
        || fail "racecar_core not importable from racecar-venv"
}

test_library_download_failure_keeps_old_library() {
    make_install
    mv "$SB/remotes/racecar-neo-library.git" "$SB/remotes/broken.git"
    run_update library --no-self-update
    [ "$(rc)" != 0 ] || fail "must fail when the library cannot be downloaded"
    assert_eq "$(lib_protocol)" 1
}

# --- (4) labs only when chosen, always backed up ----------------------------------------------

test_labs_update_backs_up_labs_first() {
    make_install
    run_update labs --curriculum prereq --no-self-update
    assert_eq "$(rc)" 0
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "fresh prereq template"
    backup=$(ls -d "$RDIR"/labs_backup_* 2>/dev/null | head -n1)
    [ -n "$backup" ] || fail "no labs_backup_<date> folder"
    assert_contains "$backup/lab_a/lab_a.py" "my lab work"
    assert_file "$backup/my_notes.txt"
}

test_labs_download_failure_keeps_labs() {
    make_install
    run_update labs --curriculum mites --no-self-update     # no such remote
    [ "$(rc)" != 0 ] || fail "must fail when the labs cannot be downloaded"
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "my lab work"
    assert_file "$RDIR/labs/my_notes.txt"
}

# --- (5) version check ------------------------------------------------------------------------

test_sim_only_update_warns_loudly_about_mismatch() {
    make_install
    run_update sim --os linux --no-self-update
    assert_contains "$SB/out" "Simulator: +RacecarSim v2.9.5"
    assert_contains "$SB/out" "Library protocol: 1"
    assert_contains "$SB/out" "DO NOT MATCH"
    [ "$(rc)" != 0 ] || fail "a mismatched pair must fail the checks"
}

test_matched_pair_reports_ok() {
    make_install
    run_update all --os linux
    assert_contains "$SB/out" "Simulator and library match"
    assert_not_contains "$SB/out" "DO NOT MATCH"
}

# --- old installer layouts ------------------------------------------------------------------

test_all_on_oct_2025_layout_rewires_shell_without_sudo() {
    make_install legacy
    run_update all --os linux
    assert_eq "$(rc)" 0
    assert_file "$SDIR/.local_bashrc.sh"
    assert_not_contains "$SDIR/.config" "sudo sysctl"
    assert_contains "$SDIR/.config" "^RACECAR_ABSOLUTE_PATH="
    ls "$SDIR"/.config.backup_* >/dev/null 2>&1 || fail "old .config not backed up"
    assert_not_contains "$HOME/.bashrc" "racecar-venv/bin/activate"
    [ "$(grep -c 'RACECAR_ALIASES' "$HOME/.bashrc")" = 1 ] || fail "expected one RACECAR_ALIASES line in ~/.bashrc"
    assert_no_file "$SB/state/sudo_calls"
    assert_file "$(venv_site)/racecar_student.pth"
}

test_unknown_argument_is_rejected() {
    make_install
    run_update simulator
    assert_eq "$(rc)" 2
    assert_contains "$SB/out" "unknown argument"
}

# --- the same defects through the interactive menu (what students run today) ---------------

test_menu_labs_backs_up_labs_first() {
    make_install
    run_update_input '1\n3\n'                    # 1) labs, 3) prereq
    assert_contains "$RDIR/labs/lab_a/lab_a.py" "fresh prereq template"
    backup=$(ls -d "$RDIR"/labs_backup_* 2>/dev/null | head -n1)
    [ -n "$backup" ] || fail "labs replaced without a labs_backup_<date> folder: student work lost"
    assert_contains "$backup/lab_a/lab_a.py" "my lab work"
}

test_menu_library_download_failure_keeps_old_library() {
    make_install
    mv "$SB/remotes/racecar-neo-library.git" "$SB/remotes/broken.git"
    run_update_input '2\n'
    assert_dir "$RDIR/library/simulation"
    assert_eq "$(lib_protocol)" 1
}

test_menu_library_writes_pth_on_old_install() {
    make_install legacy
    run_update_input '2\n'
    assert_file "$(venv_site)/racecar_student.pth"
}

test_menu_sim_refused_while_sim_running() {
    make_install
    touch "$SB/state/sim_running"
    run_update_input '3\n3\n'                    # 3) sim, 3) linux
    assert_contains "$SB/out" "RacecarSim is still running"
    assert_dir "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.0"
}
