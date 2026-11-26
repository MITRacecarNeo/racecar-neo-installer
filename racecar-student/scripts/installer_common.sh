# shellcheck shell=bash
# installer_common.sh: helpers shared by setup.sh and update.sh.
#
# Sourced, never run. Must keep working in bash 3.2 (macOS) and bash 5 (Ubuntu 22.04/24.04).
# Functions only print and return a status; the calling script decides whether to stop.
#
# Test hooks (never needed by students): RACECAR_PROC_DIR replaces /proc.

_RC_PROC="${RACECAR_PROC_DIR:-/proc}"

_rc_red()    { printf '\033[1;31m%s\033[0m\n' "$*"; }
_rc_yellow() { printf '\033[1;33m%s\033[0m\n' "$*"; }
_rc_green()  { printf '\033[1;32m%s\033[0m\n' "$*"; }

# ----------------------------------------------------------------------------
# Library wiring: racecar_student.pth makes `import racecar_core` work without sys.path edits.
# ----------------------------------------------------------------------------

# rc_write_pth <neo_dir> <racecar_dir>: (re)write racecar_student.pth into racecar-venv.
# Prints the .pth path on success.
rc_write_pth() {
    local neo_dir="$1" racecar_dir="$2" py site
    py="${neo_dir}/racecar-venv/bin/python3"
    [ -x "$py" ] || py="${neo_dir}/racecar-venv/bin/python"
    if [ ! -x "$py" ] || [ ! -d "${racecar_dir}/library" ]; then
        return 1
    fi
    site=$("$py" -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])' 2>/dev/null)
    if [ -z "$site" ] || [ ! -d "$site" ]; then
        return 1
    fi
    printf '%s\n' "${racecar_dir}/library" > "${site}/racecar_student.pth" || return 1
    printf '%s\n' "${site}/racecar_student.pth"
}

# ----------------------------------------------------------------------------
# Simulator / library version pairing (RC27-12).
# ----------------------------------------------------------------------------

# rc_sim_version <neo_dir>: prints the simulator version from the RacecarSim_<OS>_v<x.y.z> folder.
rc_sim_version() {
    local root="$1/RacecarNeo-Simulator" d v
    [ -d "$root" ] || return 1
    for d in "$root"/RacecarSim_*; do
        [ -d "$d" ] || continue
        v="${d##*_v}"
        case "$v" in
            [0-9]*.[0-9]*) printf '%s\n' "$v"; return 0 ;;
        esac
    done
    return 1
}

# rc_lib_protocol <racecar_dir>: prints the library's simulator protocol (__VERSION).
rc_lib_protocol() {
    local f="$1/library/simulation/racecar_core_sim.py" v
    [ -f "$f" ] || return 1
    v=$(sed -n 's/^[[:space:]]*__VERSION[[:space:]]*=[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$f" | head -n1)
    [ -n "$v" ] || return 1
    printf '%s\n' "$v"
}

# rc_version_ge <a> <b>: true when dotted version a >= b (numeric, up to 3 parts).
rc_version_ge() {
    local a1 a2 a3 b1 b2 b3
    IFS=. read -r a1 a2 a3 <<EOF
$1
EOF
    IFS=. read -r b1 b2 b3 <<EOF
$2
EOF
    a1=${a1:-0}; a2=${a2:-0}; a3=${a3:-0}; b1=${b1:-0}; b2=${b2:-0}; b3=${b3:-0}
    a3=${a3%%[!0-9]*}; b3=${b3%%[!0-9]*}
    [ "$a1" -ne "$b1" ] && { [ "$a1" -gt "$b1" ]; return; }
    [ "$a2" -ne "$b2" ] && { [ "$a2" -gt "$b2" ]; return; }
    [ "${a3:-0}" -ge "${b3:-0}" ]
}

# rc_version_check <neo_dir> <racecar_dir>: print the simulator/library pair and whether it matches.
# Returns 0 when matched, 1 when mismatched or unknown.
#   Library protocol 2 (Oct 2026+) needs RacecarSim v2.9.3 or later (older sims refuse it).
#   Library protocol 1 runs on RacecarSim up to v2.9.1; on v2.9.2+ it reads only 720 of the
#   1080 LIDAR samples, with no error.
#   The 2026-27 autograder pages require RacecarSim v2.9.4 or later.
rc_version_check() {
    local sim lib ok=0
    sim=$(rc_sim_version "$1") || sim=""
    lib=$(rc_lib_protocol "$2") || lib=""
    echo "Version check:"
    echo "  Simulator:        ${sim:+RacecarSim v}${sim:-unknown (no RacecarSim_* folder in $1/RacecarNeo-Simulator)}"
    echo "  Library protocol: ${lib:-unknown (no __VERSION in library/simulation/racecar_core_sim.py)}"
    if [ -z "$sim" ] || [ -z "$lib" ]; then
        ok=1
    elif [ "$lib" -ge 2 ]; then
        rc_version_ge "$sim" 2.9.3 || ok=1
    else
        rc_version_ge "$sim" 2.9.2 && ok=1
    fi
    if [ "$ok" -eq 0 ]; then
        _rc_green "  [OK] Simulator and library match."
        if [ -n "$sim" ] && ! rc_version_ge "$sim" 2.9.4; then
            _rc_yellow "  [WARN] The 2026-27 autograders need RacecarSim v2.9.4 or later: update both (update.sh all)."
        fi
        return 0
    fi
    echo ""
    _rc_red "  ######################################################################"
    _rc_red "  ##  WARNING: the simulator and the library DO NOT MATCH.            ##"
    _rc_red "  ##  Programs may be refused by the simulator, or LIDAR/IMU data will ##"
    _rc_red "  ##  be wrong with no error. Update BOTH together:                    ##"
    _rc_red "  ##      bash racecar-neo-installer/racecar-student/scripts/update.sh all"
    _rc_red "  ######################################################################"
    return 1
}

# ----------------------------------------------------------------------------
# Is the simulator running? (RC27-13: deleting its folder while it runs fails half-way.)
# ----------------------------------------------------------------------------

# rc_sim_running <platform>: true when a RacecarSim process is found.
#   windows: asks Windows via tasklist.exe (WSL interop). mac/linux: pgrep.
rc_sim_running() {
    case "$1" in
        windows)
            command -v tasklist.exe >/dev/null 2>&1 || return 1
            (cd / && tasklist.exe /FI "IMAGENAME eq RacecarSim.exe" /NH 2>/dev/null) \
                | tr -d '\r' | grep -qi 'RacecarSim\.exe'
            ;;
        *)
            command -v pgrep >/dev/null 2>&1 || return 1
            pgrep -f 'RacecarSim\.x86_64|RacecarSim\.app/Contents/MacOS/|/RacecarSim$' >/dev/null 2>&1
            ;;
    esac
}

# rc_can_check_sim_running <platform>: true when rc_sim_running can actually look.
rc_can_check_sim_running() {
    case "$1" in
        windows) command -v tasklist.exe >/dev/null 2>&1 ;;
        *)       command -v pgrep >/dev/null 2>&1 ;;
    esac
}

# ----------------------------------------------------------------------------
# Shell wiring for installs made by older installers (RC27-13).
# Installers before May 2026 wrote no .local_bashrc.sh: they appended the venv activation and a
# block that sources .config to ~/.bashrc, and .config itself ran 'sudo sysctl ...' (Linux/Mac)
# or exported DISPLAY=localhost:42.0 (Windows). These helpers bring such an install to the
# current layout without touching labs, library or the venv.
# ----------------------------------------------------------------------------

# _rc_filter_file <file> <sed-script>: apply a sed script in place, portably (GNU and BSD sed),
# keeping the file's inode and permissions.
_rc_filter_file() {
    local f="$1" tmp
    [ -f "$f" ] || return 0
    tmp="${f}.racecar-tmp.$$"
    sed "$2" "$f" > "$tmp" && cat "$tmp" > "$f"
    rm -f "$tmp"
}

# rc_write_local_bashrc <neo_dir> <script_dir>: write .local_bashrc.sh exactly as setup.sh does.
rc_write_local_bashrc() {
    local neo_dir="$1" script_dir="$2"
    cat > "${script_dir}/.local_bashrc.sh" << BASHEOF
# RACECAR Neo environment — auto-generated by setup.sh
# Do not edit manually; re-run setup.sh to regenerate.

# Activate the racecar virtual environment
if [ -f "${neo_dir}/racecar-venv/bin/activate" ]; then
    source "${neo_dir}/racecar-venv/bin/activate"
fi

# Load racecar configuration
if [ -f "${script_dir}/.config" ]; then
    . "${script_dir}/.config"
fi

# Load the racecar tool and aliases
if [ -f "${script_dir}/racecar_tool.sh" ]; then
    . "${script_dir}/racecar_tool.sh"
fi
BASHEOF
}

# rc_wire_rc_file <rc_file> <neo_dir> <script_dir>: replace old RACECAR lines in a shell rc file
# with the single line setup.sh writes. Creates the file if needed.
rc_wire_rc_file() {
    local rc="$1" neo_dir="$2" script_dir="$3"
    touch "$rc" || return 1
    _rc_filter_file "$rc" '/# RACECAR_ALIASES$/d'
    _rc_filter_file "$rc" "\|source ${neo_dir}/racecar-venv/bin/activate|d"
    printf 'source "%s/.local_bashrc.sh" # RACECAR_ALIASES\n' "$script_dir" >> "$rc"
}

# rc_migrate_legacy_install <neo_dir> <script_dir> <wsl_version>: bring an old install's shell
# wiring up to date. Prints one line per change. Returns 0 (changes are best effort).
rc_migrate_legacy_install() {
    local neo_dir="$1" script_dir="$2" wsl="${3:-0}" cfg stamp keep line
    cfg="${script_dir}/.config"
    stamp=$(date '+%Y-%m-%d_%H-%M-%S')
    if [ -f "$cfg" ] && grep -qvE '^[[:space:]]*($|#|RACECAR_[A-Z_]+=)' "$cfg"; then
        cp "$cfg" "${cfg}.backup_${stamp}"
        keep='^[[:space:]]*($|#|RACECAR_[A-Z_]+=)'
        # On WSL1 an exported DISPLAY (XLaunch/Xming) is still needed: keep it.
        [ "$wsl" = 1 ] && keep='^[[:space:]]*($|#|RACECAR_[A-Z_]+=|export DISPLAY=)'
        grep -E "$keep" "${cfg}.backup_${stamp}" > "$cfg"
        echo "Updated .config: removed old commands (saved a copy as .config.backup_${stamp})"
        while IFS= read -r line; do
            echo "  removed: $line"
        done < <(grep -vE "$keep" "${cfg}.backup_${stamp}")
    fi
    if [ ! -f "${script_dir}/.local_bashrc.sh" ] && [ -f "$cfg" ]; then
        rc_write_local_bashrc "$neo_dir" "$script_dir"
        rc_wire_rc_file "$HOME/.bashrc" "$neo_dir" "$script_dir"
        if [ "$(uname)" = Darwin ]; then
            rc_wire_rc_file "$HOME/.zshrc" "$neo_dir" "$script_dir"
        fi
        echo "Created .local_bashrc.sh and updated your shell startup file (old installer layout)"
    fi
    return 0
}
