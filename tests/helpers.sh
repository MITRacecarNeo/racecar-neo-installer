# shellcheck shell=bash
# Test helpers: sandbox, fake remotes, fake installs, stubs and asserts.

fail() { echo "ASSERTION FAILED: $*"; exit 1; }
assert_file()     { [ -f "$1" ] || fail "file missing: $1"; }
assert_no_file()  { [ ! -e "$1" ] || fail "should not exist: $1"; }
assert_dir()      { [ -d "$1" ] || fail "dir missing: $1"; }
assert_contains() { grep -qE -- "$2" "$1" || fail "'$1' does not match /$2/"; }
assert_not_contains() { ! grep -qE -- "$2" "$1" || fail "'$1' unexpectedly matches /$2/"; }
assert_eq()       { [ "$1" = "$2" ] || fail "expected [$2], got [$1] ${3:-}"; }

# One venv template per run (copying it is much faster than creating one per test).
venv_template() {
    local t="$TEST_ROOT/venv-template"
    local py
    py=$(command -v python3.9 || command -v python3)
    if [ ! -x "$t/bin/python3" ]; then
        "$py" -m venv "$t" >/dev/null || fail "$py -m venv failed"
        "$t/bin/python3" -m pip --version >/dev/null 2>&1 || fail "venv from $py has no pip"
    fi
    echo "$t"
}

# The sandbox never sees the machine's own Python versions, uv or pip by accident (a GitHub
# runner has a uv and keeps actions/setup-python's Pythons outside /usr/bin):
# - sandbox_sysbin: the system commands, minus uv/uvx, pip and versioned pythonX.Y (built once);
# - sandbox_pythons: links pythonX.Y from the caller's PATH (e.g. setup-python's tool cache) into
#   the sandbox's pybin, so tests use exactly those interpreters and hide_commands can hide them.
sandbox_sysbin() {
    local d="$TEST_ROOT/sysbin" f n
    if [ ! -d "$d" ]; then
        mkdir -p "$d.tmp"
        for f in /usr/local/bin/* /usr/bin/* /bin/*; do
            n=${f##*/}
            case "$n" in
                uv|uvx|pip|pip[0-9]*|python[0-9].[0-9]*|python[0-9]-config) continue ;;
            esac
            [ -e "$d.tmp/$n" ] || ln -s "$f" "$d.tmp/$n"
        done
        mv "$d.tmp" "$d"
    fi
    printf '%s\n' "$d"
}

sandbox_pythons() {
    local v p
    for v in 3.9 3.10 3.11 3.12 3.13 3.14 3.15; do
        p=$(command -v "python$v" 2>/dev/null) || continue
        ln -s "$p" "$1/python$v"
    done
}

# sandbox_new <name>: fresh HOME, stub bin dir and fake GitHub for one test.
sandbox_new() {
    SB="$TEST_ROOT/sb_$1"
    rm -rf "$SB"; mkdir -p "$SB/home" "$SB/bin" "$SB/pybin" "$SB/remotes" "$SB/state"
    sandbox_pythons "$SB/pybin"                      # still the caller's PATH here
    PATH="$SB/bin:$SB/pybin:$(sandbox_sysbin)"
    export SB HOME="$SB/home" PATH
    export GIT_CONFIG_GLOBAL="$HOME/.gitconfig" GIT_CONFIG_NOSYSTEM=1
    export PIP_NO_INDEX=1 PIP_DISABLE_PIP_VERSION_CHECK=1
    # No system Python unless a test puts one here (rc_system_python looks in this folder).
    export RC_SYSTEM_PYTHON_DIR="$SB/system-python"
    unset RACECAR_PYTHON_SOURCE
    unset RACECAR_UPDATE_REEXEC RACECAR_SIM_IP RACECAR_SIM_RELAY RACECAR_CONFIG_LOADED VIRTUAL_ENV
    git config --global user.name test; git config --global user.email test@example.invalid
    git config --global init.defaultBranch main
    git config --global advice.detachedHead false
    # Every MITRacecarNeo URL (with or without .git) resolves inside the sandbox; a repo that
    # was not published there simply fails to clone. Nothing reaches GitHub.
    git config --global "url.file://$SB/remotes/.insteadOf" "https://github.com/MITRacecarNeo/"
    make_stubs
    make_remotes
    NEO="$HOME/racecar-neo-installer"; RDIR="$NEO/racecar-student"; SDIR="$RDIR/scripts"
    export NEO RDIR SDIR
}

# Commit the contents of a directory as branch <branch> of bare repo <name>.
_publish() { # name branch srcdir
    local bare="$SB/remotes/$1.git" work="$SB/work_$1_$2"
    [ -d "$bare" ] || { git init -q --bare "$bare" && ln -s "$1.git" "$SB/remotes/$1"; }
    rm -rf "$work"; mkdir -p "$work"; cp -a "$3"/. "$work"/
    { git -C "$work" init -q -b "$2" && git -C "$work" add -A && git -C "$work" commit -q -m "$1 $2" \
        && git -C "$work" push -q -f "$bare" "$2:$2"; } || fail "publish $1/$2"
    rm -rf "$work"
}

# A library tree speaking protocol <n>.
_library_tree() { # dir protocol
    mkdir -p "$1/library/simulation" "$1/library/real"
    echo "" > "$1/library/real/racecar_core_real.py"
    printf 'class RacecarSim:\n    __VERSION = %s\n' "$2" > "$1/library/simulation/racecar_core_sim.py"
    echo "PROTOCOL = $2" > "$1/library/racecar_core.py"
    echo "" > "$1/library/racecar_utils.py"
}

make_remotes() {
    local d="$SB/src"
    rm -rf "$d"; mkdir -p "$d"
    # Simulator: one branch per platform, v2.9.5.
    mkdir -p "$d/sim_linux/RacecarSim_Linux_v2.9.5" "$d/sim_windows/RacecarSim_Windows_v2.9.5" "$d/sim_mac/RacecarSim_Mac_v2.9.5/RacecarSim.app"
    echo bin > "$d/sim_linux/RacecarSim_Linux_v2.9.5/RacecarSim.x86_64"
    echo exe > "$d/sim_windows/RacecarSim_Windows_v2.9.5/RacecarSim.exe"
    echo app > "$d/sim_mac/RacecarSim_Mac_v2.9.5/RacecarSim.app/Info.plist"
    _publish RacecarNeo-Simulator linux "$d/sim_linux"
    _publish RacecarNeo-Simulator windows "$d/sim_windows"
    _publish RacecarNeo-Simulator mac "$d/sim_mac"
    git -C "$SB/remotes/RacecarNeo-Simulator.git" symbolic-ref HEAD refs/heads/linux
    # Library: protocol 2 (current).
    _library_tree "$d/lib" 2
    _publish racecar-neo-library main "$d/lib"
    # Labs: prereq and outreach only (oneshot/mites have no remote: clone fails).
    local c
    for c in prereq outreach; do
        mkdir -p "$d/labs_$c/labs/lab_a"
        echo "# fresh $c template" > "$d/labs_$c/labs/lab_a/lab_a.py"
        _publish "racecar-neo-$c-labs" main "$d/labs_$c"
    done
    # Installer: the scripts under test (offline requirements).
    mkdir -p "$d/inst/racecar-student"
    cp -a "$SCRIPTS_SRC" "$d/inst/racecar-student/scripts"
    rm -rf "$d/inst/racecar-student/scripts/.logs" "$d/inst/racecar-student/scripts/.config" "$d/inst/racecar-student/scripts/.local_bashrc.sh"
    : > "$d/inst/racecar-student/scripts/requirements.txt"
    test_constraints "$d/inst/racecar-student/scripts"
    _publish racecar-neo-installer main "$d/inst"
}

# Stubs: pgrep/tasklist.exe report a running sim when $SB/state/sim_running exists; sudo and
# cmd.exe only record that they were called.
make_stubs() {
    printf '%s\n' '#!/bin/sh' \
        '[ -f "$SB/state/sim_running" ] && { echo 4242; exit 0; }' \
        'exit 1' > "$SB/bin/pgrep"
    printf '%s\n' '#!/bin/sh' \
        'if [ -f "$SB/state/sim_running" ]; then' \
        '  printf "RacecarSim.exe               4242 Console                    1    812,345 K\r\n"' \
        'else' \
        '  printf "INFO: No tasks are running which match the specified criteria.\r\n"' \
        'fi' > "$SB/bin/tasklist.exe"
    printf '%s\n' '#!/bin/sh' 'echo "sudo $*" >> "$SB/state/sudo_calls"' 'exit 1' > "$SB/bin/sudo"
    printf '%s\n' '#!/bin/sh' 'echo "cmd.exe $*" >> "$SB/state/cmd_calls"' 'exit 1' > "$SB/bin/cmd.exe"
    # Nothing is downloaded: curl only records its arguments and fails.
    printf '%s\n' '#!/bin/sh' 'echo "curl $*" >> "$SB/state/curl_calls"' 'exit 22' > "$SB/bin/curl"
    # Every apt package counts as installed, except those listed in $SB/state/apt_missing.
    printf '%s\n' '#!/bin/sh' 'for a in "$@"; do p=$a; done' \
        'grep -qx "$p" "$SB/state/apt_missing" 2>/dev/null && exit 1' \
        'printf "install ok installed"' > "$SB/bin/dpkg-query"
    printf '%s
' '#!/bin/sh' 'echo "apt-get $*" >> "$SB/state/apt_calls"' 'exit 1' > "$SB/bin/apt-get"
    make_fake_uv "$SB/bin/uv"
    chmod +x "$SB/bin/"*
}

# make_fake_uv <path>: a uv that records its arguments. 'python install/find X.Y' succeed when
# this machine has pythonX.Y (find prints it); 'pip install' does nothing (no index offline).
make_fake_uv() {
    printf '%s\n' '#!/bin/sh' 'echo "uv $*" >> "$SB/state/uv_calls"' 'for a in "$@"; do last=$a; done' \
        'case "$1 ${2:-}" in' \
        '  "--version "*) echo "uv 0.13.9 (fake)" ;;' \
        '  "python install"|"python find")' \
        '    p=$(command -v "python$last") || { echo "error: No download found for Python $last" >&2; exit 2; }' \
        '    [ "$2" = find ] && echo "$p" ;;' \
        'esac' 'exit 0' > "$1"
    chmod +x "$1"
}

# make_install [legacy]: an existing student install with sim v2.9.0, library protocol 1,
# a labs folder holding student work, and racecar-venv. 'legacy' = layout written by the
# Oct 2025 installer (621cb0a): no .local_bashrc.sh, no .pth, .config running sudo.
make_install() {
    mkdir -p "$RDIR/labs/lab_a" "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.0"
    cp -a "$SCRIPTS_SRC" "$SDIR"
    rm -rf "$SDIR/.logs" "$SDIR/.config" "$SDIR/.local_bashrc.sh"
    : > "$SDIR/requirements.txt"
    test_constraints "$SDIR"
    _library_tree "$RDIR" 1
    echo "# my lab work" > "$RDIR/labs/lab_a/lab_a.py"
    echo "student notes" > "$RDIR/labs/my_notes.txt"
    echo bin > "$NEO/RacecarNeo-Simulator/RacecarSim_Linux_v2.9.0/RacecarSim.x86_64"
    cp -a "$(venv_template)" "$NEO/racecar-venv"
    sed -i "s|^VIRTUAL_ENV=.*|VIRTUAL_ENV=\"$NEO/racecar-venv\"|" "$NEO/racecar-venv/bin/activate"
    if [ "${1:-}" = legacy ]; then
        printf 'RACECAR_ABSOLUTE_PATH=%s\nRACECAR_IP=127.0.0.1\nRACECAR_TEAM=student\nRACECAR_CONFIG_LOADED=TRUE\nsudo sysctl -w net.ipv4.udp_mem=65535 131071 262142\n' "$RDIR" > "$SDIR/.config"
        {
            echo "source $NEO/racecar-venv/bin/activate"
            echo "# Source RACECAR tool # RACECAR_ALIASES"
            echo "if [ -f \"$SDIR/.config\" ]; then # RACECAR_ALIASES"
            echo "    . \"$SDIR/.config\" # RACECAR_ALIASES"
            echo "fi # RACECAR_ALIASES"
        } > "$HOME/.bashrc"
    else
        printf 'RACECAR_ABSOLUTE_PATH=%s\nRACECAR_IP=127.0.0.1\nRACECAR_TEAM=student\nRACECAR_CONFIG_LOADED=TRUE\n' "$RDIR" > "$SDIR/.config"
        echo "# RACECAR Neo environment" > "$SDIR/.local_bashrc.sh"
        echo "source \"$SDIR/.local_bashrc.sh\" # RACECAR_ALIASES" > "$HOME/.bashrc"
        echo "$RDIR/library" > "$(venv_site)/racecar_student.pth"
    fi
}

venv_site() { "$NEO/racecar-venv/bin/python3" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])'; }
lib_protocol() { sed -n 's/.*__VERSION = \([0-9]*\).*/\1/p' "$RDIR/library/simulation/racecar_core_sim.py"; }

# run_update <args...>: run the installed update.sh with no terminal on stdin; output in $SB/out.
run_update() {
    ( cd "$HOME" && bash "$SDIR/update.sh" "$@" </dev/null ) >"$SB/out" 2>&1
    echo $? > "$SB/rc"
    cat "$SB/out"
}
# run_update_input <stdin-text> <args...>: same, answering menus from stdin.
run_update_input() {
    local input="$1"; shift
    ( cd "$HOME" && printf '%b' "$input" | bash "$SDIR/update.sh" "$@" ) >"$SB/out" 2>&1
    echo $? > "$SB/rc"
    cat "$SB/out"
}
rc() { cat "$SB/rc"; }

# make_fresh_installer: a fresh clone of the installer (scripts only), as before setup.sh.
make_fresh_installer() {
    mkdir -p "$RDIR"
    cp -a "$SCRIPTS_SRC" "$SDIR"
    rm -rf "$SDIR/.logs" "$SDIR/.config" "$SDIR/.local_bashrc.sh"
    : > "$SDIR/requirements.txt"
    test_constraints "$SDIR"
}

# test_constraints <scripts dir>: the tested Pythons in a sandbox are this machine's 3.9 (legacy)
# and 3.10, so the default for a new racecar-venv is 3.10. The lock files are empty (offline).
test_constraints() {
    rm -rf "$1/constraints"; mkdir -p "$1/constraints"
    echo '# racecar: legacy (test)' > "$1/constraints/py3.9.txt"
    echo '# test' > "$1/constraints/py3.10.txt"
}

# hide_commands <name...>: rebuild PATH so the named commands are not found (e.g. python3.9).
hide_commands() {
    local d="$SB/sysbin" f n skip
    mkdir -p "$d"
    for f in "$SB/pybin"/* "$(sandbox_sysbin)"/*; do
        n=$(basename "$f"); skip=false
        # shellcheck disable=SC2254  # patterns are globs on purpose
        for h in "$@"; do case "$n" in $h) skip=true ;; esac; done
        $skip || [ -e "$d/$n" ] || ln -s "$f" "$d/$n"
    done
    export PATH="$SB/bin:$d"
}

fake_os_release() { # ID VERSION_ID [UBUNTU_CODENAME] [ID_LIKE]
    printf 'NAME="Fake"\nID=%s\nVERSION_ID="%s"\nUBUNTU_CODENAME=%s\nID_LIKE=%s\nPRETTY_NAME="Fake %s %s"\n' \
        "$1" "$2" "${3:-}" "${4:-}" "$1" "$2" > "$SB/os-release"
    export RACECAR_OS_RELEASE_FILE="$SB/os-release"
}

fake_proc() { # version-string osrelease-string
    mkdir -p "$SB/proc/sys/kernel"
    echo "$1" > "$SB/proc/version"
    echo "$2" > "$SB/proc/sys/kernel/osrelease"
    export RACECAR_PROC_DIR="$SB/proc"
}

fake_macos() { # productVersion
    printf '#!/bin/sh\ncase "$1" in -s|"") echo Darwin ;; -m) echo arm64 ;; -r) echo 23.0.0 ;; *) echo "Darwin fake 23.0.0 arm64" ;; esac\n' > "$SB/bin/uname"
    printf '#!/bin/sh\necho %s\n' "$1" > "$SB/bin/sw_vers"
    chmod +x "$SB/bin/uname" "$SB/bin/sw_vers"
}

fake_free_mb() { # MB free reported by df
    printf '#!/bin/sh\necho "Filesystem 1024-blocks Used Available Capacity Mounted on"\necho "/dev/fake 999999999 1 %s 1%% /"\n' "$(( $1 * 1024 ))" > "$SB/bin/df"
    chmod +x "$SB/bin/df"
}

# run_setup <stdin-text> <args...>: run setup.sh from the fresh installer; output in $SB/out.
run_setup() {
    local input="$1"; shift
    ( cd "$HOME" && printf '%b' "$input" | bash "$SDIR/setup.sh" "$@" ) >"$SB/out" 2>&1
    echo $? > "$SB/rc"
    cat "$SB/out"
}

# fake_windows_profile <C:\path>: cmd.exe reports this %USERPROFILE%, and wslpath cannot map it,
# so setup.sh/update.sh stop before writing anything for Windows.
fake_windows_profile() {
    printf '#!/bin/sh\necho "cmd.exe $*" >> "$SB/state/cmd_calls"\nprintf '"'"'%%s\r\n'"'"' '"'"'%s'"'"'\n' "$1" > "$SB/bin/cmd.exe"
    printf '#!/bin/sh\nexit 1\n' > "$SB/bin/wslpath"
    chmod +x "$SB/bin/cmd.exe" "$SB/bin/wslpath"
}

# stub_powershell: powershell.exe records its arguments (one per line) and stdin, then exits 0.
stub_powershell() {
    printf '%s\n' '#!/bin/sh' 'for a in "$@"; do printf "%s\n" "$a"; done > "$SB/state/powershell_args"' \
        'cat > "$SB/state/powershell_stdin"' 'exit 0' > "$SB/bin/powershell.exe"
    chmod +x "$SB/bin/powershell.exe"
}
