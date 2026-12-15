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

# rc_write_if_changed <file>: write stdin to <file>, but only when the content differs (so a
# re-run of setup.sh changes nothing). Keeps an existing file's inode and permissions.
rc_write_if_changed() {
    local f="$1" tmp
    tmp="${f}.racecar-tmp.$$"
    cat > "$tmp" || { rm -f "$tmp"; return 1; }
    if [ -f "$f" ] && cmp -s "$tmp" "$f"; then
        rm -f "$tmp"
        return 0
    fi
    cat "$tmp" > "$f"
    rm -f "$tmp"
}

# rc_platform_label <windows|mac|linux>: Windows, Mac or Linux (as in RacecarSim_<label>_v...).
rc_platform_label() {
    case "$1" in
        windows) echo Windows ;;
        mac)     echo Mac ;;
        *)       echo Linux ;;
    esac
}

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
    printf '%s\n' "${racecar_dir}/library" | rc_write_if_changed "${site}/racecar_student.pth" || return 1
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
    rc_write_if_changed "${script_dir}/.local_bashrc.sh" << BASHEOF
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
    local rc="$1" neo_dir="$2" script_dir="$3" line
    line=$(printf 'source "%s/.local_bashrc.sh" # RACECAR_ALIASES' "$script_dir")
    [ -f "$rc" ] || touch "$rc" || return 1
    # Already wired by exactly this one line: leave the file alone.
    if [ "$(grep -c '# RACECAR_ALIASES$' "$rc")" = 1 ] && grep -qxF "$line" "$rc" \
       && ! grep -qF "source ${neo_dir}/racecar-venv/bin/activate" "$rc"; then
        return 0
    fi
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

# rc_detect_platform [neo_dir]: the simulator platform for --os auto: that of a simulator already
# installed in <neo_dir>, else this computer (WSL: windows, macOS: mac, otherwise linux).
rc_detect_platform() {
    local d
    for d in "${1:-/nonexistent}/RacecarNeo-Simulator"/RacecarSim_*; do
        case "${d##*/}" in
            RacecarSim_Windows_*) echo windows; return ;;
            RacecarSim_Mac_*)     echo mac; return ;;
            RacecarSim_Linux_*)   echo linux; return ;;
        esac
    done
    if [ "$(uname -s 2>/dev/null)" = Darwin ]; then
        echo mac
    elif [ "$(rc_wsl_version)" != 0 ]; then
        echo windows
    else
        echo linux
    fi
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

# rc_preflight_linux: Ubuntu 22.04+ (the releases RACECAR Neo supports; 20.04's standard support
# ended in 2025). WSL1 is reported (not a stop: see rc_wsl1_message).
rc_preflight_linux() {
    local id ver like codename pretty old=""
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
                _rc_yellow "[WARN] ${pretty:-This Linux} is not Ubuntu. setup.sh uses apt for system libraries and may fail; Ubuntu 22.04 or newer is supported."
                return 0
                ;;
        esac
    fi
    if [ -z "$old" ]; then
        echo "[OK] ${pretty:-Ubuntu ${ver}}"
        return 0
    fi
    _rc_red "[STOP] ${old} is too old for RACECAR Neo."
    echo "       RACECAR Neo supports Ubuntu 22.04 and newer; older releases no longer get"
    echo "       updates and are not tested."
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
# Python for racecar-venv, from uv on every platform (Linux, WSL, macOS). uv and the Pythons it
# installs live in the home folder (~/.local/bin/uv, ~/.local/share/uv/python): no sudo, no
# deadsnakes PPA, no Homebrew (whose python@3.9 is disabled since 2026-10-15).
#   RACECAR_PYTHON=X.Y        Python version for a new racecar-venv (same as setup.sh --python X.Y)
#   RACECAR_PYTHON_BIN=<path> use this interpreter instead of one from uv (it must be version X.Y)
#   RACECAR_UV=<path>         use this uv
# The supported Pythons are those with a tested lock file, constraints/py3.X.txt (generated by
# tools/compile_constraints.sh); the newest one is the default for a new racecar-venv.
# ----------------------------------------------------------------------------
RC_UV_VERSION="0.13.9"   # installed into ~/.local/bin when no usable uv is found
RC_UV_MIN="0.5.0"

# rc_is_python_version <X.Y>: true for a well-formed 3.<minor> version.
rc_is_python_version() {
    case "$1" in
        3.[0-9]|3.[1-9][0-9]) return 0 ;;
    esac
    return 1
}

# rc_supported_pythons <script_dir>: the Pythons with a lock file, oldest first, one per line.
rc_supported_pythons() {
    local f v
    for f in "$1"/constraints/py3.*.txt; do
        [ -f "$f" ] || continue
        v=${f##*/py}
        printf '%s\n' "${v%.txt}"
    done | sort -t. -k1,1n -k2,2n
}

# rc_python_is_legacy <script_dir> <X.Y>: true when the lock file marks X.Y as legacy (an
# existing racecar-venv on it keeps its packages; only missing ones are added).
rc_python_is_legacy() {
    grep -q '^# racecar: legacy' "$1/constraints/py$2.txt" 2>/dev/null
}

# rc_default_python <script_dir>: print the Python new installs get: the one whose lock file is
# marked "# racecar: default" (3.12, the system Python of Ubuntu 24.04), else the newest supported.
rc_default_python() {
    local f v
    for f in "$1"/constraints/py3.*.txt; do
        [ -f "$f" ] || continue
        if grep -q '^# racecar: default' "$f" 2>/dev/null; then
            v=${f##*/py}
            printf '%s\n' "${v%.txt}"
            return 0
        fi
    done
    rc_supported_pythons "$1" | tail -n1
}

# rc_resolve_python <script_dir> [X.Y]: print the Python version for a new racecar-venv: the
# argument, else RACECAR_PYTHON, else the default one (rc_default_python). Fails, with a message on
# stderr, for a malformed or untested version.
rc_resolve_python() {
    local sd="$1" want="${2:-${RACECAR_PYTHON:-}}" list def
    list=$(rc_supported_pythons "$sd")
    def=$(rc_default_python "$sd")
    if [ -z "$want" ] || [ "$want" = default ]; then
        want="$def"
    fi
    if [ -z "$want" ]; then
        echo "No constraints/py3.X.txt in ${sd}: download the installer again." >&2
        return 1
    fi
    if ! rc_is_python_version "$want"; then
        echo "'${want}' is not a Python version: use 3.<minor>, for example ${def}." >&2
        return 1
    fi
    if ! printf '%s\n' "$list" | grep -qx "$want"; then
        echo "Python ${want} is not tested with RACECAR Neo. Choose one of: $(printf '%s ' $list)(default ${def})." >&2
        return 1
    fi
    printf '%s\n' "$want"
}

# _rc_is_python <path> <X.Y>: a runnable Python X.Y that can create a venv with pip.
_rc_is_python() {
    [ -n "$1" ] && [ -x "$1" ] || return 1
    "$1" -c 'import sys, venv, ensurepip; sys.exit("%d.%d" % sys.version_info[:2] != sys.argv[1])' "$2" >/dev/null 2>&1
}

# rc_python_version <python>: prints X.Y.
rc_python_version() {
    "$1" -c 'import sys; print("%d.%d" % sys.version_info[:2])' 2>/dev/null
}

# rc_venv_python <neo_dir>: prints racecar-venv's interpreter, or fails.
rc_venv_python() {
    local p="$1/racecar-venv/bin/python3"
    [ -x "$p" ] || p="$1/racecar-venv/bin/python"
    [ -x "$p" ] || return 1
    printf '%s\n' "$p"
}

_rc_uv_ok() {
    local v
    [ -n "$1" ] && [ -x "$1" ] || return 1
    v=$("$1" --version 2>/dev/null | awk '{ print $2 }')
    [ -n "$v" ] && rc_version_ge "$v" "$RC_UV_MIN"
}

# rc_find_uv: print a usable uv (>= RC_UV_MIN) that is already installed, or fail.
rc_find_uv() {
    local c
    for c in "${RACECAR_UV:-}" "$HOME/.local/bin/uv" "$(command -v uv 2>/dev/null)"; do
        if _rc_uv_ok "$c"; then
            printf '%s\n' "$c"
            return 0
        fi
    done
    return 1
}

# rc_ensure_uv: print a usable uv, installing uv RC_UV_VERSION into ~/.local/bin with Astral's
# official installer when there is none. The installer does not edit shell startup files.
# Progress goes to stderr; only the path goes to stdout.
rc_ensure_uv() {
    local uv
    if uv=$(rc_find_uv); then
        printf '%s\n' "$uv"
        return 0
    fi
    if ! command -v curl >/dev/null 2>&1; then
        echo "curl is needed to download uv (Ubuntu: sudo apt-get install curl)." >&2
        return 1
    fi
    echo "Installing uv ${RC_UV_VERSION} (Astral's Python installer) into ~/.local/bin..." >&2
    curl -LsSf "https://astral.sh/uv/${RC_UV_VERSION}/install.sh" \
        | env UV_INSTALL_DIR="$HOME/.local/bin" UV_NO_MODIFY_PATH=1 INSTALLER_NO_MODIFY_PATH=1 sh >&2
    if _rc_uv_ok "$HOME/.local/bin/uv"; then
        printf '%s\n' "$HOME/.local/bin/uv"
        return 0
    fi
    echo "Could not install uv from https://astral.sh/uv/${RC_UV_VERSION}/install.sh." >&2
    return 1
}

# rc_system_python <X.Y>: print the operating system's own Python X.Y when it can serve racecar-venv:
# Ubuntu/Debian ship it as /usr/bin/pythonX.Y (Ubuntu 24.04: python3.12), and the pythonX.Y-venv
# and pythonX.Y-tk packages (venv/pip and tkinter) are installed with apt when missing. The OS then
# keeps the interpreter patched with its security updates, and an apt upgrade never changes X.Y.
# Fails (prints nothing) when the OS has no Python X.Y, when apt cannot add the two packages, or
# when RACECAR_PYTHON_SOURCE=uv; the caller then uses uv. Progress goes to stderr.
rc_system_python() {
    local want="$1" dir="${RC_SYSTEM_PYTHON_DIR:-/usr/bin}" py p missing="" sudo=""
    [ "${RACECAR_PYTHON_SOURCE:-auto}" = uv ] && return 1
    [ "$(uname -s 2>/dev/null)" = Linux ] || return 1
    command -v dpkg-query >/dev/null 2>&1 && command -v apt-get >/dev/null 2>&1 || return 1
    py="$dir/python$want"
    [ -x "$py" ] || return 1
    for p in "python${want}-venv" "python${want}-tk"; do
        dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed' || missing="${missing}${missing:+ }${p}"
    done
    if [ -n "$missing" ]; then
        [ "$(id -u)" -eq 0 ] || sudo=sudo
        echo "Installing ${missing} for the system Python ${want} (with apt)..." >&2
        # shellcheck disable=SC2086  # word splitting of the package list is intended
        if ! $sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -q $missing >&2; then
            echo "Could not install ${missing}; using a Python ${want} from uv instead." >&2
            return 1
        fi
    fi
    if _rc_is_python "$py" "$want" && "$py" -c 'import tkinter' >/dev/null 2>&1; then
        echo "Using the system Python ${want} (${py}); Ubuntu's updates keep it patched." >&2
        printf '%s\n' "$py"
        return 0
    fi
    echo "The system Python ${want} cannot create a venv with tkinter; using one from uv instead." >&2
    return 1
}

# rc_provision_python <X.Y>: print the path of a Python X.Y interpreter: RACECAR_PYTHON_BIN, else
# the system one where the OS ships X.Y (rc_system_python: Ubuntu 24.04 and 3.12), else one installed
# with uv (a no-op when uv already has it; uv-managed Pythons are never changed by apt or Homebrew).
# Progress goes to stderr.
rc_provision_python() {
    local want="$1" uv py
    if [ -n "${RACECAR_PYTHON_BIN:-}" ]; then
        if _rc_is_python "$RACECAR_PYTHON_BIN" "$want"; then
            echo "Using RACECAR_PYTHON_BIN=${RACECAR_PYTHON_BIN}" >&2
            printf '%s\n' "$RACECAR_PYTHON_BIN"
            return 0
        fi
        echo "RACECAR_PYTHON_BIN=${RACECAR_PYTHON_BIN} is not a working Python ${want}." >&2
        return 1
    fi
    if py=$(rc_system_python "$want"); then
        printf '%s\n' "$py"
        return 0
    fi
    uv=$(rc_ensure_uv) || return 1
    echo "Installing Python ${want} with uv (into your home folder; no password needed)..." >&2
    # UV_PYTHON_INSTALL_BIN=0: do not add python3.X commands to ~/.local/bin.
    UV_PYTHON_PREFERENCE=only-managed UV_PYTHON_INSTALL_BIN=0 "$uv" python install "$want" >&2 || return 1
    py=$(UV_PYTHON_PREFERENCE=only-managed "$uv" python find "$want" 2>/dev/null)
    if _rc_is_python "$py" "$want"; then
        printf '%s\n' "$py"
        return 0
    fi
    echo "uv installed Python ${want}, but it cannot be used (${py:-not found})." >&2
    return 1
}

# rc_install_requirements <neo_dir> <script_dir> [fresh]: install requirements.txt into
# racecar-venv, with uv when it is installed (fast), else with the venv's own pip. Packages are
# held to the tested versions in constraints/py<venv Python>.txt, except in an existing venv on a
# legacy Python (pass 'fresh' for a venv just created), where only missing packages are added and
# nothing already installed changes. On macOS the OpenCV pin is left out: OpenCV's newest macOS
# wheels need a newer macOS than some students have, and pip then picks the newest wheel that Mac
# accepts within requirements.txt's range.
rc_install_requirements() {
    local neo="$1" sd="$2" fresh="${3:-}" py ver cons="" uv rc
    py=$(rc_venv_python "$neo") || { echo "racecar-venv not found in ${neo}" >&2; return 1; }
    ver=$(rc_python_version "$py")
    if [ ! -f "${sd}/constraints/py${ver}.txt" ]; then
        echo "No tested versions for Python ${ver} (constraints/py${ver}.txt): installing the newest allowed." >&2
    elif [ "$fresh" = fresh ] || ! rc_python_is_legacy "$sd" "$ver"; then
        cons="${sd}/constraints/py${ver}.txt"
        if [ "$(uname -s 2>/dev/null)" = Darwin ]; then
            cons=$(mktemp "${TMPDIR:-/tmp}/racecar-constraints.XXXXXX") || return 1
            grep -v '^opencv-python==' "${sd}/constraints/py${ver}.txt" > "$cons"
        fi
    fi
    set -- -r "${sd}/requirements.txt"
    [ -n "$cons" ] && set -- "$@" -c "$cons"
    if uv=$(rc_find_uv); then
        "$uv" pip install --python "$py" "$@"
    else
        "$py" -m pip install "$@"
    fi
    rc=$?
    case "$cons" in "${sd}"/*|"") ;; *) rm -f "$cons" ;; esac
    return $rc
}

# ----------------------------------------------------------------------------
# System libraries (Ubuntu / WSL). OpenCV needs libsm6/libxext6, ffmpeg is used for videos, and
# curl downloads uv. Only missing packages are installed, so a re-run needs no sudo.
# ----------------------------------------------------------------------------
RC_APT_PACKAGES="curl ca-certificates ffmpeg libsm6 libxext6"

# rc_apt_missing: print the missing packages of RC_APT_PACKAGES (space separated).
rc_apt_missing() {
    local p missing=""
    command -v dpkg-query >/dev/null 2>&1 || return 0
    for p in $RC_APT_PACKAGES; do
        dpkg-query -W -f='${Status}' "$p" 2>/dev/null | grep -q 'install ok installed' || missing="${missing}${missing:+ }${p}"
    done
    printf '%s' "$missing"
}

# rc_install_system_packages: install the missing ones with apt-get (through sudo unless root).
rc_install_system_packages() {
    local missing sudo=""
    missing=$(rc_apt_missing)
    if [ -z "$missing" ]; then
        echo "System packages already installed: ${RC_APT_PACKAGES}"
        return 0
    fi
    [ "$(id -u)" -eq 0 ] || sudo=sudo
    echo "Installing system packages: ${missing}"
    # A failing 'apt-get update' (one broken third-party source) must not stop the install.
    $sudo env DEBIAN_FRONTEND=noninteractive apt-get update -q
    # shellcheck disable=SC2086  # word splitting of the package list is intended
    $sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y -q $missing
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
    echo "              (racecar-neo-outreach-labs, updated Oct 2026; templates have no sys.path lines)"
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
