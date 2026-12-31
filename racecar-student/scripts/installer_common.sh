# shellcheck shell=bash
# installer_common.sh: helpers shared by setup.sh and update.sh.
#
# Sourced, never run. Must keep working in bash 3.2 (macOS) and bash 5 (Ubuntu 22.04 and newer).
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
    # Lines a current .config may hold: RACECAR_* settings and the tagged WSL 1 fallback.
    keep='^[[:space:]]*($|#|RACECAR_[A-Z_]+=)|# RACECAR_WSL1_FALLBACK$'
    # On WSL1 an exported DISPLAY (XLaunch/Xming) is still needed: keep it.
    [ "$wsl" = 1 ] && keep='^[[:space:]]*($|#|RACECAR_[A-Z_]+=|export DISPLAY=)|# RACECAR_WSL1_FALLBACK$'
    if [ -f "$cfg" ] && grep -qvE "$keep" "$cfg"; then
        cp "$cfg" "${cfg}.backup_${stamp}"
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
    # Older setup.sh wrote RACECAR_ABSOLUTE_PATH unquoted: with a space in the path every new
    # shell printed an error and the racecar tool lost the labs folder. Re-quote it.
    if [ -f "$cfg" ] && grep -qE '^RACECAR_ABSOLUTE_PATH=[^"'"'"'\\]*[[:space:]]' "$cfg"; then
        _rc_filter_file "$cfg" '/^RACECAR_ABSOLUTE_PATH=/d'
        printf 'RACECAR_ABSOLUTE_PATH=%q\n' "$(dirname "$script_dir")" >> "$cfg"
        echo "Fixed .config: quoted RACECAR_ABSOLUTE_PATH (the path contains spaces)"
    fi
    # WSL 1 needs the fallback settings (RC27-01); WSL 2 is strongly recommended instead.
    if [ "$wsl" = 1 ] && [ -f "$cfg" ] && ! grep -q '# RACECAR_WSL1_FALLBACK$' "$cfg"; then
        rc_wsl1_message
        rc_write_wsl1_fallback "$cfg"
    fi
    return 0
}

# ----------------------------------------------------------------------------
# Preflight checks (RC27-17): stop early, with alternatives, on systems the current
# toolchain cannot support, instead of failing half-way through the install.
# RACECAR_IGNORE_PREFLIGHT=1 turns the stops into warnings (staff / advanced users).
# Test hook: RACECAR_OS_RELEASE_FILE replaces /etc/os-release.
# ----------------------------------------------------------------------------

_RC_OS_RELEASE="${RACECAR_OS_RELEASE_FILE:-/etc/os-release}"

# rc_wsl_version: prints 0 (not WSL), 1 or 2.
#   WSL1 kernels are named like 4.4.0-19041-Microsoft; WSL2 kernels like
#   5.15.153.1-microsoft-standard-WSL2 (older WSL2 kernels: 4.19.x-microsoft-standard).
rc_wsl_version() {
    grep -qi microsoft "$_RC_PROC/version" 2>/dev/null || { echo 0; return; }
    if grep -qiE 'wsl2|microsoft-standard' "$_RC_PROC/sys/kernel/osrelease" 2>/dev/null; then
        echo 2
    elif grep -q 'Microsoft' "$_RC_PROC/sys/kernel/osrelease" 2>/dev/null; then
        echo 1
    else
        echo 2
    fi
}

# rc_wsl1_message: why WSL1 is a problem and how to convert.
rc_wsl1_message() {
    local distro="${WSL_DISTRO_NAME:-<distro name from wsl -l -v>}"
    _rc_yellow "[WARN] This Ubuntu runs on WSL 1. RACECAR Neo needs WSL 2:"
    echo "       the simulator (v2.9.1+) only talks to programs on the same computer or in WSL 2,"
    echo "       WSL 1 has no WSLg, so camera windows (cv2.imshow) cannot open without an X server,"
    echo "       and the 'racecar sim' relay that keeps camera labs from freezing needs WSL 2."
    echo "       Convert this distro (your files are kept): close Ubuntu, open PowerShell and run"
    echo ""
    echo "           wsl --set-version ${distro} 2"
    echo ""
    echo "       then reopen Ubuntu. (If that fails, enable 'Virtual Machine Platform' first:"
    echo "       wsl --install --no-distribution, and restart Windows.)"
}

# rc_os_release_field <FIELD>: value of a field in /etc/os-release (empty if missing).
rc_os_release_field() {
    [ -r "$_RC_OS_RELEASE" ] || return 0
    (
        # shellcheck disable=SC1090
        . "$_RC_OS_RELEASE" 2>/dev/null
        eval "printf '%s' \"\${$1:-}\""
    )
}

# rc_preflight_linux: Ubuntu 22.04+ (Python 3.9 comes from the deadsnakes PPA, which no longer
# builds for 20.04, or from uv where apt cannot install it from the PPA: RC27-102).
# WSL1 is reported (not a stop: see rc_wsl1_message).
rc_preflight_linux() {
    local id ver like codename pretty old="" py
    case "$(rc_wsl_version)" in
        1) rc_wsl1_message ;;
        2) echo "[OK] Windows Subsystem for Linux: WSL 2 (required for Windows)" ;;
    esac
    id=$(rc_os_release_field ID)
    ver=$(rc_os_release_field VERSION_ID)
    like=$(rc_os_release_field ID_LIKE)
    codename=$(rc_os_release_field UBUNTU_CODENAME)
    pretty=$(rc_os_release_field PRETTY_NAME)
    if [ "$id" = ubuntu ]; then
        rc_version_ge "${ver:-0}" 22.04 || old="Ubuntu ${ver}"
    else
        case " $like " in
            *" ubuntu "*)
                case "$codename" in
                    trusty|xenial|bionic|focal) old="${pretty:-$id} (based on Ubuntu ${codename})" ;;
                esac
                ;;
            *)
                _rc_yellow "[WARN] ${pretty:-This Linux} is not Ubuntu. setup.sh uses apt and the deadsnakes PPA (Ubuntu only) and may fail; Ubuntu 22.04 or newer is supported."
                return 0
                ;;
        esac
    fi
    if [ -z "$old" ]; then
        echo "[OK] ${pretty:-Ubuntu ${ver}}"
        # Where apt can install python3.9 from the deadsnakes PPA (Ubuntu 22.04, 24.04) nothing
        # more is printed. Otherwise say where Python 3.9 will come from, or stop now, before
        # anything is downloaded, if it cannot come from anywhere (RC27-102).
        [ "$(rc_python39_source)" = uv ] || return 0
        if py=$(rc_find_python39); then
            echo "[OK] Python 3.9: apt cannot install python3.9 from the deadsnakes PPA on this system;"
            echo "     setup will use the Python 3.9 already installed: ${py}"
            return 0
        fi
        if [ -n "$(_rc_uv_path)" ] || _rc_url_ok "$RC_UV_INSTALL_URL"; then
            echo "[OK] Python 3.9: apt cannot install python3.9 from the deadsnakes PPA on this system;"
            echo "     setup will install Python 3.9 with uv into your home folder (~/.local), as on macOS."
            return 0
        fi
        _rc_red "[STOP] Python 3.9 cannot be installed on ${pretty:-Ubuntu ${ver}}."
        echo "       apt cannot install python3.9 from the deadsnakes PPA on this system, and uv (the"
        echo "       other way setup.sh installs Python 3.9) cannot be downloaded from"
        echo "       ${RC_UV_INSTALL_URL}"
        echo "       Alternatives:"
        echo "         - Check the internet connection (or proxy settings), then run setup.sh again."
        echo "         - Windows: install Ubuntu 22.04 for WSL (PowerShell: wsl --install -d Ubuntu-22.04)"
        echo "           and run setup.sh there."
        echo "         - Ask course staff about the modern-python version of this installer, which"
        echo "           installs a newer Python with uv."
        return 1
    fi
    if command -v python3.9 >/dev/null 2>&1; then
        _rc_yellow "[WARN] ${old} is older than Ubuntu 22.04, which RACECAR Neo supports. python3.9 is already installed, so setup will try to continue."
        return 0
    fi
    _rc_red "[STOP] ${old} is too old for RACECAR Neo."
    echo "       setup.sh installs Python 3.9 from the deadsnakes PPA, which only builds for"
    echo "       Ubuntu 22.04 and newer, so the install would fail half-way."
    echo "       Alternatives:"
    echo "         - Windows: install Ubuntu 22.04 for WSL (PowerShell: wsl --install -d Ubuntu-22.04)"
    echo "           and run setup.sh there."
    echo "         - Ubuntu: upgrade to 22.04 or newer (sudo do-release-upgrade), or use a computer"
    echo "           that has it."
    echo "         - Ask course staff if neither is possible."
    return 1
}

# rc_preflight_macos: macOS 12+ (RacecarSim v2.9.1+ needs it; the autograders need v2.9.4+).
rc_preflight_macos() {
    local v major
    v=$(sw_vers -productVersion 2>/dev/null)
    major=${v%%.*}
    case "$major" in
        ''|*[!0-9]*) _rc_yellow "[WARN] Could not read the macOS version (sw_vers)."; return 0 ;;
    esac
    if [ "$major" -ge 12 ]; then
        echo "[OK] macOS ${v}"
        return 0
    fi
    _rc_red "[STOP] macOS ${v} is too old for the current RACECAR simulator."
    echo "       RacecarSim v2.9.1 and later need macOS 12 (Monterey) or newer, and the 2026-27"
    echo "       autograders only accept RacecarSim v2.9.4 or later."
    echo "       Alternatives: update macOS (Apple menu > System Settings > Software Update) if your"
    echo "       Mac supports macOS 12+, or use a Windows 10/11 (WSL 2) or Ubuntu 22.04 or newer"
    echo "       computer (a school or library computer works), and contact course staff now,"
    echo "       before the lab deadlines."
    return 1
}

# rc_preflight_os: run the checks for the computer setup.sh is running on.
rc_preflight_os() {
    local rc=0
    case "$(uname -s 2>/dev/null)" in
        Darwin) rc_preflight_macos || rc=1 ;;
        Linux)  rc_preflight_linux || rc=1 ;;
        *)      _rc_yellow "[WARN] Unrecognised operating system '$(uname -s 2>/dev/null)'." ;;
    esac
    if [ "$rc" -ne 0 ] && [ "${RACECAR_IGNORE_PREFLIGHT:-0}" = 1 ]; then
        _rc_yellow "[WARN] RACECAR_IGNORE_PREFLIGHT=1: continuing anyway."
        rc=0
    fi
    return $rc
}

# rc_free_mb <path>: free space (MB) on the filesystem holding <path> (or its nearest parent).
rc_free_mb() {
    local p="$1"
    while [ -n "$p" ] && [ ! -e "$p" ]; do p=$(dirname "$p"); done
    df -Pk "${p:-/}" 2>/dev/null | awk 'NR==2 { printf "%d\n", $4 / 1024 }'
}

# rc_preflight_disk <path> <needed MB> <what>: stop when the disk is too full.
rc_preflight_disk() {
    local free
    free=$(rc_free_mb "$1")
    case "$free" in
        ''|*[!0-9]*) _rc_yellow "[WARN] Could not check free disk space for $1."; return 0 ;;
    esac
    if [ "$free" -ge "$2" ]; then
        echo "[OK] Free disk space for $3: ${free} MB"
        return 0
    fi
    _rc_red "[STOP] Not enough free disk space for $3: ${free} MB free, about $2 MB needed."
    echo "       Free some space on the drive that holds $1, then run setup.sh again."
    [ "${RACECAR_IGNORE_PREFLIGHT:-0}" = 1 ] && { _rc_yellow "[WARN] RACECAR_IGNORE_PREFLIGHT=1: continuing anyway."; return 0; }
    return 1
}

# ----------------------------------------------------------------------------
# WSL 1 fallback (RC27-01). WSL 2 is required; for students who must stay on WSL 1 this writes
# the documented fallback into .config: RACECAR_SIM_IP=127.0.0.1 (WSL 1 shares localhost with
# Windows) and, only if an X server (XLaunch/Xming, display 42) answers, DISPLAY=localhost:42.0.
# Lines are tagged so they can be found and rewritten.
# ----------------------------------------------------------------------------
RC_WSL1_TAG='# RACECAR_WSL1_FALLBACK'

# rc_xserver_answers [display]: true when an X server accepts TCP connections on
# 127.0.0.1:(6000 + display).
rc_xserver_answers() {
    local port=$((6000 + ${1:-42}))
    if command -v timeout >/dev/null 2>&1; then
        timeout 3 bash -c "exec 3<>/dev/tcp/127.0.0.1/${port}" 2>/dev/null
    else
        bash -c "exec 3<>/dev/tcp/127.0.0.1/${port}" 2>/dev/null
    fi
}

# rc_write_wsl1_fallback <config file>: (re)write the WSL 1 fallback lines. Prints what it did.
rc_write_wsl1_fallback() {
    local cfg="$1"
    [ -f "$cfg" ] || return 1
    _rc_filter_file "$cfg" "/${RC_WSL1_TAG}\$/d"
    printf 'export RACECAR_SIM_IP=127.0.0.1 %s\n' "$RC_WSL1_TAG" >> "$cfg"
    echo "WSL 1 fallback: wrote RACECAR_SIM_IP=127.0.0.1 to .config (WSL 1 shares localhost with Windows)."
    if grep -q '^[[:space:]]*export DISPLAY=' "$cfg"; then
        echo "WSL 1 fallback: keeping the DISPLAY line already in .config."
    elif rc_xserver_answers 42; then
        printf 'export DISPLAY=localhost:42.0 %s\n' "$RC_WSL1_TAG" >> "$cfg"
        echo "WSL 1 fallback: an X server answers on display 42: wrote DISPLAY=localhost:42.0 to .config."
    else
        _rc_yellow "WSL 1 fallback: no X server answers on display 42, so camera windows cannot open."
        echo "  Best: convert to WSL 2 (see above). Otherwise start XLaunch (Display number 42,"
        echo "  'Multiple windows', 'Start no client', tick 'Disable access control'), then run:"
        echo "      echo 'export DISPLAY=localhost:42.0' >> ~/.bashrc"
    fi
}

# ----------------------------------------------------------------------------
# Windows user folder seen from WSL (RC27-58).
# ----------------------------------------------------------------------------

_rc_win_profile_hint() {
    echo "Tell the installer where your Windows user folder is, then run the same command again:"
    # shellcheck disable=SC2016  # printed for the student to type, not expanded here
    printf '    export RACECAR_WIN_PROFILE='"'"'C:\\Users\\<your Windows user folder>'"'"'\n'
}

# rc_win_profile_wsl: print the Windows user folder (%USERPROFILE%) as a WSL path, for example
# /mnt/c/Users/you. If it cannot be found, print why (naming the RACECAR_WIN_PROFILE override)
# and return 1. Order: RACECAR_WIN_PROFILE (C:\Users\you or a WSL path), then PowerShell with
# UTF-8 output, then cmd.exe only if PowerShell gives no answer and cmd.exe's answer is plain
# ASCII. cmd.exe prints in the console code page (737 on Greek Windows, also after
# 'chcp 65001'), so a non-ASCII user name reaches wslpath as a folder that does not exist.
# Both run from /tmp: Windows programs complain when started in a \\wsl.localhost folder.
rc_win_profile_wsl() {
    local win="" wsl bom
    bom=$(printf '\357\273\277')
    if [ -n "${RACECAR_WIN_PROFILE:-}" ]; then
        win="$RACECAR_WIN_PROFILE"
    else
        if command -v powershell.exe >/dev/null 2>&1; then
            # shellcheck disable=SC2016  # $env:USERPROFILE is PowerShell, not bash
            win=$(cd /tmp && powershell.exe -NoLogo -NoProfile -NonInteractive -Command \
                '[Console]::OutputEncoding = [Text.Encoding]::UTF8; $env:USERPROFILE' 2>/dev/null \
                | tr -d '\r' | tail -n1)
            win=${win#"$bom"}
        fi
        if [ -z "$win" ]; then
            win=$(cd /tmp && cmd.exe /c "echo %USERPROFILE%" 2>/dev/null | tr -d '\r' | tail -n1)
            if [ -n "$(printf '%s' "$win" | LC_ALL=C tr -d ' -~')" ]; then
                echo "Your Windows user folder name has non-ASCII letters, and PowerShell did not answer."
                echo "cmd.exe's answer is in the Windows console code page, which WSL cannot read."
                _rc_win_profile_hint
                return 1
            fi
        fi
    fi
    if [ -z "$win" ] || [ "$win" = "%USERPROFILE%" ]; then
        echo "Could not detect your Windows user folder: WSL could not run powershell.exe or cmd.exe."
        _rc_win_profile_hint
        return 1
    fi
    case "$win" in
        /*) wsl="$win" ;;
        *)  wsl=$(wslpath -u "$win" 2>/dev/null) ;;
    esac
    if [ -z "$wsl" ] || [ ! -d "$wsl" ]; then
        printf 'Windows profile path not accessible from WSL: %s\n' "$win"
        _rc_win_profile_hint
        return 1
    fi
    printf '%s\n' "$wsl"
}

# ----------------------------------------------------------------------------
# Python 3.9 on macOS (RC27-02). Homebrew disabled python@3.9 on 2026-10-15, so it can no
# longer be installed with brew. Order: RACECAR_PYTHON39, an existing python3.9, uv (installed
# into ~/.local/bin by its official installer), then the python.org universal2 package.
# RACECAR_PYTHON_PROVIDER=uv|pkg forces one installer (used by CI).
# ----------------------------------------------------------------------------

# _rc_is_python39 <path>: a runnable Python 3.9 that can create a venv with pip.
_rc_is_python39() {
    [ -n "$1" ] && [ -x "$1" ] || return 1
    "$1" -c 'import sys, venv, ensurepip; sys.exit(sys.version_info[:2] != (3, 9))' >/dev/null 2>&1
}

# rc_find_python39: print an existing Python 3.9 interpreter, or fail.
rc_find_python39() {
    local c brew_prefix=""
    command -v brew >/dev/null 2>&1 && brew_prefix=$(brew --prefix 2>/dev/null)
    for c in "${RACECAR_PYTHON39:-}" \
             "$(command -v python3.9 2>/dev/null)" \
             /Library/Frameworks/Python.framework/Versions/3.9/bin/python3.9 \
             "${brew_prefix:-/opt/homebrew}/opt/python@3.9/bin/python3.9" \
             /usr/local/opt/python@3.9/bin/python3.9; do
        if _rc_is_python39 "$c"; then
            printf '%s\n' "$c"
            return 0
        fi
    done
    return 1
}

# python.org signs its macOS installers with its release manager's Developer ID Installer
# certificate, issued by Apple's Developer ID Certification Authority. For 3.9.13 that is Ned Deily
# (Apple team ID DJ3H93M7VJ), as macOS 15 reports it (pkgutil --check-signature and spctl, Nov 2026).
# Later python.org releases are signed by the Python Software Foundation (BMM5U3QVKW), so the signer
# is pinned together with the file.
RC_PY39_PKG_URL="https://www.python.org/ftp/python/3.9.13/python-3.9.13-macos11.pkg"
RC_PY39_PKG_CERT="Developer ID Installer: Ned Deily (DJ3H93M7VJ)"

# _rc_pkgutil_trusts_signer <output of pkgutil --check-signature>: the chain is exactly python.org's
# Developer ID Installer -> Developer ID Certification Authority -> Apple Root CA, and the status is
# either a valid Developer ID signature or a certificate that has expired since the package was
# signed with a trusted timestamp. Apple: a package with a trusted timestamp still installs after
# its certificate expires, because the certificate was valid when it was signed.
_rc_pkgutil_trusts_signer() {
    local status chain
    status=$(printf '%s\n' "$1" | sed -n 's/^[[:space:]]*Status:[[:space:]]*//p' | sed 's/[[:space:]]*$//' | head -n1)
    case "$status" in
        "signed by a developer certificate issued by Apple for distribution") ;;
        "signed by a certificate that has since expired")
            printf '%s\n' "$1" | grep -q '^[[:space:]]*Signed with a trusted timestamp on:' || return 1 ;;
        *) return 1 ;;
    esac
    # Certificate names are the numbered lines ("    1. Developer ID Installer: ...").
    chain=$(printf '%s\n' "$1" | sed -n 's/^[[:space:]]*[0-9][0-9]*\.[[:space:]][[:space:]]*//p' | sed 's/[[:space:]]*$//')
    [ "$chain" = "$(printf '%s\n' "$RC_PY39_PKG_CERT" "Developer ID Certification Authority" "Apple Root CA")" ]
}

# _rc_spctl_trusts_signer <output of spctl --assess --type install -vv> <its exit status>:
# Gatekeeper accepts the package as Developer ID software from python.org's signer.
_rc_spctl_trusts_signer() {
    [ "$2" = 0 ] || return 1
    printf '%s\n' "$1" | grep -q ': accepted$' || return 1
    printf '%s\n' "$1" | grep -qE '^source=(Notarized )?Developer ID$' || return 1
    printf '%s\n' "$1" | grep -qxF "origin=$RC_PY39_PKG_CERT"
}

# rc_check_python_org_pkg <pkg>: succeed only if the package is signed by python.org's release
# signer (RC_PY39_PKG_CERT) through Apple's Developer ID chain (pkgutil), or Gatekeeper (spctl)
# accepts it with that signer as its origin. Unsigned, self-signed, development-signed and other
# teams' packages, and expired signatures without a trusted timestamp, are refused, and pkgutil's
# and spctl's own output is printed (indented) so the reason is visible. Messages go to stderr.
rc_check_python_org_pkg() {
    local pkg="$1" pk sp sp_rc=0
    pk=$(pkgutil --check-signature "$pkg" 2>&1)
    if _rc_pkgutil_trusts_signer "$pk"; then
        echo "Package signature OK (pkgutil): $RC_PY39_PKG_CERT, Apple Developer ID chain." >&2
        return 0
    fi
    sp=$(spctl --assess --type install -vv "$pkg" 2>&1) || sp_rc=$?
    if _rc_spctl_trusts_signer "$sp" "$sp_rc"; then
        echo "Package signature OK (Gatekeeper): $RC_PY39_PKG_CERT." >&2
        return 0
    fi
    {
        echo "pkgutil --check-signature says:"
        printf '%s\n' "${pk:-(no output)}" | sed 's/^/    /'
        echo "spctl --assess --type install says (exit status $sp_rc):"
        printf '%s\n' "${sp:-(no output)}" | sed 's/^/    /'
    } >&2
    return 1
}

_rc_uv_path() {
    if command -v uv >/dev/null 2>&1; then
        command -v uv
    elif [ -x "$HOME/.local/bin/uv" ]; then
        echo "$HOME/.local/bin/uv"
    fi
}

# Astral's uv installer. Test hook: RACECAR_UV_INSTALL_URL.
RC_UV_INSTALL_URL="${RACECAR_UV_INSTALL_URL:-https://astral.sh/uv/install.sh}"

# rc_python39_uv: print the path of a Python 3.9 installed with uv into the home folder
# (~/.local/share/uv/python; no sudo, no Homebrew, no deadsnakes PPA). uv itself is installed into
# ~/.local/bin by its official installer when it is missing. Used on macOS (RC27-02) and on Ubuntu
# where apt cannot install python3.9 (RC27-102). Progress goes to stderr; only the path to stdout.
rc_python39_uv() {
    local uv py
    uv=$(_rc_uv_path)
    if [ -z "$uv" ]; then
        echo "Installing uv (Astral's Python installer) into ~/.local/bin..." >&2
        curl -LsSf "$RC_UV_INSTALL_URL" \
            | env UV_INSTALL_DIR="$HOME/.local/bin" UV_NO_MODIFY_PATH=1 INSTALLER_NO_MODIFY_PATH=1 sh >&2
        uv=$(_rc_uv_path)
    fi
    [ -n "$uv" ] || return 1
    echo "Installing Python 3.9 with uv..." >&2
    "$uv" python install 3.9 >&2 || return 1
    py=$("$uv" python find 3.9 2>/dev/null)
    _rc_is_python39 "$py" || return 1
    printf '%s\n' "$py"
}

# rc_provision_python39_mac: print the path of a Python 3.9 interpreter, installing one if
# needed. Progress goes to stderr; only the path goes to stdout.
rc_provision_python39_mac() {
    local provider="${RACECAR_PYTHON_PROVIDER:-auto}" py pkg
    if [ "$provider" = auto ] && py=$(rc_find_python39); then
        echo "Using the Python 3.9 already on this Mac: $py" >&2
        printf '%s\n' "$py"
        return 0
    fi

    if [ "$provider" = auto ] || [ "$provider" = uv ]; then
        if py=$(rc_python39_uv); then
            printf '%s\n' "$py"
            return 0
        fi
        [ "$provider" = uv ] && { echo "uv could not provide Python 3.9." >&2; return 1; }
        echo "uv could not provide Python 3.9; trying the python.org installer instead." >&2
    fi

    # python.org universal2 installer (Intel and Apple Silicon). Needs an administrator password.
    pkg="${TMPDIR:-/tmp}/racecar-python-3.9.13-macos11.pkg"
    echo "Downloading Python 3.9.13 from python.org..." >&2
    curl -fL --retry 3 -o "$pkg" "$RC_PY39_PKG_URL" >&2 || { rm -f "$pkg"; return 1; }
    if ! rc_check_python_org_pkg "$pkg"; then
        echo "The downloaded package is not signed by python.org's release signer ($RC_PY39_PKG_CERT); not installing it." >&2
        rm -f "$pkg"
        return 1
    fi
    echo "Installing Python 3.9.13 (you may be asked for your Mac password)..." >&2
    sudo installer -pkg "$pkg" -target / >&2 || { rm -f "$pkg"; return 1; }
    rm -f "$pkg"
    py=/Library/Frameworks/Python.framework/Versions/3.9/bin/python3.9
    _rc_is_python39 "$py" || return 1
    printf '%s\n' "$py"
}

# ----------------------------------------------------------------------------
# Python 3.9 on Ubuntu and WSL (RC27-102). setup.sh installs python3.9 from the deadsnakes PPA,
# which works on Ubuntu 22.04 and 24.04. On Ubuntu 26.04 on amd64, apt reads the PPA's amd64v3
# index, which has no python3.9 (only the amd64 index has it), and stops with "Package 'python3.9'
# has no installation candidate"; a release the PPA does not build for has no Release file at all.
# Where apt cannot install python3.9 from the PPA, setup.sh does not add the PPA and installs
# Python 3.9 with uv into the home folder instead, as on macOS.
# RACECAR_PYTHON_PROVIDER=apt|uv forces the choice (staff / CI). Test hook: RACECAR_DEADSNAKES_URL.
# ----------------------------------------------------------------------------
RC_DEADSNAKES_URL="${RACECAR_DEADSNAKES_URL:-https://ppa.launchpadcontent.net/deadsnakes/ppa/ubuntu}"

# _rc_apt_has_python39 [apt options...]: true when apt has a candidate for both python3.9 and
# python3.9-venv.
_rc_apt_has_python39() {
    local n
    n=$(apt-cache "$@" policy python3.9 python3.9-venv 2>/dev/null \
        | sed -n 's/^[[:space:]]*Candidate:[[:space:]]*//p' | grep -cv '^(none)')
    [ "$n" = 2 ]
}

# rc_python39_source: where setup.sh gets Python 3.9 on Ubuntu. Prints
#   apt      apt can install python3.9 from the deadsnakes PPA (Ubuntu 22.04, 24.04);
#   uv       apt cannot install it from the PPA on this system;
#   unknown  the PPA could not be reached (setup.sh tries the PPA, then uv).
# Changes nothing and needs no sudo: the PPA is read into a temporary apt state with this system's
# own apt and apt settings (architecture and its variants), and nothing is installed from it.
rc_python39_source() {
    local codename tmp out f src=unknown
    case "${RACECAR_PYTHON_PROVIDER:-}" in
        apt|uv) echo "$RACECAR_PYTHON_PROVIDER"; return 0 ;;
    esac
    command -v apt-get >/dev/null 2>&1 || { echo unknown; return 0; }
    if _rc_apt_has_python39; then
        echo apt                                    # installable already (e.g. the PPA was added)
        return 0
    fi
    codename=$(rc_os_release_field UBUNTU_CODENAME)
    [ -n "$codename" ] || codename=$(rc_os_release_field VERSION_CODENAME)
    [ -n "$codename" ] || { echo unknown; return 0; }
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/racecar-apt.XXXXXX") || { echo unknown; return 0; }
    mkdir -p "$tmp/lists/partial" "$tmp/cache/archives/partial" "$tmp/parts"
    # [trusted=yes]: only the package lists are read; nothing is ever installed from this state.
    printf 'deb [trusted=yes] %s %s main\n' "$RC_DEADSNAKES_URL" "$codename" > "$tmp/sources.list"
    cat > "$tmp/apt.conf" <<EOF
Dir::Etc::sourcelist "$tmp/sources.list";
Dir::Etc::sourceparts "$tmp/parts";
Dir::State::Lists "$tmp/lists";
Dir::Cache "$tmp/cache";
Debug::NoLocking "true";
Acquire::Languages "none";
#clear APT::Update::Pre-Invoke;
#clear APT::Update::Post-Invoke;
#clear APT::Update::Post-Invoke-Success;
EOF
    out=$(apt-get -c "$tmp/apt.conf" -q update 2>&1)
    if _rc_apt_has_python39 -c "$tmp/apt.conf"; then
        src=apt
    else
        for f in "$tmp"/lists/*_Packages*; do
            [ -e "$f" ] && src=uv                   # the PPA was read: no python3.9 for this system
            break
        done
        # No index at all for this release or architecture.
        printf '%s\n' "$out" | grep -q ' 404 ' && src=uv
    fi
    rm -rf "$tmp"
    echo "$src"
}

# _rc_url_ok <url>: true when the URL answers (curl, else python3). True when neither exists:
# setup.sh installs curl before it needs the network.
_rc_url_ok() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --max-time 20 -o /dev/null "$1" 2>/dev/null
    elif command -v python3 >/dev/null 2>&1; then
        python3 -c 'import sys, urllib.request; urllib.request.urlopen(sys.argv[1], timeout=20).read(1)' "$1" >/dev/null 2>&1
    fi
}

# rc_tkinter_hint <python>: silent success when <python> can import tkinter (RC27-104). Otherwise
# prints how to add it and returns 1. Ubuntu's deadsnakes Pythons get it from python3.X-tk; uv's
# (python-build-standalone) and python.org's macOS Pythons include it.
rc_tkinter_hint() {
    local py="$1" base ver
    (cd / && "$py" -c 'import tkinter') >/dev/null 2>&1 && return 0
    base=$("$py" -c 'import sys; print(sys.base_prefix)' 2>/dev/null)
    ver=$("$py" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null)
    if [ "$(uname -s 2>/dev/null)" = Linux ] && [ "$base" = /usr ]; then
        echo "install it with: sudo apt install python${ver:-3.9}-tk"
    else
        echo "the Python ${ver} in ${base:-racecar-venv} has no tkinter"
    fi
    return 1
}

# rc_provision_python39_ubuntu: print the path of a Python 3.9 for racecar-venv when apt cannot
# install python3.9: one already installed, else one from uv. Progress goes to stderr.
rc_provision_python39_ubuntu() {
    local py
    if py=$(rc_find_python39); then
        echo "Using the Python 3.9 already installed: $py" >&2
        printf '%s\n' "$py"
        return 0
    fi
    rc_python39_uv
}

# ----------------------------------------------------------------------------
# Curriculum menu (RC27-03): one line per option so nobody has to pick blindly. The choice
# decides which racecar-neo-<curriculum>-labs repository is cloned into racecar-student/labs.
# Descriptions come from the repositories (GitHub descriptions / README, Nov 2026).
# ----------------------------------------------------------------------------
rc_print_curricula() {
    echo "  oneshot   - demo and utility scripts (demo.py, test_core.py, HSV tuner) for short workshops"
    echo "              and accelerated courses"
    echo "  outreach  - introductory course labs, prerequisite and high-level robotics material"
    echo "              (racecar-neo-outreach-labs, updated Dec 2026; templates find the library folder themselves)"
    echo "  prereq    - BWSI Autonomous RACECAR prerequisite course labs (racecar-neo-prereq-labs,"
    echo "              last updated Mar 2025; templates still have the sys.path lines)"
    echo "  mites     - labs for the MITES Saturday Outreach courses"
    echo "  Choose the option your course's setup page names. Not sure? Ask your instructor first:"
    echo "  changing later means 'update.sh labs' (your labs are backed up, not merged)."
}

# ----------------------------------------------------------------------------
# How to start the simulator (RC27-15), printed at the end of setup.sh.
# rc_print_sim_start <platform> <neo_dir> [windows profile, e.g. C:\Users\you]
# ----------------------------------------------------------------------------
rc_print_sim_start() {
    local platform="$1" neo_dir="$2" win_profile="${3:-%USERPROFILE%}" build
    build=$(basename "$(find -L "${neo_dir}/RacecarNeo-Simulator" -maxdepth 1 -mindepth 1 -type d -name 'RacecarSim_*' 2>/dev/null | head -n1)")
    [ "$build" = "." ] && build=""
    echo "How to start the simulator:"
    echo "  racecar open_sim                  launches RacecarSim"
    case "$platform" in
        windows)
            local bs='\' exe=""
            [ -n "$build" ] && exe="${bs}${build}${bs}RacecarSim.exe"
            printf '  Windows folder: %s%sRacecarNeo-Simulator%s\n' "$win_profile" "$bs" "$exe"
            echo "                  (you can pin RacecarSim.exe from there; never start it from a"
            printf '                  %s%swsl.localhost path: Windows cannot load its DLLs from there)\n' "$bs" "$bs"
            ;;
        mac)
            printf '  Mac folder:     %s/RacecarNeo-Simulator%s\n' "$neo_dir" "${build:+/$build}"
            ;;
        *)
            printf '  Linux folder:   %s/RacecarNeo-Simulator%s\n' "$neo_dir" "${build:+/$build}"
            ;;
    esac
    echo "  Then run a program in it:  racecar cd && racecar sim demo.py"
}

# rc_strip_cr <file>: convert CRLF line endings to LF in place (what 'busybox dos2unix' did;
# busybox is not installed on Ubuntu 24.04 WSL images). Keeps the file's inode and mode.
rc_strip_cr() {
    local f="$1" tmp
    [ -f "$f" ] || return 0
    grep -q "$(printf '\r')" "$f" || return 0
    tmp="${f}.racecar-tmp.$$"
    # tr (not sed '\r'): BSD sed on macOS has no \r escape.
    tr -d '\r' < "$f" > "$tmp" && cat "$tmp" > "$f"
    rm -f "$tmp"
}
