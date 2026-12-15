# racecar-neo-installer

Instructions for RACECAR Neo installation found [here](https://docs.google.com/document/d/1WnaPee1AA4GwqgW9r1K-RrU2VonvI3ZcDkW5oSuaSaY/edit#heading=h.uxbegx6o23ro)

Template repository for native RACECAR installation (Entry Point)

For Windows 10/11 (through WSL 2), macOS 12 (Monterey) or newer, and Linux (Ubuntu 22.04 or newer)

## Prerequisites

- **Windows:** Windows 10 version 2004 (build 19041) or newer, or Windows 11, with virtualization turned on. `install.ps1` sets up WSL 2 and Ubuntu for you.
- **macOS:** macOS 12 or newer, with the Xcode Command Line Tools (`xcode-select --install`; they also provide `git`). No Homebrew and no administrator password are needed for Python.
- **Linux:** Ubuntu 22.04 or newer (including 26.04, which a plain `wsl --install` now installs) with `sudo` access (only for a few system libraries: `ffmpeg`, `libsm6`, `libxext6`, `curl`).
- `git`, to clone this repository (macOS and Linux).

You do **not** need to install Python yourself. `setup.sh` picks it by itself: on Ubuntu 24.04 it uses the system Python 3.12 (and installs `python3.12-venv` and `python3.12-tk` with apt if they are missing), so Ubuntu's security updates keep it patched; everywhere else (Ubuntu 22.04, 26.04, macOS) it installs [uv](https://docs.astral.sh/uv/) and, with it, Python 3.12 into your home folder (`~/.local/bin/uv`, `~/.local/share/uv/python`; no `sudo`, no deadsnakes PPA, no Homebrew). It then creates a dedicated virtual environment (`racecar-venv`) with the RACECAR Python packages from `racecar-student/scripts/requirements.txt`, at the tested versions in `racecar-student/scripts/constraints/py3.X.txt`.

`bash racecar-neo-installer/racecar-student/scripts/setup.sh --check` checks your computer (operating system version, WSL version, free disk space) without installing anything. `setup.sh` runs the same checks first and stops, with alternatives, on Ubuntu older than 22.04 and macOS older than 12 (RacecarSim v2.9.1+ needs macOS 12; the 2026-27 autograders need RacecarSim v2.9.4+).

## How to install Racecar Neo

Choose your curriculum first: `oneshot`, `outreach`, `prereq` or `mites` (your course's setup page names it; `setup.sh` explains each one). The examples use `prereq`.

### Windows (one command)

Download [`install.ps1`](install.ps1), open PowerShell in the folder you saved it to, and run:

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1 -Curriculum prereq
```

It checks Windows and virtualization, then sets up WSL 2 by itself: if WSL is missing it installs it (Windows asks you once to allow administrator rights) and, after the restart, continues on its own when you log in; it updates the WSL built into older Windows 10 (`wsl --update`, needed for camera windows); it makes WSL 2 the default and installs Ubuntu 24.04 if you have no Ubuntu (Ubuntu asks you to choose a user name and password); and if your Ubuntu runs on WSL 1 (older course instructions said to switch to it), it converts it to WSL 2, keeping your files. It then runs `setup.sh` inside Ubuntu without any questions, and adds **RacecarSim** to your Start menu. Run it again at any time: it only does what is still missing. Add `-WhatIf` to see every step without changing anything, and `-Python 3.12` (for example) to choose the Python version.

### macOS and Linux

```bash
git clone https://github.com/MITRacecarNeo/racecar-neo-installer.git
bash racecar-neo-installer/racecar-student/scripts/setup.sh --yes --curriculum prereq
```

Run these in the folder you want to install into (for example `~`). On Windows, you can also run them yourself in the Ubuntu (WSL) terminal instead of using `install.ps1`.

- `--yes` asks no questions. `--os auto` is the default with `--yes`: the simulator for this computer (`windows` in WSL, `mac` on macOS, `linux` on Ubuntu); `--os windows|mac|linux` chooses it.
- `--python X.Y` chooses the Python version for `racecar-venv` (default: 3.12, the system Python of Ubuntu 24.04 LTS; every version with a file in `constraints/` is supported, today 3.9 to 3.15).
- Without `--yes`, `setup.sh` asks for the operating system and curriculum in menus, as before.
- It takes about 15 minutes (longer on a slow connection: the simulator alone is about 300 MB). On Linux you may be asked for your password once (system libraries). A setup log is saved in `racecar-student/scripts/.logs/`.

Then:

1. Close and re-open your terminal (or run `source ~/.bashrc`, or `source ~/.zshrc` on macOS). This activates `racecar-venv` and loads the `racecar` command.
2. Run `racecar test` to check that the racecar tool is set up.
3. Run `racecar open_sim` to launch the simulator, then `racecar cd` and `racecar sim demo.py` to run a program in it.

Run `racecar help` for the full list of commands.

**Running `setup.sh` again is safe.** It finishes an interrupted install and never replaces what is already there: your labs, the library, the simulator, `racecar-venv` and `racecar-student/scripts/.config` are kept (use `update.sh` to update them). A second run on a complete install changes nothing.

### If something does not work

Run `racecar doctor`. It checks the simulator connection and the installation (`racecar-venv`, the library wiring, the Python packages, the relay files, your shell setup, and whether the simulator and library versions match), and prints what to do for each problem. `racecar doctor --fix` repairs the common, safe ones: the library wiring, Windows (CRLF) line endings in the racecar tool, missing Python packages and missing relay files. If the `racecar` command itself does not load, run `python3 racecar-neo-installer/racecar-student/scripts/diagnose.py --fix`. Share the output with your instructor if a problem remains.

## Updating an existing installation

**Close RacecarSim first**, then run one line. The usual upgrade is `all`: it updates the installer scripts, the simulator and the library together (they must match), and never touches your labs:

```bash
bash racecar-neo-installer/racecar-student/scripts/update.sh all
```

`update.sh all` picks the simulator for the platform you installed (pass `--os windows`, `--os mac` or `--os linux` to choose). If your `update.sh` is too old to know `all` (its menu shows no `all` option), get the new scripts once with git, then run the line above:

```bash
cd racecar-neo-installer && git fetch origin main && git checkout origin/main -- racecar-student/scripts && cd ..
```

Run `update.sh` with no arguments for a menu, or name one part:

- `all`: `scripts` + `sim` + `library` (recommended)
- `labs`: replaces your labs folder with a fresh copy for your curriculum. Your current labs are moved to `racecar-student/labs_backup_<date>` first. Example: `update.sh labs --curriculum prereq`
- `library`: replaces the RACECAR library, rewrites `racecar_student.pth` in `racecar-venv` (so `import racecar_core` works) and reinstalls `requirements.txt`
- `sim`: replaces the simulator (refuses while RacecarSim is running). Example: `update.sh sim --os windows`
- `scripts`: updates the installer scripts (including the `racecar` tool) while keeping your configuration
- `python`: moves `racecar-venv` to the default Python (3.12), or to another one with `--python X.Y` (see below)

### Moving to a newer Python

Installs made before 2027 use Python 3.9 (end of life since October 2025). They keep working: `update.sh all` never changes `racecar-venv` on its own, and only adds packages that are missing. When you are ready (close RacecarSim; it takes a few minutes and needs internet):

```bash
bash racecar-neo-installer/racecar-student/scripts/update.sh all
bash racecar-neo-installer/racecar-student/scripts/update.sh python
```

`update.sh python` creates `racecar-venv` again on the new Python with the tested packages and re-connects the library. Your labs, library and settings are not touched. If anything fails, your old `racecar-venv` is put back unchanged. Packages you installed yourself with `pip` are not carried over: their list is saved in `racecar-student/scripts/.logs/racecar-venv-python3.9-packages_<date>.txt` (`pip install -r <that file>` reinstalls them, if they exist for the new Python).

Before doing anything else, `update.sh` downloads the latest installer scripts and re-runs the new `update.sh` (`--no-self-update` skips this). At the end it prints the simulator version and the library protocol and warns loudly if they do not match. The log is in `racecar-student/scripts/.logs/`.

After updating, close and re-open your terminal to load the new `racecar` tool.

## Windows (WSL) notes

- **WSL 2 is required.** Check with `wsl -l -v` in PowerShell (VERSION column). `install.ps1` converts a WSL 1 Ubuntu to WSL 2 by itself; `setup.sh` and `diagnose.py` (run inside Ubuntu) detect WSL 1 and print the conversion command, `wsl --set-version <distro name> 2` (your files are kept). If you must stay on WSL 1, `setup.sh` (and `update.sh scripts`) write the fallback to `racecar-student/scripts/.config`: `RACECAR_SIM_IP=127.0.0.1`, and `DISPLAY=localhost:42.0` only if an X server (XLaunch/Xming, display 42) is running at that moment.

- The simulator is installed on the Windows drive at `%USERPROFILE%\RacecarNeo-Simulator` (Windows cannot load the simulator's DLLs from a WSL path). `racecar-neo-installer/RacecarNeo-Simulator` is a link to that folder.
- **No Windows Firewall rule is needed.** In WSL2's default (NAT) networking mode, `racecar sim` automatically starts a small relay that carries simulator traffic between WSL and Windows. Set `RACECAR_SIM_RELAY=0` to turn the relay off.
- **WSL2 mirrored networking** (`networkingMode=mirrored` in `%USERPROFILE%\.wslconfig`; check with `wslinfo --networking-mode`): `racecar sim` connects directly, without the relay. If camera labs freeze, switch back to NAT (remove that line, run `wsl --shutdown`, reopen Ubuntu), or try the relay with `RACECAR_SIM_RELAY=1 racecar sim <file.py>` (experimental: not yet verified in mirrored mode; if the relay cannot start, `racecar sim` falls back to the direct connection). `diagnose.py` reports the mode.
- Run simulator programs with `racecar sim`. Running a lab directly with `python3 lab.py -s` (or VS Code's Run button) skips the relay, and camera labs may freeze.
- If the simulator will not connect, run `racecar doctor` (or `python3 racecar-neo-installer/racecar-student/scripts/diagnose.py`) and share its output with your instructor.

## What does the racecar-neo-installer do?

racecar-neo-installer is a flexible and efficient way of installing the RACECAR Neo software onto your computer. The repository only contains a `scripts` folder inside a template `racecar-student` folder. Upon cloning the folder into your computer and running the `setup.sh` script, the installer will ask you to input your computer's **operating system and curriculum type**.

Then, it will **clone the simulator, library, and labs** for your platform and curriculum, **install Python (with uv) and the RACECAR Python dependencies** into a virtual environment (`racecar-venv`), and **add the `racecar` command** to your shell, setting up the Racecar Neo installation to your unique specifications.

### For maintainers: Python versions and package versions

`racecar-student/scripts/requirements.txt` lists what students need (version ranges). `racecar-student/scripts/constraints/py3.X.txt` pins the exact, tested versions for each supported Python on every platform; `setup.sh` and `update.sh` install with them, and the file marked `# racecar: default` (3.12, set by `DEFAULT` in `tools/compile_constraints.sh`) is the default Python. Regenerate them with `bash tools/compile_constraints.sh` (needs uv; raise `EXCLUDE_NEWER` in it to move to newer packages, then test). CI checks that the files are reproducible.

Since the installation process slightly varies between operating systems and types of RACECAR curriculum, the installer strives to simplify the setup process (making it less painful to go through), and make the course more accessible to those with less technical experience.

## Legacy Information

RACECAR Neo is based on RACECAR-MN (Model Neo), the course version supported between the years of 2019-2022. RACECAR-MN development is no longer ongoing and is considered to be deprecated. More on RACECAR-MN and the outdated installation process can be found here: [RACECAR-MN Installation](https://mitll-racecar-mn.readthedocs.io/en/latest/gettingStarted/computerSetup.html#)
