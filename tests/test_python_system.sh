# shellcheck shell=bash
# RC27-106: where the operating system ships the Python racecar-venv needs (Ubuntu 24.04 ships 3.12
# as /usr/bin/python3.12), setup uses it, adding pythonX.Y-venv and pythonX.Y-tk with apt, so
# Ubuntu's security updates keep the interpreter patched. Without it (Ubuntu 22.04, macOS), or when
# apt cannot add the packages, or with RACECAR_PYTHON_SOURCE=uv, Python comes from uv as before.

_venv_base() { "$NEO/racecar-venv/bin/python3" -c 'import sys; print(sys._base_executable)'; }

# _system_python X.Y: put this machine's pythonX.Y in the sandbox's system folder; tkinter is
# reported present even where the test machine has no Tk.
_system_python() {
    local real
    real=$(command -v "python$1") || return 1
    mkdir -p "$RC_SYSTEM_PYTHON_DIR"
    printf '%s\n' '#!/bin/sh' \
        '[ "$1" = -c ] && [ "$2" = "import tkinter" ] && exit 0' \
        "exec \"$real\" \"\$@\"" > "$RC_SYSTEM_PYTHON_DIR/python$1"
    chmod +x "$RC_SYSTEM_PYTHON_DIR/python$1"
}

test_system_python_is_used_when_the_os_ships_it() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _system_python 3.10 || fail "no python3.10 on this machine"
    run_setup '' --yes --os linux --curriculum prereq
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    assert_contains "$SB/out" "Using the system Python 3.10"
    assert_not_contains "$SB/state/uv_calls" "python install"
    assert_no_file "$SB/state/sudo_calls"              # venv and tk already installed: no sudo
}

test_missing_venv_and_tk_packages_are_installed_with_apt() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _system_python 3.10 || fail "no python3.10 on this machine"
    printf 'python3.10-venv\npython3.10-tk\n' > "$SB/state/apt_missing"
    printf '%s\n' '#!/bin/sh' 'echo "sudo $*" >> "$SB/state/sudo_calls"' 'rm -f "$SB/state/apt_missing"' 'exit 0' > "$SB/bin/sudo"
    run_setup '' --yes --os linux --curriculum prereq
    assert_contains "$SB/state/sudo_calls" "apt-get install -y -q python3.10-venv python3.10-tk$"
    assert_contains "$SB/out" "Using the system Python 3.10"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
}

test_apt_failure_falls_back_to_uv() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _system_python 3.10 || fail "no python3.10 on this machine"
    printf 'python3.10-tk\n' > "$SB/state/apt_missing"     # the sandbox sudo fails
    run_setup '' --yes --os linux --curriculum prereq
    assert_contains "$SB/out" "Could not install python3.10-tk; using a Python 3.10 from uv instead"
    assert_contains "$SB/state/uv_calls" "python install 3.10"
    assert_contains "$SB/out" "All [0-9]+ checks passed"
}

test_racecar_python_source_uv_skips_the_system_python() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _system_python 3.10 || fail "no python3.10 on this machine"
    RACECAR_PYTHON_SOURCE=uv run_setup '' --yes --os linux --curriculum prereq
    assert_not_contains "$SB/out" "Using the system Python"
    assert_contains "$SB/state/uv_calls" "python install 3.10"
}

test_without_a_system_python_uv_is_used() {
    make_fresh_installer
    fake_os_release ubuntu 22.04 jammy                  # 22.04 has no python3.12 package
    run_setup '' --yes --os linux --curriculum prereq
    assert_contains "$SB/state/uv_calls" "python install 3.10"
    assert_not_contains "$SB/out" "Using the system Python"
}
