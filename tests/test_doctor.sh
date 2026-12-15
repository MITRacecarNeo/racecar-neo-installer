# shellcheck shell=bash
# RC27-73: 'racecar doctor' (diagnose.py) also checks the installation, and --fix repairs the
# safe, common problems: library wiring (.pth), CRLF line endings, missing Python packages and
# missing relay files. Risky problems stay printed instructions.

# Native Linux, quiet stand-ins for the Windows/network tools; the UDP probe stays on loopback.
_doctor() {
    fake_proc "Linux version 6.8.0-49-generic" "6.8.0-49-generic"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/powershell.exe"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/ping"
    chmod +x "$SB/bin/powershell.exe" "$SB/bin/ping"
    ( cd / && RACECAR_SIM_IP=127.0.0.1 timeout 300 python3 "$SDIR/diagnose.py" "$@" ) >"$SB/out" 2>&1
    echo $? > "$SB/rc"
    cat "$SB/out"
}

test_doctor_healthy_install_has_no_problems() {
    make_install
    _doctor
    assert_eq "$(rc)" 0 "(diagnose.py exit code)"
    assert_contains "$SB/out" "\[7\] Installation"
    assert_not_contains "$SB/out" "PROBLEM"
}

test_doctor_fix_rewires_the_library() {
    make_install
    rm "$(venv_site)/racecar_student.pth"
    _doctor
    assert_eq "$(rc)" 1
    assert_contains "$SB/out" "PROBLEM .*racecar_student.pth"
    _doctor --fix
    assert_eq "$(rc)" 0
    assert_contains "$SB/out" "FIXED .*library wired"
    assert_eq "$(cat "$(venv_site)/racecar_student.pth")" "$RDIR/library"
}

test_doctor_fix_removes_crlf_from_the_racecar_tool() {
    make_install
    sed -i 's/$/\r/' "$SDIR/racecar_tool.sh"
    _doctor
    assert_contains "$SB/out" "PROBLEM racecar_tool.sh has Windows \(CRLF\) line endings"
    _doctor --fix
    if grep -q "$(printf '\r')" "$SDIR/racecar_tool.sh"; then fail "CRLF still there"; fi
    out=$(bash -c '. "$1/.config"; . "$1/racecar_tool.sh"; racecar test' _ "$SDIR" 2>&1)
    printf '%s\n' "$out" | grep -q successfully || fail "racecar tool does not load: $out"
}

test_doctor_fix_installs_missing_requirements() {
    make_install
    echo "racecar-probe-pkg >= 1.0" > "$SDIR/requirements.txt"
    # This uv 'installs' each requirement by writing its metadata into the venv.
    printf '%s\n' '#!/bin/sh' 'echo "uv $*" >> "$SB/state/uv_calls"' \
        '[ "$1 $2" = "--version " ] && { echo "uv 0.13.9"; exit 0; }' \
        'if [ "$1 $2" = "pip install" ]; then' \
        '  site=$("$4" -c "import sysconfig; print(sysconfig.get_paths()[\"purelib\"])")' \
        '  mkdir -p "$site/racecar_probe_pkg-1.0.dist-info"' \
        '  printf "Metadata-Version: 2.1\nName: racecar-probe-pkg\nVersion: 1.0\n" > "$site/racecar_probe_pkg-1.0.dist-info/METADATA"' \
        'fi' 'exit 0' > "$SB/bin/uv"
    chmod +x "$SB/bin/uv"
    _doctor
    assert_contains "$SB/out" "PROBLEM Python packages missing from racecar-venv: racecar-probe-pkg"
    _doctor --fix
    assert_contains "$SB/state/uv_calls" "pip install --python $NEO/racecar-venv/bin/python3 -r $SDIR/requirements.txt"
    assert_contains "$SB/out" "FIXED .*Python packages installed: racecar-probe-pkg"
    assert_eq "$(rc)" 0
}

test_doctor_fix_restores_relay_files_from_git() {
    make_install
    git -C "$NEO" init -q && git -C "$NEO" add racecar-student/scripts && git -C "$NEO" commit -q -m install
    rm -rf "$SDIR/sim_relay"
    _doctor --fix
    assert_contains "$SB/out" "FIXED .*relay files restored"
    assert_file "$SDIR/sim_relay/relay_wsl.py"
    assert_file "$SDIR/sim_relay/relay_win.ps1"
}

test_doctor_relay_files_without_git_is_an_instruction() {
    make_install
    rm -rf "$SDIR/sim_relay"
    _doctor --fix
    assert_eq "$(rc)" 1
    assert_contains "$SB/out" "relay files missing.*update.sh\" scripts"
    assert_no_file "$SDIR/sim_relay/relay_wsl.py"
}

test_doctor_leaves_risky_problems_as_instructions() {
    make_install
    rm -rf "$NEO/racecar-venv"
    echo "export DISPLAY=localhost:42.0" >> "$SDIR/.config"
    cp "$SDIR/.config" "$SB/config.before"
    _doctor --fix
    assert_eq "$(rc)" 1
    assert_contains "$SB/out" "racecar-venv is missing or broken.*setup.sh\" --yes"
    assert_no_file "$NEO/racecar-venv"
    cmp -s "$SDIR/.config" "$SB/config.before" || fail ".config changed"
}

test_racecar_doctor_command_runs_the_checks() {
    make_install
    fake_proc "Linux version 6.8.0-49-generic" "6.8.0-49-generic"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/ping"; chmod +x "$SB/bin/ping"
    out=$(cd / && RACECAR_SIM_IP=127.0.0.1 bash -c '. "$1/.config"; . "$1/racecar_tool.sh"; racecar doctor; racecar help' _ "$SDIR" 2>&1)
    printf '%s\n' "$out" | grep -q "\[7\] Installation" || fail "racecar doctor did not run the checks: $out"
    printf '%s\n' "$out" | grep -q "racecar doctor" || fail "racecar help does not list doctor"
}
