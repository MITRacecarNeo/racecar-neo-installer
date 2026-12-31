#!/usr/bin/env bash

# static variables
SIM_URL="https://github.com/MITRacecarNeo/RacecarNeo-Simulator.git"
LIB_URL="https://github.com/MITRacecarNeo/racecar-neo-library.git"
CURR_URL="https://github.com/MITRacecarNeo/racecar-neo-"

# Get the full path of the current script
SCRIPT_PATH=$(readlink -f "$0" 2>/dev/null || echo "$(cd "$(dirname "$0")" || exit; pwd)/$(basename "$0")")

# Extract the directory from the full path
SCRIPT_DIR=$(dirname "$SCRIPT_PATH")

# Extract the racecar-student directory
RACECAR_DIR=$(dirname "$SCRIPT_DIR")

# Extract the racecar-neo-installer directory
NEO_DIR=$(dirname "$RACECAR_DIR")

# ============================================================================
# Logging setup
# ============================================================================
LOG_DIR="${SCRIPT_DIR}/.logs"
mkdir -p "$LOG_DIR"
LOG_FILE="${LOG_DIR}/setup_$(date '+%Y-%m-%d_%H-%M-%S').log"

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
    if [ $exit_code -ne 0 ]; then
        log_silent "WARNING: Command exited with code $exit_code: $*"
    fi
    return $exit_code
}

# Run a piped command string (for commands like "yes | sudo apt install ...")
run_pipe() {
    log_silent "RUNNING: $*"
    eval "$*" 2>&1 | tee -a "$LOG_FILE"
    local exit_code=${PIPESTATUS[0]}
    if [ $exit_code -ne 0 ]; then
        log_silent "WARNING: Command exited with code $exit_code: $*"
    fi
    return $exit_code
}

# Capture start time for duration calculation
SETUP_START_TIME=$(date +%s)

# Log system info for debugging
log_silent "========== SETUP LOG START =========="
log_silent "Date: $(date)"
log_silent "User: $(whoami)"
log_silent "Home: $HOME"
log_silent "Shell: $SHELL"
log_silent "Kernel: $(uname -a)"
log_silent "SCRIPT_DIR: $SCRIPT_DIR"
log_silent "RACECAR_DIR: $RACECAR_DIR"
log_silent "NEO_DIR: $NEO_DIR"
log_silent "======================================"

log 'Welcome to the RACECAR Neo command-line installer for Windows, Mac, and Linux.'
log "Setup log: $LOG_FILE"

# ============================================================================
# Preflight: stop early on systems the toolchain cannot support (RC27-17).
# 'setup.sh --check' runs only these checks.
# ============================================================================
if [ ! -f "${SCRIPT_DIR}/installer_common.sh" ]; then
    echo "[ERROR] installer_common.sh is missing from ${SCRIPT_DIR}. Download the installer again."
    exit 1
fi
# shellcheck source=installer_common.sh
. "${SCRIPT_DIR}/installer_common.sh"

log "Checking this computer..."
rc_preflight_os 2>&1 | tee -a "$LOG_FILE"
PREFLIGHT_RC=${PIPESTATUS[0]}
# racecar-venv (~0.8 GB) and, on Mac/Linux, the simulator (~0.3 GB) go in the installer folder.
rc_preflight_disk "$NEO_DIR" 2000 "the installer folder" 2>&1 | tee -a "$LOG_FILE"
[ "${PIPESTATUS[0]}" -eq 0 ] || PREFLIGHT_RC=1
if [ "${1:-}" = "--check" ]; then
    log_silent "========== SETUP LOG END (--check) =========="
    exit "$PREFLIGHT_RC"
fi
if [ "$PREFLIGHT_RC" -ne 0 ]; then
    log ""
    log "Setup stopped before changing anything. See the messages above."
    log_silent "========== SETUP LOG END (ABORTED: preflight) =========="
    exit 1
fi

# Python 3.9 and system packages on Ubuntu / WSL (RC27-102). Where apt can install python3.9 from
# the deadsnakes PPA (Ubuntu 22.04, 24.04) this runs the apt commands setup.sh always ran, plus
# python3.9-tk for tkinter (RC27-104; uv's Python 3.9 already includes tkinter).
# Where it cannot (rc_python39_source: e.g. Ubuntu 26.04 on amd64), the PPA is not added and
# Python 3.9 comes from uv, in the home folder, as on macOS. If apt fails anyway, uv is tried too.
# Sets PYTHON39 (the interpreter for racecar-venv); returns 1 when there is none.
ubuntu_python39() {
    PYTHON39=python3.9
    if [ "$(rc_python39_source)" != uv ]; then
        # Single post-PPA apt call — triggers/ldconfig run once instead of three times.
        run_pipe "yes | sudo add-apt-repository ppa:deadsnakes/ppa"
        run_pipe "yes | sudo apt update"
        run_pipe "yes | sudo apt install -y python3.9 python3.9-venv python3.9-tk ffmpeg libsm6 libxext6"
        command -v python3.9 &> /dev/null && return 0
        log "apt could not install Python 3.9 from the deadsnakes PPA; trying uv instead."
    else
        log "apt cannot install Python 3.9 from the deadsnakes PPA on this system; using uv instead."
    fi
    run_pipe "yes | sudo apt install -y ffmpeg libsm6 libxext6 curl"
    log "Finding or installing Python 3.9..."
    PYTHON39=$(rc_provision_python39_ubuntu 2> >(tee -a "$LOG_FILE" >&2))
    [ -n "$PYTHON39" ] || return 1
    log "Using Python 3.9: ${PYTHON39}"
}

# Shown when ubuntu_python39 finds no Python 3.9.
ubuntu_python39_failed() {
    log ""
    echo -e "\e[1;31m[ERROR] Python 3.9 installation failed. Cannot continue setup.\e[0m"
    log "Neither the deadsnakes PPA (apt) nor uv could provide Python 3.9; see the messages above."
    log "Windows: install Ubuntu 22.04 for WSL (PowerShell: wsl --install -d Ubuntu-22.04) and run"
    log "setup.sh there, or ask course staff about the modern-python version of this installer."
    log_silent "========== SETUP LOG END (ABORTED) =========="
    exit 1
}

# Check if setup has already been run
ALREADY_INSTALLED=false
if [ -f "${SCRIPT_DIR}/.local_bashrc.sh" ] || [ -d "${NEO_DIR}/racecar-venv" ] || [ -d "${NEO_DIR}/RacecarNeo-Simulator" ]; then
    ALREADY_INSTALLED=true
fi

if [ "$ALREADY_INSTALLED" = true ]; then
    echo ""
    echo -e "\e[1;31m=========================================================================="
    echo "[ERROR] A previous installation was detected."
    echo "=========================================================================="
    echo ""
    echo "Running setup again can cause nested or duplicate folders."
    echo "To reinstall, delete the entire racecar-neo-installer folder and start fresh:"
    echo ""
    echo "  rm -rf ${NEO_DIR}"
    echo "  git clone https://github.com/MITRacecarNeo/racecar-neo-installer.git"
    echo "  bash racecar-neo-installer/racecar-student/scripts/setup.sh"
    echo ""
    echo "If you only need to update labs, library, or the simulator, use:"
    echo "  bash ${SCRIPT_DIR}/update.sh"
    echo -e "==========================================================================\e[0m"
    echo ""
    log_silent "ABORTED: previous installation detected"
    log_silent "========== SETUP LOG END (ABORTED) =========="
    exit 1
fi

log '[1/4] Select your operating system: [windows, mac, linux]'
select PLATFORM in windows mac linux
do
    case $PLATFORM in
        windows|mac|linux)
            log_silent "Platform selected: $PLATFORM"
            break
            ;;
        *)
            ;;
    esac
done

log '[2/4] Select your course curriculum: [oneshot, outreach, prereq, mites]'
rc_print_curricula
select CURRICULUM in oneshot outreach prereq mites
do
    case $CURRICULUM in
        oneshot|outreach|prereq|mites)
            log_silent "Curriculum selected: $CURRICULUM"
            break
            ;;
        *)
            ;;
    esac
done
# select ends with nothing chosen at end of input: stop before changing anything.
if [ -z "$PLATFORM" ] || [ -z "$CURRICULUM" ]; then
    log ""
    log "[ERROR] No operating system or curriculum was selected. Run setup.sh again and type a number."
    log_silent "========== SETUP LOG END (ABORTED) =========="
    exit 1
fi

# Resolve simulator destination.
# Windows: must clone to C: drive — UNC paths (\\wsl.localhost\...) block
# RacecarSim.exe DLL loads (dstorage.dll and other Unity-bundled native DLLs).
# %USERPROFILE% (not %USERNAME%) is the on-disk folder name, so renamed accounts, Microsoft
# accounts, profile folders containing spaces and non-ASCII user names all work (RC27-58).
if [ "$PLATFORM" == 'windows' ]; then
    if ! WIN_PROFILE_WSL=$(rc_win_profile_wsl); then
        log ""
        printf '\033[1;31m[ERROR] Could not find your Windows user folder, where the simulator is installed.\033[0m\n'
        printf '%s\n' "$WIN_PROFILE_WSL" | tee -a "$LOG_FILE"
        log_silent "========== SETUP LOG END (ABORTED) =========="
        exit 1
    fi
    WIN_PROFILE=$(wslpath -w "$WIN_PROFILE_WSL" 2>/dev/null)
    SIM_DEST="${WIN_PROFILE_WSL}/RacecarNeo-Simulator"
    rc_preflight_disk "$WIN_PROFILE_WSL" 1000 "the simulator (Windows drive)" 2>&1 | tee -a "$LOG_FILE"
    if [ "${PIPESTATUS[0]}" -ne 0 ]; then
        log_silent "========== SETUP LOG END (ABORTED: disk) =========="
        exit 1
    fi
else
    SIM_DEST="${NEO_DIR}/RacecarNeo-Simulator"
fi

LIB_TMP="${RACECAR_DIR}/racecar-neo-library"
LABS_TMP="${RACECAR_DIR}/racecar-neo-${CURRICULUM}-labs"

# Wipe any partial prior install before cloning. On Windows, also clear the
# WSL-side symlink (or leftover real directory from an older in-place clone).
rm -rf "${SIM_DEST}" "${LIB_TMP}" "${LABS_TMP}"
if [ "$PLATFORM" == 'windows' ]; then
    if [ -L "${NEO_DIR}/RacecarNeo-Simulator" ] || [ -e "${NEO_DIR}/RacecarNeo-Simulator" ]; then
        rm -rf "${NEO_DIR}/RacecarNeo-Simulator"
    fi
fi

log "[3/4] Cloning simulator, library, and labs in parallel..."
log_silent "Clone targets: sim → ${SIM_DEST}, lib → ${LIB_TMP}, labs → ${LABS_TMP}"

SIM_CLONE_LOG="${LOG_DIR}/.clone_sim.tmp"
LIB_CLONE_LOG="${LOG_DIR}/.clone_lib.tmp"
LABS_CLONE_LOG="${LOG_DIR}/.clone_labs.tmp"

# --depth 1 implies --single-branch; -b PLATFORM still selects sim's branch.
# RACECAR_SKIP_SIM=1 skips the simulator download (~300 MB), e.g. for CI. Default: off.
if [ "${RACECAR_SKIP_SIM:-0}" = 1 ]; then
    log "RACECAR_SKIP_SIM=1: not downloading the simulator."
    mkdir -p "${SIM_DEST}"
    true &
else
    git clone --depth 1 --progress -b "${PLATFORM}" "${SIM_URL}" "${SIM_DEST}" >"${SIM_CLONE_LOG}" 2>&1 &
fi
SIM_PID=$!
git clone --depth 1 --progress "${LIB_URL}" "${LIB_TMP}" >"${LIB_CLONE_LOG}" 2>&1 &
LIB_PID=$!
git clone --depth 1 --progress "${CURR_URL}${CURRICULUM}-labs" "${LABS_TMP}" >"${LABS_CLONE_LOG}" 2>&1 &
LABS_PID=$!

# Spinner only on TTY; silent wait when piped.
INTERACTIVE_TTY=false
[ -t 1 ] && INTERACTIVE_TTY=true

if $INTERACTIVE_TTY; then
    echo "  [ ] simulator   starting..."
    echo "  [ ] library     starting..."
    echo "  [ ] labs        starting..."
fi

SPINNER='|/-\'
SPIN_I=0
while kill -0 "$SIM_PID" 2>/dev/null \
   || kill -0 "$LIB_PID" 2>/dev/null \
   || kill -0 "$LABS_PID" 2>/dev/null; do
    if $INTERACTIVE_TTY; then
        SPIN_C=${SPINNER:$SPIN_I:1}
        SPIN_I=$(( (SPIN_I + 1) % 4 ))

        sim_size=$(du -sh "$SIM_DEST" 2>/dev/null | cut -f1); sim_size=${sim_size:-0}
        lib_size=$(du -sh "$LIB_TMP" 2>/dev/null | cut -f1);  lib_size=${lib_size:-0}
        labs_size=$(du -sh "$LABS_TMP" 2>/dev/null | cut -f1); labs_size=${labs_size:-0}

        kill -0 "$SIM_PID"  2>/dev/null && sim_mark="[$SPIN_C]"  || sim_mark="[✓]"
        kill -0 "$LIB_PID"  2>/dev/null && lib_mark="[$SPIN_C]"  || lib_mark="[✓]"
        kill -0 "$LABS_PID" 2>/dev/null && labs_mark="[$SPIN_C]" || labs_mark="[✓]"

        printf '\033[3A'
        printf '\r\033[2K  %s simulator   %s\n' "$sim_mark"  "$sim_size"
        printf '\r\033[2K  %s library     %s\n' "$lib_mark"  "$lib_size"
        printf '\r\033[2K  %s labs        %s\n' "$labs_mark" "$labs_size"
    fi
    sleep 0.3
done

if $INTERACTIVE_TTY; then
    sim_size=$(du -sh "$SIM_DEST" 2>/dev/null | cut -f1); sim_size=${sim_size:-?}
    lib_size=$(du -sh "$LIB_TMP" 2>/dev/null | cut -f1);  lib_size=${lib_size:-?}
    labs_size=$(du -sh "$LABS_TMP" 2>/dev/null | cut -f1); labs_size=${labs_size:-?}
    printf '\033[3A'
    printf '\r\033[2K  [✓] simulator   %s\n' "$sim_size"
    printf '\r\033[2K  [✓] library     %s\n' "$lib_size"
    printf '\r\033[2K  [✓] labs        %s\n' "$labs_size"
fi

wait "$SIM_PID";  SIM_RC=$?
wait "$LIB_PID";  LIB_RC=$?
wait "$LABS_PID"; LABS_RC=$?

for f in "$SIM_CLONE_LOG" "$LIB_CLONE_LOG" "$LABS_CLONE_LOG"; do
    if [ -f "$f" ]; then
        log_silent "----- $(basename "$f") -----"
        cat "$f" >> "$LOG_FILE"
        rm -f "$f"
    fi
done

# Never proceed with a partially-cloned tree.
if [ "$SIM_RC" -ne 0 ] || [ "$LIB_RC" -ne 0 ] || [ "$LABS_RC" -ne 0 ]; then
    log ""
    echo -e "\e[1;31m[ERROR] Clone failed (sim:${SIM_RC} library:${LIB_RC} labs:${LABS_RC}). See ${LOG_FILE}\e[0m"
    log_silent "========== SETUP LOG END (ABORTED) =========="
    exit 1
fi

log "All repositories cloned successfully."

# Drop the sim's .git/ — ~150-250 MB of dead weight; students never use it.
# (lib/labs .git/ is inside their temp wrappers, removed below.)
rm -rf "${SIM_DEST}/.git"

# Post-clone wiring
if [ "$PLATFORM" == 'windows' ]; then
    # Symlink the Windows-side clone back into NEO_DIR so the rest of the
    # tooling (post-setup checks, racecar_tool.sh, update.sh) sees the same
    # ${NEO_DIR}/RacecarNeo-Simulator path on every platform.
    ln -sfn "${SIM_DEST}" "${NEO_DIR}/RacecarNeo-Simulator"
elif [ "$PLATFORM" == 'mac' ]; then
    chmod -R 777 "${SIM_DEST}"
fi

mv "${LIB_TMP}/library" "${RACECAR_DIR}/library"
rm -rf "${LIB_TMP}"
mv "${LABS_TMP}/labs" "${RACECAR_DIR}/labs"
rm -rf "${LABS_TMP}"

log '[4/4] Installing all RACECAR libraries and dependencies...'
# Install RACECAR libraries and dependencies
if [ "$PLATFORM" == 'windows' ]; then
    log_silent "Starting Windows (WSL2) setup..."
    run_pipe "yes | sudo apt update"
    run_pipe "yes | sudo apt install -y python-is-python3 python3-pip"

    # Python 3.9: the deadsnakes PPA, or uv where apt cannot install it (RC27-102).
    ubuntu_python39 || ubuntu_python39_failed

    cd "$SCRIPT_DIR"/../.. || exit 1
    log "Creating Python 3.9 virtual environment..."
    run_cmd "$PYTHON39" -m venv racecar-venv

    # Activate venv, upgrade pip, and install requirements
    if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
        log "Installing Python dependencies..."
        source "${NEO_DIR}/racecar-venv/bin/activate"
        run_cmd pip install --upgrade pip
        run_cmd pip install -r "${SCRIPT_DIR}/requirements.txt"
    else
        log ""
        echo -e "\e[1;31m[ERROR] Virtual environment creation failed. Cannot continue setup.\e[0m"
        log "Try running: python3.9 -m venv racecar-venv manually to see the error."
        log_silent "========== SETUP LOG END (ABORTED) =========="
        exit 1
    fi

    # LF line endings for the racecar tool. busybox is not in the Ubuntu 24.04 WSL image, and a
    # missing busybox was logged as a command failure (post-check 9), so use sed.
    rc_strip_cr "${SCRIPT_DIR}/racecar_tool.sh"

    log_silent "Writing .config file..."

    # DISPLAY intentionally NOT set on WSL2: WSLg auto-injects DISPLAY=:0 before
    # .bashrc; hardcoding "localhost:42.0" (legacy XLaunch) breaks Qt/cv2.imshow.
    # (WSL1 has no WSLg: see the fallback below.)
    # %q quotes the path (spaces etc.): .config is sourced by every new shell.
    echo "RACECAR_ABSOLUTE_PATH=$(printf '%q' "${RACECAR_DIR}")
RACECAR_IP=127.0.0.1
RACECAR_TEAM=student
RACECAR_CONFIG_LOADED=TRUE" > "${SCRIPT_DIR}/.config"

    # WSL 2 is required (RC27-01). A student who must stay on WSL 1 gets the documented
    # fallback: RACECAR_SIM_IP=127.0.0.1, and DISPLAY=localhost:42.0 only if an X server answers.
    if [ "$(rc_wsl_version)" = 1 ]; then
        rc_wsl1_message 2>&1 | tee -a "$LOG_FILE"
        rc_write_wsl1_fallback "${SCRIPT_DIR}/.config" 2>&1 | tee -a "$LOG_FILE"
    fi

    log_silent "Writing .local_bashrc.sh..."

    # Write the local bashrc file that sources all racecar-related config
    cat > "${SCRIPT_DIR}/.local_bashrc.sh" << BASHEOF
# RACECAR Neo environment — auto-generated by setup.sh
# Do not edit manually; re-run setup.sh to regenerate.

# Activate the racecar virtual environment
if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
    source "${NEO_DIR}/racecar-venv/bin/activate"
fi

# Load racecar configuration
if [ -f "${SCRIPT_DIR}/.config" ]; then
    . "${SCRIPT_DIR}/.config"
fi

# Load the racecar tool and aliases
if [ -f "${SCRIPT_DIR}/racecar_tool.sh" ]; then
    . "${SCRIPT_DIR}/racecar_tool.sh"
fi
BASHEOF

    # Add a single source line to ~/.bashrc (remove any old RACECAR_ALIASES lines first)
    sed '/# RACECAR_ALIASES$/d' -i ~/.bashrc
    # Remove any old venv activate lines from previous setup runs
    sed "\|source ${NEO_DIR}/racecar-venv/bin/activate|d" -i ~/.bashrc
    echo "source \"${SCRIPT_DIR}/.local_bashrc.sh\" # RACECAR_ALIASES" >> ~/.bashrc

    log_silent "Shell configuration complete."

    # No Windows Firewall rule is needed: 'racecar sim' runs the sim relay
    # (scripts/sim_relay), which keeps all simulator traffic on localhost on both sides.

elif [ "$PLATFORM" == 'linux' ]; then
    log_silent "Starting Linux setup..."
    run_pipe "yes | sudo apt update"
    run_pipe "yes | sudo apt install -y python-is-python3 python3-pip"

    # Python 3.9: the deadsnakes PPA, or uv where apt cannot install it (RC27-102).
    ubuntu_python39 || ubuntu_python39_failed

    cd "$SCRIPT_DIR"/../.. || exit 1
    log "Creating Python 3.9 virtual environment..."
    run_cmd "$PYTHON39" -m venv racecar-venv

    # Activate venv, upgrade pip, and install requirements
    if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
        log "Installing Python dependencies..."
        source "${NEO_DIR}/racecar-venv/bin/activate"
        run_cmd pip install --upgrade pip
        run_cmd pip install -r "${SCRIPT_DIR}/requirements.txt"
    else
        log ""
        echo -e "\e[1;31m[ERROR] Virtual environment creation failed. Cannot continue setup.\e[0m"
        log "Try running: python3.9 -m venv racecar-venv manually to see the error."
        log_silent "========== SETUP LOG END (ABORTED) =========="
        exit 1
    fi

    # LF line endings for the racecar tool. busybox is not in the Ubuntu 24.04 WSL image, and a
    # missing busybox was logged as a command failure (post-check 9), so use sed.
    rc_strip_cr "${SCRIPT_DIR}/racecar_tool.sh"

    log_silent "Writing .config file..."

    # UDP buffer tuning lives in _racecar_tune_udp (lazy, called from 'racecar sim').
    # %q quotes the path (spaces etc.): .config is sourced by every new shell.
    echo "RACECAR_ABSOLUTE_PATH=$(printf '%q' "${RACECAR_DIR}")
RACECAR_IP=127.0.0.1
RACECAR_TEAM=student
RACECAR_CONFIG_LOADED=TRUE" > "${SCRIPT_DIR}/.config"

    log_silent "Writing .local_bashrc.sh..."

    # Write the local bashrc file that sources all racecar-related config
    cat > "${SCRIPT_DIR}/.local_bashrc.sh" << BASHEOF
# RACECAR Neo environment — auto-generated by setup.sh
# Do not edit manually; re-run setup.sh to regenerate.

# Activate the racecar virtual environment
if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
    source "${NEO_DIR}/racecar-venv/bin/activate"
fi

# Load racecar configuration
if [ -f "${SCRIPT_DIR}/.config" ]; then
    . "${SCRIPT_DIR}/.config"
fi

# Load the racecar tool and aliases
if [ -f "${SCRIPT_DIR}/racecar_tool.sh" ]; then
    . "${SCRIPT_DIR}/racecar_tool.sh"
fi
BASHEOF

    # Add a single source line to ~/.bashrc (remove any old RACECAR_ALIASES lines first)
    sed '/# RACECAR_ALIASES$/d' -i ~/.bashrc
    sed "\|source ${NEO_DIR}/racecar-venv/bin/activate|d" -i ~/.bashrc
    echo "source \"${SCRIPT_DIR}/.local_bashrc.sh\" # RACECAR_ALIASES" >> ~/.bashrc

    log_silent "Shell configuration complete."

elif [ "$PLATFORM" == 'mac' ]; then
    log_silent "Starting Mac setup..."
    # Skip if CLT is present — xcode-select --install exits non-zero otherwise.
    if xcode-select -p >/dev/null 2>&1; then
        log_silent "Xcode Command Line Tools already installed; skipping."
    else
        run_cmd xcode-select --install
    fi

    # Homebrew: install it only if it is missing, then load it into THIS shell. On Apple Silicon
    # /opt/homebrew/bin is not on PATH until brew shellenv runs, so later brew calls in the same
    # run would fail with "command not found".
    if ! command -v brew >/dev/null 2>&1 && [ ! -x /opt/homebrew/bin/brew ] && [ ! -x /usr/local/bin/brew ]; then
        run_cmd /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    fi
    BREW_BIN=""
    for b in /opt/homebrew/bin/brew /usr/local/bin/brew "$(command -v brew 2>/dev/null)"; do
        if [ -n "$b" ] && [ -x "$b" ]; then BREW_BIN="$b"; break; fi
    done
    if [ -n "$BREW_BIN" ]; then
        eval "$("$BREW_BIN" shellenv)"
        BREW_LINE="eval \"\$(${BREW_BIN} shellenv)\""
        for f in ~/.zprofile ~/.bash_profile; do
            grep -qxF "$BREW_LINE" "$f" 2>/dev/null || echo "$BREW_LINE" >> "$f"
        done
        # On Intel Macs Homebrew compiles python3's dependencies, which takes a long time.
        # The python3 of the Xcode Command Line Tools is enough; racecar-venv has its own 3.9.
        python3 --version >/dev/null 2>&1 || run_cmd brew install python3
    else
        log "Homebrew is not available; continuing without it (it is not needed for racecar-venv)."
    fi

    # Python 3.9 for racecar-venv. Homebrew disabled python@3.9 on 2026-10-15, so
    # 'brew install python@3.9' fails. rc_provision_python39_mac uses an existing python3.9,
    # else installs one with uv (into your home folder) or from python.org (RC27-02).
    log "Finding or installing Python 3.9..."
    PYTHON39=$(rc_provision_python39_mac 2> >(tee -a "$LOG_FILE" >&2))
    if [ -z "$PYTHON39" ]; then
        log ""
        printf '\033[1;31m[ERROR] Python 3.9 installation failed. Cannot continue setup.\033[0m\n'
        log "Install Python 3.9.13 from https://www.python.org/downloads/release/python-3913/"
        log "(macOS 64-bit universal2 installer), open a new Terminal, check 'python3.9 --version',"
        log "then delete the racecar-neo-installer folder, clone it again and re-run setup.sh."
        log_silent "========== SETUP LOG END (ABORTED) =========="
        exit 1
    fi
    log "Using Python 3.9: ${PYTHON39}"

    cd "$SCRIPT_DIR"/../.. || exit 1
    log "Creating Python 3.9 virtual environment..."
    run_cmd "$PYTHON39" -m venv racecar-venv

    # Activate venv, upgrade pip, and install requirements
    if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
        log "Installing Python dependencies..."
        source "${NEO_DIR}/racecar-venv/bin/activate"
        run_cmd pip install --upgrade pip
        run_cmd pip install -r "${SCRIPT_DIR}/requirements.txt"
    else
        log ""
        echo -e "\e[1;31m[ERROR] Virtual environment creation failed. Cannot continue setup.\e[0m"
        log "Try running: python3.9 -m venv racecar-venv manually to see the error."
        log_silent "========== SETUP LOG END (ABORTED) =========="
        exit 1
    fi

    log_silent "Writing .config file..."

    # UDP buffer tuning lives in _racecar_tune_udp (lazy, called from 'racecar sim').
    # %q quotes the path (spaces etc.): .config is sourced by every new shell.
    echo "RACECAR_ABSOLUTE_PATH=$(printf '%q' "${RACECAR_DIR}")
RACECAR_IP=127.0.0.1
RACECAR_TEAM=student
RACECAR_CONFIG_LOADED=TRUE" > "${SCRIPT_DIR}/.config"

    log_silent "Writing .local_bashrc.sh..."

    # Write the local bashrc file that sources all racecar-related config
    cat > "${SCRIPT_DIR}/.local_bashrc.sh" << BASHEOF
# RACECAR Neo environment — auto-generated by setup.sh
# Do not edit manually; re-run setup.sh to regenerate.

# Activate the racecar virtual environment
if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
    source "${NEO_DIR}/racecar-venv/bin/activate"
fi

# Load racecar configuration
if [ -f "${SCRIPT_DIR}/.config" ]; then
    . "${SCRIPT_DIR}/.config"
fi

# Load the racecar tool and aliases
if [ -f "${SCRIPT_DIR}/racecar_tool.sh" ]; then
    . "${SCRIPT_DIR}/racecar_tool.sh"
fi
BASHEOF

    # Add a single source line to ~/.bashrc and ~/.zshrc
    # Remove any old RACECAR_ALIASES lines and venv lines first
    sed -i '' '/# RACECAR_ALIASES$/d' ~/.bashrc
    sed -i '' "\|source ${NEO_DIR}/racecar-venv/bin/activate|d" ~/.bashrc
    echo "source \"${SCRIPT_DIR}/.local_bashrc.sh\" # RACECAR_ALIASES" >> ~/.bashrc

    sed -i '' '/# RACECAR_ALIASES$/d' ~/.zshrc
    sed -i '' "\|source ${NEO_DIR}/racecar-venv/bin/activate|d" ~/.zshrc
    echo "source \"${SCRIPT_DIR}/.local_bashrc.sh\" # RACECAR_ALIASES" >> ~/.zshrc

    log_silent "Shell configuration complete."
fi

# ============================================================================
# Wire library/ onto the venv's sys.path via a .pth file.
# Lets students write `import racecar_core` / `import racecar_utils` with no
# sys.path boilerplate at the top of every lab. Python auto-loads .pth files
# from site-packages at interpreter startup.
# ============================================================================
if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ] && [ -d "${RACECAR_DIR}/library" ]; then
    source "${NEO_DIR}/racecar-venv/bin/activate"
    SITE_PACKAGES=$(python3 -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])' 2>/dev/null)
    if [ -n "$SITE_PACKAGES" ] && [ -d "$SITE_PACKAGES" ]; then
        echo "${RACECAR_DIR}/library" > "${SITE_PACKAGES}/racecar_student.pth"
        log_silent "Wrote ${SITE_PACKAGES}/racecar_student.pth → ${RACECAR_DIR}/library"
    else
        log_silent "WARNING: could not resolve venv site-packages; skipping .pth wiring"
    fi
fi

# ============================================================================
# Post-setup verification
# ============================================================================
log ""
log "Running post-setup checks..."
log "=========================================================================="

PASS=0
FAIL=0

# printf '%s' (not echo -e): messages can hold Windows paths such as \\wsl.localhost\...\relay_win.ps1,
# whose backslash sequences (\r, \n, ...) echo -e would turn into control characters.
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

# Non-fatal: reported, but not counted as a failed check.
check_warn() {
    printf '  \033[33m[WARN]\033[0m %s\n' "$1"
    log_silent "[WARN] $1"
}

# 1. Simulator folder
if [ "${RACECAR_SKIP_SIM:-0}" = 1 ]; then
    check_warn "Simulator download skipped (RACECAR_SKIP_SIM=1): run update.sh sim to install it"
elif [ -d "${NEO_DIR}/RacecarNeo-Simulator" ]; then
    check_pass "Simulator folder exists"
else
    check_fail "Simulator folder not found"
fi

# 2. Labs folder
if [ -d "${RACECAR_DIR}/labs" ]; then
    check_pass "Labs folder exists"
else
    check_fail "Labs folder not found"
fi

# 3. Library folder
if [ -d "${RACECAR_DIR}/library" ]; then
    check_pass "Library folder exists"
else
    check_fail "Library folder not found"
fi

# 4. Virtual environment
if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
    check_pass "Virtual environment exists"
else
    check_fail "Virtual environment not found"
fi

# 5. Shell config
if [ "$PLATFORM" == 'mac' ]; then
    if grep -q "RACECAR_ALIASES" ~/.zshrc 2>/dev/null; then
        check_pass "Shell config added to ~/.zshrc"
    else
        check_fail "Shell config missing from ~/.zshrc"
    fi
else
    if grep -q "RACECAR_ALIASES" ~/.bashrc 2>/dev/null; then
        check_pass "Shell config added to ~/.bashrc"
    else
        check_fail "Shell config missing from ~/.bashrc"
    fi
fi

# 6. .local_bashrc.sh
if [ -f "${SCRIPT_DIR}/.local_bashrc.sh" ]; then
    check_pass ".local_bashrc.sh created"
else
    check_fail ".local_bashrc.sh not found"
fi

# 7. .config file
if [ -f "${SCRIPT_DIR}/.config" ]; then
    check_pass ".config file created"
else
    check_fail ".config file not found"
fi

# 8. Racecar tool
if [ -f "${SCRIPT_DIR}/racecar_tool.sh" ]; then
    # Source the tool and test it
    . "${SCRIPT_DIR}/.config"
    . "${SCRIPT_DIR}/racecar_tool.sh"
    RACECAR_TEST_OUTPUT=$(racecar test 2>&1)
    if echo "$RACECAR_TEST_OUTPUT" | grep -q "successfully"; then
        check_pass "Racecar tool is working"
    else
        check_fail "Racecar tool loaded but 'racecar test' did not report success"
    fi
else
    check_fail "racecar_tool.sh not found"
fi

# 9. Log file errors (check for command failures logged by run_cmd/run_pipe)
LOG_ERRORS=$(grep -c "WARNING: Command exited with code" "$LOG_FILE" 2>/dev/null)
LOG_ERRORS=${LOG_ERRORS:-0}
if [ "$LOG_ERRORS" -gt 0 ]; then
    check_fail "Log file contains ${LOG_ERRORS} command failure(s) — review $LOG_FILE"
else
    check_pass "No command failures detected in log file"
fi

# 10. Library importable from venv (sys.path wiring)
if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
    source "${NEO_DIR}/racecar-venv/bin/activate"
    if python3 -c "import racecar_core, racecar_utils" >/dev/null 2>&1; then
        check_pass "Library wired into venv (racecar_core, racecar_utils importable)"
    else
        check_fail "Library not importable from venv — .pth wiring may have failed"
    fi
else
    check_fail "Cannot verify library wiring — virtual environment not found"
fi

# 11. Python dependencies
if [ -f "${NEO_DIR}/racecar-venv/bin/activate" ]; then
    source "${NEO_DIR}/racecar-venv/bin/activate"
    DEP_FAIL=0
    DEP_MISSING=""
    while IFS= read -r line; do
        # Skip empty lines and comments
        [ -z "$line" ] && continue
        [[ "$line" =~ ^# ]] && continue
        # Strip version pin (==, >=, <=, ~=, !=) to get the dist name.
        PKG_NAME=$(echo "$line" | sed 's/[=<>~!].*//' | xargs)
        # pip show avoids the import-name-vs-dist-name trap (opencv-python → cv2).
        if ! pip show "$PKG_NAME" > /dev/null 2>&1; then
            DEP_FAIL=$((DEP_FAIL + 1))
            DEP_MISSING="${DEP_MISSING} ${PKG_NAME}"
        fi
    done < "${SCRIPT_DIR}/requirements.txt"

    if [ $DEP_FAIL -eq 0 ]; then
        check_pass "All Python dependencies installed"
    else
        check_fail "Missing Python packages:${DEP_MISSING}"
    fi
    # tkinter (standard library, but a separate apt package): utility/hsv-p_tuner.py needs it
    # (RC27-104). A warning, not a failed check: everything else works without it.
    if TK_HINT=$(rc_tkinter_hint "${NEO_DIR}/racecar-venv/bin/python3"); then
        check_pass "tkinter available (utility/hsv-p_tuner.py)"
    else
        check_warn "tkinter is missing, so utility/hsv-p_tuner.py cannot open: ${TK_HINT}"
    fi
else
    check_fail "Cannot verify dependencies — virtual environment not found"
fi

# 12. WSL networking mode (Windows only)
if [ "$PLATFORM" == 'windows' ]; then
    WSL_VERSION="unknown"
    WSL_NET_MODE="unknown"
    SIM_IP="unknown"

    # Kernel release: WSL1 "4.4.0-19041-Microsoft", WSL2 "...-microsoft-standard[-WSL2]"
    # (rc_wsl_version; older WSL2 kernels have no "WSL2" in the name).
    case "$(rc_wsl_version)" in
        1) WSL_VERSION="WSL1" ;;
        2) WSL_VERSION="WSL2" ;;
    esac

    # Detect networking mode and resolve simulator IP
    if [ "$WSL_VERSION" == "WSL1" ]; then
        WSL_NET_MODE="shared (WSL1)"
        SIM_IP="127.0.0.1"
    elif [ "$WSL_VERSION" == "WSL2" ]; then
        # Read default gateway
        GW_IP=$(awk '$2 == "00000000" { hex=$3; \
            printf "%d.%d.%d.%d", \
            strtonum("0x"substr(hex,7,2)), strtonum("0x"substr(hex,5,2)), \
            strtonum("0x"substr(hex,3,2)), strtonum("0x"substr(hex,1,2)) }' /proc/net/route 2>/dev/null)
        FIRST_OCTET=$(echo "$GW_IP" | cut -d. -f1)
        SECOND_OCTET=$(echo "$GW_IP" | cut -d. -f2)

        if [ "$FIRST_OCTET" == "172" ] && [ "$SECOND_OCTET" -ge 16 ] && [ "$SECOND_OCTET" -le 31 ] 2>/dev/null; then
            WSL_NET_MODE="NAT (Hyper-V gateway: ${GW_IP})"
            SIM_IP="$GW_IP"
        else
            WSL_NET_MODE="mirrored (gateway: ${GW_IP})"
            SIM_IP="127.0.0.1"
        fi
    fi

    if [ "$WSL_VERSION" == "WSL1" ]; then
        # Not a failed check (the fallback in .config lets WSL1 work), but WSL2 is required by
        # the current simulator and relay.
        check_warn "WSL environment: WSL1. RACECAR Neo needs WSL 2: in PowerShell run  wsl --set-version ${WSL_DISTRO_NAME:-<distro>} 2  (WSL 1 fallback written to .config)"
    else
        check_pass "WSL environment: ${WSL_VERSION}, networking: ${WSL_NET_MODE}"
    fi
    log_silent "  Simulator IP will resolve to: ${SIM_IP}"

    # 'racecar sim' uses the sim relay only on WSL2 in NAT mode (see racecar_tool.sh); WSL1 and
    # mirrored mode share localhost with Windows and connect directly. Same gate as the tool.
    WSLINFO_MODE=$(wslinfo --networking-mode 2>/dev/null | tr -d '\r')
    if [ "$WSL_VERSION" == "WSL2" ] && [ "$WSLINFO_MODE" == "mirrored" ]; then
        # RC27-14: the relay's notes say camera datagrams are lost in mirrored mode too, but the
        # relay is not used there by default (not verified). Tell the student their options.
        check_warn "WSL2 mirrored networking: if camera labs freeze, switch WSL to NAT (remove networkingMode=mirrored from %USERPROFILE%\\.wslconfig, then wsl --shutdown) or try RACECAR_SIM_RELAY=1 racecar sim <file> (experimental)"
    fi
    if [ "$WSL_VERSION" == "WSL2" ] && { [ "$WSLINFO_MODE" != "mirrored" ] || [ "${RACECAR_SIM_RELAY:-}" = "1" ]; }; then
        # The relay's Windows half must start and compile. With stdin closed at once, a
        # healthy relay exits 0 straight away. A failure is a warning, not a failed check:
        # 'racecar sim' falls back to the direct connection if the relay cannot start.
        # relay_wsl.py --check starts it exactly as 'racecar sim' does (no script file on the
        # \\wsl.localhost share, where PowerShell started through interop hangs).
        if RELAY_ERR=$(python3 "${SCRIPT_DIR}/sim_relay/relay_wsl.py" --check 2>&1 >/dev/null); then
            check_pass "Simulator relay starts on Windows"
        else
            check_warn "Simulator relay could not start (${RELAY_ERR:-unknown error}); 'racecar sim' will connect directly, and camera labs may freeze"
        fi
    else
        log_silent "  Simulator relay not used (${WSL_VERSION}, ${WSL_NET_MODE})"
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
# Installation summary
# ============================================================================
SETUP_END_TIME=$(date +%s)
SETUP_DURATION=$((SETUP_END_TIME - SETUP_START_TIME))
SETUP_MINUTES=$((SETUP_DURATION / 60))
SETUP_SECONDS=$((SETUP_DURATION % 60))

log ""
echo -e "\e[1;36m======================== INSTALLATION SUMMARY ========================\e[0m"
echo -e "  Platform:         \e[1m${PLATFORM}\e[0m"
echo -e "  Curriculum:       \e[1m${CURRICULUM}\e[0m"
echo -e "  Install location: \e[1m${NEO_DIR}\e[0m"
echo -e "  Log file:         \e[1m${LOG_FILE}\e[0m"
echo -e "  Duration:         \e[1m${SETUP_MINUTES}m ${SETUP_SECONDS}s\e[0m"
echo -e "\e[1;36m======================================================================\e[0m"

log_silent "======================== INSTALLATION SUMMARY ========================"
log_silent "  Platform:         ${PLATFORM}"
log_silent "  Curriculum:       ${CURRICULUM}"
log_silent "  Install location: ${NEO_DIR}"
log_silent "  Log file:         ${LOG_FILE}"
log_silent "  Duration:         ${SETUP_MINUTES}m ${SETUP_SECONDS}s"
log_silent "  Checks:           ${PASS}/${TOTAL} passed"
log_silent "======================================================================"

# Remind user to reload their shell
echo ""
if [ "$PLATFORM" == 'mac' ]; then
    echo -e "\e[1;31m##########################################################################"
    echo "##                                                                      ##"
    echo "##   Run  source ~/.zshrc  or open a new terminal to finish setup.      ##"
    echo "##                                                                      ##"
    echo -e "##########################################################################\e[0m"
else
    echo -e "\e[1;31m##########################################################################"
    echo "##                                                                      ##"
    echo "##   Run  source ~/.bashrc  or open a new terminal to finish setup.     ##"
    echo "##                                                                      ##"
    echo -e "##########################################################################\e[0m"
fi
echo ""

# How to start the simulator (RC27-15): 'racecar open_sim', and on Windows the real folder.
rc_print_sim_start "$PLATFORM" "$NEO_DIR" "${WIN_PROFILE:-}" | tee -a "$LOG_FILE"
echo ""

echo -e "\e[1;32mRACECAR Neo Setup Complete.\e[0m"

log_silent "========== SETUP LOG END =========="
