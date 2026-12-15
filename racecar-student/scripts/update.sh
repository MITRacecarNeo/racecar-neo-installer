#!/usr/bin/env bash

# update.sh
# one update file to rule them all
# assists with updating labs, libraries, and simulator
#
# Interactive:      bash update.sh
# Non-interactive:  bash update.sh all                    (scripts + simulator + library; never labs)
#                   bash update.sh sim --os windows       (windows | mac | linux)
#                   bash update.sh library
#                   bash update.sh labs --curriculum prereq   (your old labs are backed up first)
#                   bash update.sh scripts
#                   bash update.sh python [--python X.Y]  (racecar-venv on another Python; labs kept)
# Options:          --os <windows|mac|linux>  --curriculum <oneshot|outreach|prereq|mites>
#                   --python X.Y (with 'all' or 'python': move racecar-venv to that Python;
#                                 default for 'python': 3.12)
#                   --no-self-update (do not refresh the installer scripts first)
#
# Every update except 'scripts' first refreshes the installer scripts (this file included) and
# then re-runs the new update.sh, so an old installer never runs an old update procedure.

# Marks this update.sh as understanding the arguments above; the self-update only re-runs a
# new update.sh that has it, and never installs scripts with a lower number (RC27-57).
UPDATE_PROTOCOL=3

# Github locations of simulator, library, and curriculum (labs)
SIM_URL="https://github.com/MITRacecarNeo/RacecarNeo-Simulator.git"
LIB_URL="https://github.com/MITRacecarNeo/racecar-neo-library.git"
CURR_URL="https://github.com/MITRacecarNeo/racecar-neo-"
INSTALLER_URL="https://github.com/MITRacecarNeo/racecar-neo-installer.git"

# Get the full path of the current script
SCRIPT_PATH=$(readlink -f "$0" 2>/dev/null || echo "$(cd "$(dirname "$0")" || exit; pwd)/$(basename "$0")")

# Extract the directory from the full path
SCRIPT_DIR=$(dirname "$SCRIPT_PATH")

# Extract the racecar-student directory
RACECAR_DIR=$(dirname "$SCRIPT_DIR")

# Extract the racecar-neo-installer directory
NEO_DIR=$(dirname "$RACECAR_DIR")

usage() {
    sed -n '7,20p' "$SCRIPT_PATH" | sed 's/^# \{0,1\}//'
}

# ============================================================================
# Arguments
# ============================================================================
ACTION=""
PLATFORM=""
CURRICULUM=""
PYTHON_ARG=""
SELF_UPDATE=1
ORIG_ARGS=("$@")
while [ $# -gt 0 ]; do
    case "$1" in
        all|labs|library|sim|scripts|python) ACTION="$1" ;;
        --python)                     PYTHON_ARG="${2:-}"; shift ;;
        --python=*)                   PYTHON_ARG="${1#*=}" ;;
        --os|--platform)              PLATFORM="${2:-}"; shift ;;
        --os=*|--platform=*)          PLATFORM="${1#*=}" ;;
        --curriculum)                 CURRICULUM="${2:-}"; shift ;;
        --curriculum=*)               CURRICULUM="${1#*=}" ;;
        --no-self-update)             SELF_UPDATE=0 ;;
        -h|--help)                    usage; exit 0 ;;
        *) echo "update.sh: unknown argument '$1'"; usage; exit 2 ;;
    esac
    shift
done
case "$PLATFORM" in
    ""|windows|mac|linux) ;;
    *) echo "update.sh: --os must be windows, mac or linux (got '$PLATFORM')"; exit 2 ;;
esac
case "$CURRICULUM" in
    ""|oneshot|outreach|prereq|mites) ;;
    *) echo "update.sh: --curriculum must be oneshot, outreach, prereq or mites (got '$CURRICULUM')"; exit 2 ;;
esac
if [ -n "$PYTHON_ARG" ] && [ -n "$ACTION" ] && [ "$ACTION" != all ] && [ "$ACTION" != python ]; then
    echo "update.sh: --python goes with 'all' or 'python' (got '$ACTION')"; exit 2
fi
# Choices made on the command line are never asked again.
ACTION_FROM_ARGS=false
[ -n "$ACTION" ] && ACTION_FROM_ARGS=true

# ============================================================================
# Logging setup
# ============================================================================
LOG_DIR="${SCRIPT_DIR}/.logs"
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_DIR}/update_$(date '+%Y-%m-%d_%H-%M-%S').log"

# Log a message to both the console and the log file
log() {
    local msg
    msg="[$(date '+%Y-%m-%d %H:%M:%S')] $1"
    echo "$msg" >> "$LOG_FILE"
    echo "$1"
}

# Log a message to the log file only (for verbose/debug output)
log_silent() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$LOG_FILE"
}

# Run a command, logging its output to the log file while showing it on screen
run_cmd() {
    log_silent "RUNNING: $*"
    "$@" 2>&1 | tee -a "$LOG_FILE"
    local exit_code=${PIPESTATUS[0]}
    if [ "$exit_code" -ne 0 ]; then
        log_silent "WARNING: Command exited with code $exit_code: $*"
    fi
    return "$exit_code"
}

# Print an error in red, log it, and stop.
abort() {
    log ""
    printf '\033[1;31m[ERROR] %s\033[0m\n' "$1"
    log_silent "[ERROR] $1"
    log_silent "========== UPDATE LOG END (ABORTED) =========="
    exit 1
}

# Capture start time for duration calculation
UPDATE_START_TIME=$(date +%s)

# Log system info for debugging
log_silent "========== UPDATE LOG START =========="
log_silent "Date: $(date)"
log_silent "User: $(whoami)"
log_silent "Home: $HOME"
log_silent "Shell: $SHELL"
log_silent "Kernel: $(uname -a)"
log_silent "Arguments: ${ORIG_ARGS[*]}"
log_silent "Re-run after self-update: ${RACECAR_UPDATE_REEXEC:-0}"
log_silent "SCRIPT_DIR: $SCRIPT_DIR"
log_silent "RACECAR_DIR: $RACECAR_DIR"
log_silent "NEO_DIR: $NEO_DIR"
log_silent "======================================"

log 'Welcome to the RACECAR Neo command-line updating tool.'
log "Update log: $LOG_FILE"

# Helpers for the menus below (sourced again after the self-update).
if [ -f "${SCRIPT_DIR}/installer_common.sh" ]; then
    # shellcheck source=installer_common.sh
    . "${SCRIPT_DIR}/installer_common.sh"
fi

# ============================================================================
# What to update
# ============================================================================
if [ -z "$ACTION" ]; then
    log '[1/3] Select what you would like to update: [labs, library, sim, scripts, all]'
    echo "  labs     replace your labs with a fresh copy (your current labs are backed up first)"
    echo "  library  update the RACECAR library and its Python packages"
    echo "  sim      update the simulator"
    echo "  scripts  update the installer scripts and the racecar tool"
    echo "  all      scripts + sim + library, the usual upgrade (never touches labs)"
    echo "  python   move racecar-venv to the default Python, 3.12 (labs are kept)"
    select ACTION in labs library sim scripts all python
    do
        case $ACTION in
            labs|library|sim|scripts|all|python)
                break
                ;;
            *)
                echo "Invalid option. Please try again."
                ;;
        esac
    done
    [ -n "$ACTION" ] || abort "Nothing was selected. Run update.sh again and choose a number."
fi
log_silent "Folder selected: $ACTION"
log "Update '$ACTION' selected. Continuing..."

# Kept for the summary and the older log format.
FOLDER="$ACTION"

# Simulator platform: --os, else the platform of the simulator already installed, else this
# computer (WSL -> windows). Asked in the menu only when update.sh itself was run with no arguments.
detect_platform() {
    local d
    for d in "${NEO_DIR}/RacecarNeo-Simulator"/RacecarSim_*; do
        case "$(basename "$d")" in
            RacecarSim_Windows_*) echo windows; return ;;
            RacecarSim_Mac_*)     echo mac; return ;;
            RacecarSim_Linux_*)   echo linux; return ;;
        esac
    done
    if grep -qi microsoft /proc/version 2>/dev/null; then
        echo windows
    elif [ "$(uname)" = Darwin ]; then
        echo mac
    else
        echo linux
    fi
}

if { [ "$ACTION" = sim ] || [ "$ACTION" = all ]; } && [ -z "$PLATFORM" ]; then
    DETECTED_PLATFORM=$(detect_platform)
    if $ACTION_FROM_ARGS; then
        PLATFORM="$DETECTED_PLATFORM"
        log "Simulator platform: ${PLATFORM} (detected; pass --os windows|mac|linux to change it)"
    else
        log "Select your operating system: [windows, mac, linux] (detected: ${DETECTED_PLATFORM})"
        select PLATFORM in windows mac linux
        do
            case $PLATFORM in
                windows|mac|linux) break ;;
                *) ;;
            esac
        done
        [ -n "$PLATFORM" ] || abort "No operating system was selected."
    fi
fi
[ -n "$PLATFORM" ] && log_silent "Platform selected: $PLATFORM"

if [ "$ACTION" = labs ] && [ -z "$CURRICULUM" ]; then
    log 'Select your course curriculum: [oneshot, outreach, prereq, mites]'
    type rc_print_curricula >/dev/null 2>&1 && rc_print_curricula
    select CURRICULUM in oneshot outreach prereq mites
    do
        case $CURRICULUM in
            oneshot|outreach|prereq|mites) break ;;
            *) ;;
        esac
    done
    [ -n "$CURRICULUM" ] || abort "No curriculum was selected."
fi
[ -n "$CURRICULUM" ] && log_silent "Curriculum selected: $CURRICULUM"

# ============================================================================
# Installer scripts
# ============================================================================
# Replace the installer-provided scripts with the latest ones. Local state (.config,
# .local_bashrc.sh, logs) is never touched.
# Returns 0 when updated, 2 when the downloaded scripts are older than these (nothing is
# changed: RC27-57), 1 on any other failure.
update_scripts() {
    local tmp new f theirs rc=1
    # Clone into a temp dir inside NEO_DIR (same filesystem), then move each file into place.
    # mv on the same filesystem is an atomic rename to a new inode, so this running script
    # (which bash reads incrementally) keeps reading its old copy safely.
    tmp=$(mktemp -d "${NEO_DIR}/.scripts-update.XXXXXX") || return 1
    log "Downloading the latest installer scripts..."
    if run_cmd git clone --depth 1 "${INSTALLER_URL}" "${tmp}/installer"; then
        new="${tmp}/installer/racecar-student/scripts"
        # Never downgrade: GitHub main can be older than the installed scripts (a student or
        # staff member running a newer branch). A missing marker means protocol 0.
        theirs=$(sed -n 's/^UPDATE_PROTOCOL=\([0-9][0-9]*\).*/\1/p' "${new}/update.sh" 2>/dev/null | head -n1)
        theirs=${theirs:-0}
        if [ -d "$new" ] && [ "$theirs" -lt "$UPDATE_PROTOCOL" ]; then
            log "The installer scripts on GitHub are older than yours (update protocol ${theirs} < ${UPDATE_PROTOCOL}); keeping yours."
            rm -rf "${tmp}"
            return 2
        fi
        if [ -d "$new" ]; then
            while IFS= read -r f; do
                f="${f#./}"
                case "$f" in
                    .config|.local_bashrc.sh|.logs/*) continue ;;  # never touch local state
                esac
                mkdir -p "$(dirname "${SCRIPT_DIR}/${f}")"
                mv -f "${new}/${f}" "${SCRIPT_DIR}/${f}"
                log_silent "  updated scripts/${f}"
            done < <(cd "$new" && find . -type f)
            # Match setup.sh: the racecar tool must have LF line endings.
            _strip_cr "${SCRIPT_DIR}/racecar_tool.sh"
            rc=0
        else
            log_silent "WARNING: Command exited with code 1: scripts folder missing from cloned installer"
            log "Error: scripts folder not found in the downloaded installer."
        fi
    fi
    rm -rf "${tmp}"
    return $rc
}

_strip_cr() {
    [ -f "$1" ] || return 0
    if grep -q $'\r' "$1" 2>/dev/null; then
        sed $'s/\r$//' "$1" > "$1.tmp.$$" && cat "$1.tmp.$$" > "$1"
        rm -f "$1.tmp.$$"
    fi
}

SCRIPTS_UPDATED=false
if [ "$ACTION" = scripts ]; then
    log '[2/3] Now updating the scripts folder...'
    log 'Only installer-provided scripts are replaced; your .config, .local_bashrc.sh, and logs are kept.'
    update_scripts && SCRIPTS_UPDATED=true
elif [ "$SELF_UPDATE" = 1 ] && [ "${RACECAR_UPDATE_REEXEC:-0}" != 1 ]; then
    # Refresh the scripts first, then hand over to the new update.sh (once: the re-run gets
    # RACECAR_UPDATE_REEXEC=1 and --no-self-update, so it can never loop).
    log '[2/3] Updating the installer scripts first (this file included)...'
    update_scripts
    UPDATE_SCRIPTS_RC=$?
    if [ "$UPDATE_SCRIPTS_RC" -eq 2 ]; then
        log_silent "Kept the installed scripts (newer than GitHub); continuing with this update.sh."
    elif [ "$UPDATE_SCRIPTS_RC" -eq 0 ]; then
        if grep -q '^UPDATE_PROTOCOL=' "${SCRIPT_DIR}/update.sh" 2>/dev/null; then
            REEXEC_ARGS=("$ACTION" --no-self-update)
            [ -n "$PLATFORM" ] && REEXEC_ARGS+=(--os "$PLATFORM")
            [ -n "$CURRICULUM" ] && REEXEC_ARGS+=(--curriculum "$CURRICULUM")
            [ -n "$PYTHON_ARG" ] && REEXEC_ARGS+=(--python "$PYTHON_ARG")
            log "Re-running the updated update.sh: update.sh ${REEXEC_ARGS[*]}"
            log_silent "========== UPDATE LOG END (handed over to the updated update.sh) =========="
            export RACECAR_UPDATE_REEXEC=1
            exec bash "${SCRIPT_DIR}/update.sh" "${REEXEC_ARGS[@]}"
        fi
        log_silent "Downloaded update.sh has no UPDATE_PROTOCOL marker; continuing with this one."
    else
        log "Could not download the latest installer scripts; continuing with the ones you have."
    fi
fi
[ "$ACTION" = all ] && [ "${RACECAR_UPDATE_REEXEC:-0}" = 1 ] && SCRIPTS_UPDATED=true

if [ ! -f "${SCRIPT_DIR}/installer_common.sh" ]; then
    abort "installer_common.sh is missing from ${SCRIPT_DIR}. Run: bash \"${SCRIPT_DIR}/update.sh\" scripts"
fi
# shellcheck source=installer_common.sh
. "${SCRIPT_DIR}/installer_common.sh"

WSL_VERSION=$(rc_wsl_version)

# Old installers (before May 2026) wired the shell differently; bring that up to date.
if [ "$ACTION" = scripts ] || [ "$ACTION" = all ]; then
    while IFS= read -r line; do
        log "$line"
    done < <(rc_migrate_legacy_install "$NEO_DIR" "$SCRIPT_DIR" "$WSL_VERSION")
fi

# ============================================================================
# Labs (only when 'labs' is chosen; the current labs are always backed up first)
# ============================================================================
LABS_BACKUP=""
update_labs() {
    local tmp
    log '[2/3] Now updating the labs folder...'
    tmp=$(mktemp -d "${RACECAR_DIR}/.labs-update.XXXXXX") || abort "Could not create a temporary folder in ${RACECAR_DIR}."
    log "Cloning ${CURRICULUM} labs..."
    if ! run_cmd git clone --depth 1 "${CURR_URL}${CURRICULUM}-labs" "${tmp}/labs-repo" || [ ! -d "${tmp}/labs-repo/labs" ]; then
        rm -rf "$tmp"
        abort "Could not download the ${CURRICULUM} labs. Your labs folder was NOT changed."
    fi
    if [ -e "${RACECAR_DIR}/labs" ]; then
        LABS_BACKUP="${RACECAR_DIR}/labs_backup_$(date '+%Y-%m-%d_%H-%M-%S')"
        mv "${RACECAR_DIR}/labs" "$LABS_BACKUP" || { rm -rf "$tmp"; abort "Could not back up your labs folder. Nothing was changed."; }
        log "Your previous labs were moved to: ${LABS_BACKUP}"
    fi
    mv "${tmp}/labs-repo/labs" "${RACECAR_DIR}/labs"
    rm -rf "$tmp"
}

# ============================================================================
# Library (+ .pth wiring and Python packages)
# ============================================================================
update_library() {
    local tmp pth py
    log '[2/3] Now updating the library folder...'
    tmp=$(mktemp -d "${RACECAR_DIR}/.library-update.XXXXXX") || abort "Could not create a temporary folder in ${RACECAR_DIR}."
    log "Cloning library..."
    if ! run_cmd git clone --depth 1 "${LIB_URL}" "${tmp}/racecar-neo-library" || [ ! -d "${tmp}/racecar-neo-library/library" ]; then
        rm -rf "$tmp"
        abort "Could not download the library. Your library folder was NOT changed."
    fi
    # Swap only after a complete download, so a failed clone never leaves you without a library.
    rm -rf "${RACECAR_DIR}/library"
    mv "${tmp}/racecar-neo-library/library" "${RACECAR_DIR}/library"
    rm -rf "$tmp"

    py="${NEO_DIR}/racecar-venv/bin/python3"
    if [ ! -x "$py" ]; then
        log_silent "WARNING: Command exited with code 1: racecar-venv not found at ${NEO_DIR}/racecar-venv"
        log "racecar-venv not found in ${NEO_DIR}: the Python packages were not reinstalled."
        return
    fi
    # Installers before May 2026 never wrote the .pth; write it on every library update.
    if pth=$(rc_write_pth "$NEO_DIR" "$RACECAR_DIR"); then
        log "Library wired into racecar-venv: ${pth}"
    else
        log_silent "WARNING: Command exited with code 1: could not write racecar_student.pth"
        log "Could not write racecar_student.pth into racecar-venv."
    fi
    # The tested versions for racecar-venv's Python (constraints/); on a legacy Python (3.9) only
    # missing packages are added, so a working install is left as it is.
    log "Installing Python dependencies from requirements.txt (tested versions)..."
    run_cmd rc_install_requirements "$NEO_DIR" "$SCRIPT_DIR"
}

# ============================================================================
# racecar-venv on another Python: only when asked for ('python', or 'all --python X.Y'). It
# deletes packages students installed themselves and needs a few minutes online, so an ordinary
# update never does it on its own.
# ============================================================================
VENV_MOVED=""
update_python() {
    local want old_py="" old_ver="" new_py backup="" list
    want=$(rc_resolve_python "$SCRIPT_DIR" "$PYTHON_ARG" 2>&1) || abort "$want"
    log "[2/3] Moving racecar-venv to Python ${want} (your labs are not touched)..."
    old_py=$(rc_venv_python "$NEO_DIR") && old_ver=$(rc_python_version "$old_py")
    if [ "$old_ver" = "$want" ]; then
        log "racecar-venv already uses Python ${want}: nothing to change."
        return 0
    fi
    new_py=$(rc_provision_python "$want" 2> >(tee -a "$LOG_FILE" >&2))
    [ -n "$new_py" ] || abort "Python ${want} could not be installed. racecar-venv was NOT changed."
    if [ -n "$old_ver" ]; then
        # Packages the student added are lost with the old venv: keep the list to reinstall them.
        list="${LOG_DIR}/racecar-venv-python${old_ver}-packages_$(date '+%Y-%m-%d_%H-%M-%S').txt"
        if "$old_py" -m pip freeze > "$list" 2>/dev/null; then
            log "Packages in the old racecar-venv: ${list}"
        else
            rm -f "$list"
        fi
    fi
    if [ -e "${NEO_DIR}/racecar-venv" ]; then
        backup="${NEO_DIR}/racecar-venv.python${old_ver:-broken}.old"
        rm -rf "$backup"
        mv "${NEO_DIR}/racecar-venv" "$backup" || abort "Could not move the old racecar-venv aside. Nothing was changed."
    fi
    log "Creating racecar-venv with Python ${want} and installing the tested packages..."
    if ! (cd "$NEO_DIR" && run_cmd "$new_py" -m venv racecar-venv) \
        || ! run_cmd rc_install_requirements "$NEO_DIR" "$SCRIPT_DIR" fresh \
        || ! rc_write_pth "$NEO_DIR" "$RACECAR_DIR" >/dev/null \
        || ! (cd / && "${NEO_DIR}/racecar-venv/bin/python3" -c "import racecar_core, racecar_utils") >/dev/null 2>&1; then
        rm -rf "${NEO_DIR}/racecar-venv"
        if [ -n "$backup" ]; then
            mv "$backup" "${NEO_DIR}/racecar-venv"
            abort "Could not set up racecar-venv on Python ${want}; your previous racecar-venv (Python ${old_ver:-?}) was put back unchanged. Details: ${LOG_FILE}"
        fi
        abort "Could not set up racecar-venv on Python ${want}. Details: ${LOG_FILE}"
    fi
    rm -rf "$backup"
    VENV_MOVED="$want"
    log "racecar-venv now uses Python ${want} (before: ${old_ver:-missing})."
}

# ============================================================================
# Simulator
# ============================================================================
update_sim() {
    local sim_dir win_profile_wsl new_dir
    log '[2/3] Now updating the simulation folder...'

    # Deleting the simulator folder while RacecarSim runs fails half-way (Windows locks the
    # files), and the new download then fails too. Check before touching anything.
    if rc_sim_running "$PLATFORM"; then
        abort "RacecarSim is still running. Close the simulator window, wait a few seconds, then run update.sh again. Nothing was changed."
    fi
    if ! rc_can_check_sim_running "$PLATFORM"; then
        log "Note: could not check whether RacecarSim is running. Make sure the simulator is closed."
    fi
    if [ "$PLATFORM" = linux ] && [ "$WSL_VERSION" != 0 ]; then
        echo -e "\e[33m[WARNING] You are in WSL but chose 'linux': the Linux simulator will be installed inside WSL."
        echo -e "Most Windows students need: update.sh sim --os windows\e[0m"
    fi

    if [ "$PLATFORM" == 'windows' ]; then
        # See setup.sh: simulator lives on the Windows drive to
        # avoid the UNC-path DLL loader restriction;
        # NEO_DIR/RacecarNeo-Simulator is a symlink pointing to it.
        # The Windows user folder as a WSL path, also for non-ASCII user names (RC27-58).
        if ! win_profile_wsl=$(rc_win_profile_wsl); then
            abort "Could not find your Windows user folder, where the simulator is installed.
${win_profile_wsl}"
        fi
        sim_dir="${win_profile_wsl}/RacecarNeo-Simulator"
    else
        sim_dir="${NEO_DIR}/RacecarNeo-Simulator"
    fi
    log_silent "Updating simulator in: ${sim_dir}"

    # Download next to the old simulator first; swap only after a complete download.
    new_dir="${sim_dir}.updating"
    rm -rf "$new_dir"
    log "Cloning simulator for ${PLATFORM}..."
    # --depth 1 implies --single-branch; -b PLATFORM still selects which branch.
    if ! run_cmd git clone --depth 1 -b "${PLATFORM}" "${SIM_URL}" "${new_dir}"; then
        rm -rf "$new_dir"
        abort "Could not download the simulator. Your current simulator was NOT changed."
    fi
    # Drop .git/ after clone — students don't need it.
    rm -rf "${new_dir}/.git"

    # NEO_DIR/RacecarNeo-Simulator may be a symlink (from a prior windows setup), or a real
    # directory (from an older setup that cloned in place, or a mac/linux install). Handle both.
    if [ -L "${NEO_DIR}/RacecarNeo-Simulator" ] || [ -e "${NEO_DIR}/RacecarNeo-Simulator" ]; then
        rm -rf "${NEO_DIR}/RacecarNeo-Simulator"
    fi
    rm -rf "${sim_dir}"
    if [ -e "${sim_dir}" ]; then
        abort "Could not delete the old simulator in ${sim_dir} (is RacecarSim still open?). The new simulator is in ${new_dir}: close RacecarSim and run update.sh sim again."
    fi
    mv "${new_dir}" "${sim_dir}"

    if [ "$PLATFORM" == 'windows' ]; then
        ln -sfn "${sim_dir}" "${NEO_DIR}/RacecarNeo-Simulator"
    elif [ "$PLATFORM" == 'mac' ]; then
        # Allow permissions
        chmod -R 777 "${sim_dir}"
    fi
}

case "$ACTION" in
    labs)    update_labs ;;
    library) update_library ;;
    sim)     update_sim ;;
    python)  update_python ;;
    all)
        update_sim
        [ -n "$PYTHON_ARG" ] && update_python
        update_library
        ;;
esac

# ============================================================================
# Post-update verification
# ============================================================================
log ""
log "[3/3] Running post-update checks..."
log "=========================================================================="

PASS=0
FAIL=0

check_pass() {
    printf '  \033[32m[PASS]\033[0m %s\n' "$1"
    log_silent "[PASS] $1"
    PASS=$((PASS + 1))
}

check_fail() {
    printf '  \033[31m[FAIL]\033[0m %s\n' "$1"
    log_silent "[FAIL] $1"
    FAIL=$((FAIL + 1))
}

check_scripts() {
    if [ -f "${SCRIPT_DIR}/sim_relay/relay_wsl.py" ] && [ -f "${SCRIPT_DIR}/sim_relay/relay_win.ps1" ]; then
        check_pass "Simulator relay files present"
    else
        check_fail "Simulator relay files not found after update"
    fi
}

check_library() {
    local py
    if [ -d "${RACECAR_DIR}/library" ]; then
        check_pass "Library folder exists"
    else
        check_fail "Library folder not found after update"
    fi

    if [ -d "${RACECAR_DIR}/library/simulation" ]; then
        check_pass "Simulation sub-library exists"
    else
        check_fail "Simulation sub-library not found"
    fi

    if [ -d "${RACECAR_DIR}/library/real" ]; then
        check_pass "Real racecar sub-library exists"
    else
        check_fail "Real racecar sub-library not found"
    fi

    py="${NEO_DIR}/racecar-venv/bin/python3"
    if [ ! -x "$py" ]; then
        check_fail "racecar-venv not found — Python packages and library wiring not checked"
        return
    fi
    if (cd / && "$py" -c "import racecar_core, racecar_utils") >/dev/null 2>&1; then
        check_pass "Library wired into venv (racecar_core, racecar_utils importable)"
    else
        check_fail "Library not importable from racecar-venv (racecar_student.pth or packages missing)"
    fi

    # Check Python dependencies
    local dep_fail=0 dep_missing="" line pkg
    while IFS= read -r line; do
        [ -z "$line" ] && continue
        [[ "$line" =~ ^# ]] && continue
        # Strip version pin (==, >=, <=, ~=, !=) to get the dist name.
        pkg=$(echo "$line" | sed 's/[=<>~!].*//' | xargs)
        [ -z "$pkg" ] && continue
        # pip show avoids the import-name-vs-dist-name trap (opencv-python → cv2).
        if ! "$py" -m pip show "$pkg" > /dev/null 2>&1; then
            dep_fail=$((dep_fail + 1))
            dep_missing="${dep_missing} ${pkg}"
        fi
    done < "${SCRIPT_DIR}/requirements.txt"

    if [ $dep_fail -eq 0 ]; then
        check_pass "All Python dependencies installed"
    else
        check_fail "Missing Python packages:${dep_missing}"
    fi
}

check_sim() {
    if [ -d "${NEO_DIR}/RacecarNeo-Simulator" ]; then
        check_pass "Simulator folder exists"
    else
        check_fail "Simulator folder not found after update"
    fi
}

# Checks specific to what was updated
case "$ACTION" in
    labs)
        if [ -d "${RACECAR_DIR}/labs" ]; then
            LAB_COUNT=$(find "${RACECAR_DIR}/labs" -maxdepth 1 -type d | wc -l)
            check_pass "Labs folder exists (${LAB_COUNT} items)"
        else
            check_fail "Labs folder not found after update"
        fi
        if [ -n "$LABS_BACKUP" ]; then
            if [ -d "$LABS_BACKUP" ]; then
                check_pass "Previous labs backed up to $(basename "$LABS_BACKUP")"
            else
                check_fail "Backup of previous labs not found: $LABS_BACKUP"
            fi
        fi
        ;;
    library|python) check_library ;;
    sim)     check_sim ;;
    scripts) check_scripts ;;
    all)
        check_scripts
        check_sim
        check_library
        ;;
esac

# General checks (always run)
if [ -f "${SCRIPT_DIR}/.config" ]; then
    check_pass ".config file exists"
else
    check_fail ".config file not found"
fi

if [ -f "${SCRIPT_DIR}/.local_bashrc.sh" ]; then
    check_pass ".local_bashrc.sh exists"
else
    check_fail ".local_bashrc.sh not found — run: bash \"${SCRIPT_DIR}/update.sh\" scripts"
fi

# Racecar tool check
if [ -f "${SCRIPT_DIR}/racecar_tool.sh" ] && [ -f "${SCRIPT_DIR}/.config" ]; then
    # shellcheck disable=SC1091
    . "${SCRIPT_DIR}/.config"
    # shellcheck source=racecar_tool.sh
    . "${SCRIPT_DIR}/racecar_tool.sh"
    RACECAR_TEST_OUTPUT=$(racecar test 2>&1)
    if echo "$RACECAR_TEST_OUTPUT" | grep -q "successfully"; then
        check_pass "Racecar tool is working"
    else
        check_fail "Racecar tool loaded but 'racecar test' did not report success"
    fi
else
    check_fail "Racecar tool files missing"
fi

# Log file errors (check for command failures logged by run_cmd)
LOG_ERRORS=$(grep -c "WARNING: Command exited with code" "$LOG_FILE" 2>/dev/null)
LOG_ERRORS=${LOG_ERRORS:-0}
if [ "$LOG_ERRORS" -gt 0 ]; then
    check_fail "Log file contains ${LOG_ERRORS} command failure(s) — review $LOG_FILE"
else
    check_pass "No command failures detected in log file"
fi

# racecar-venv's Python: report it, and say how to move to the default (never done unasked).
VENV_PY=$(rc_venv_python "$NEO_DIR") && VENV_VERSION=$(rc_python_version "$VENV_PY")
DEFAULT_PYTHON=$(rc_resolve_python "$SCRIPT_DIR" default 2>/dev/null)
if [ "$ACTION" != labs ] && [ -n "${VENV_VERSION:-}" ] && [ -n "$DEFAULT_PYTHON" ] && [ "$VENV_VERSION" != "$DEFAULT_PYTHON" ]; then
    log ""
    log "Note: racecar-venv uses Python ${VENV_VERSION}; new installs use Python ${DEFAULT_PYTHON}."
    log "      It keeps working as it is. To move it (labs are kept; packages you added yourself"
    log "      are listed in .logs so you can reinstall them), close RacecarSim and run:"
    log "          bash \"${SCRIPT_DIR}/update.sh\" python"
fi

# Simulator and library must be updated together (RC27-12).
VERSION_OK=true
if [ "$ACTION" != labs ]; then
    log ""
    VERSION_OUTPUT=$(rc_version_check "$NEO_DIR" "$RACECAR_DIR") || VERSION_OK=false
    echo "$VERSION_OUTPUT"
    log_silent "$VERSION_OUTPUT"
    if $VERSION_OK; then
        check_pass "Simulator and library versions match"
    else
        check_fail "Simulator and library versions do not match — run: bash \"${SCRIPT_DIR}/update.sh\" all"
    fi
fi

# Results summary
log ""
log "=========================================================================="
TOTAL=$((PASS + FAIL))
if [ $FAIL -eq 0 ]; then
    echo -e "  \e[1;32mAll ${TOTAL} checks passed!\e[0m"
    log_silent "All ${TOTAL} checks passed!"
else
    echo -e "  \e[1;31m${FAIL} of ${TOTAL} checks failed.\e[0m Review the log: $LOG_FILE"
    log_silent "${FAIL} of ${TOTAL} checks failed."
fi
log "=========================================================================="

# ============================================================================
# Update summary
# ============================================================================
UPDATE_END_TIME=$(date +%s)
UPDATE_DURATION=$((UPDATE_END_TIME - UPDATE_START_TIME))
UPDATE_MINUTES=$((UPDATE_DURATION / 60))
UPDATE_SECONDS=$((UPDATE_DURATION % 60))

log ""
echo -e "\e[1;36m========================== UPDATE SUMMARY ============================\e[0m"
echo -e "  Updated:          \e[1m${FOLDER}\e[0m"
if [ "$FOLDER" == 'labs' ]; then
    echo -e "  Curriculum:       \e[1m${CURRICULUM}\e[0m"
    [ -n "$LABS_BACKUP" ] && echo -e "  Old labs:         \e[1m${LABS_BACKUP}\e[0m"
elif [ "$FOLDER" == 'sim' ] || [ "$FOLDER" == 'all' ]; then
    echo -e "  Platform:         \e[1m${PLATFORM}\e[0m"
fi
[ -n "$VENV_MOVED" ] && echo -e "  racecar-venv:     \e[1mPython ${VENV_MOVED}\e[0m"
echo -e "  Install location: \e[1m${NEO_DIR}\e[0m"
echo -e "  Log file:         \e[1m${LOG_FILE}\e[0m"
echo -e "  Duration:         \e[1m${UPDATE_MINUTES}m ${UPDATE_SECONDS}s\e[0m"
echo -e "\e[1;36m======================================================================\e[0m"

log_silent "========================== UPDATE SUMMARY =============================="
log_silent "  Updated:          ${FOLDER}"
if [ "$FOLDER" == 'labs' ]; then
    log_silent "  Curriculum:       ${CURRICULUM}"
    log_silent "  Old labs:         ${LABS_BACKUP}"
elif [ "$FOLDER" == 'sim' ] || [ "$FOLDER" == 'all' ]; then
    log_silent "  Platform:         ${PLATFORM}"
fi
log_silent "  Install location: ${NEO_DIR}"
log_silent "  Log file:         ${LOG_FILE}"
log_silent "  Duration:         ${UPDATE_MINUTES}m ${UPDATE_SECONDS}s"
log_silent "  Checks:           ${PASS}/${TOTAL} passed"
log_silent "======================================================================"

echo ""
echo -e "\e[1;32mRACECAR Neo Update Complete.\e[0m"
if $SCRIPTS_UPDATED; then
    echo "Close and re-open your terminal (or run: source ~/.bashrc) to load the updated racecar tool."
fi

log_silent "========== UPDATE LOG END =========="
[ $FAIL -eq 0 ]
