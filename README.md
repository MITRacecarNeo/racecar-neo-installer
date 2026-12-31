# racecar-neo-installer

Instructions for RACECAR Neo installation found [here](https://docs.google.com/document/d/1WnaPee1AA4GwqgW9r1K-RrU2VonvI3ZcDkW5oSuaSaY/edit#heading=h.uxbegx6o23ro)

Template repository for native RACECAR installation (Entry Point)

For Windows 10/11 (through WSL 2), macOS 12 (Monterey) or newer, and Linux (Ubuntu 22.04 or newer)

## Prerequisites

- **Windows:** WSL2 with an Ubuntu distribution, 22.04 or newer (the course uses Ubuntu 22.04: `wsl --install -d Ubuntu-22.04`; a plain `wsl --install` now installs Ubuntu 26.04, which also works, see Linux). Run every command below in the **WSL (Ubuntu) terminal**, not PowerShell or Command Prompt.
- **macOS:** macOS 12 or newer and an administrator account (setup installs Homebrew and the Xcode Command Line Tools if they are missing). Homebrew no longer provides Python 3.9 (`python@3.9` was disabled on 2026-10-15), so setup uses a `python3.9` you already have, or installs one with [uv](https://docs.astral.sh/uv/) into your home folder, or (if that fails) the python.org 3.9.13 universal2 installer.
- **Linux:** Ubuntu 22.04 or newer with `sudo` access. Setup installs Python 3.9, with tkinter (`python3.9-tk`), from the deadsnakes PPA (Ubuntu 22.04 and 24.04). Where apt cannot install Python 3.9 from that PPA (for example Ubuntu 26.04 on most 64-bit PCs: its apt reads the PPA's `amd64v3` package list, which has no Python 3.9), setup does not add the PPA and installs Python 3.9 with [uv](https://docs.astral.sh/uv/) into your home folder instead, as on macOS. `setup.sh --check` tells you when it will use uv.
- `git`, to clone this repository.

`bash racecar-neo-installer/racecar-student/scripts/setup.sh --check` checks these requirements (operating system version, WSL version, free disk space) without installing anything. `setup.sh` runs the same checks first and stops, with alternatives, on Ubuntu older than 22.04 (Python 3.9 is no longer available there), on Ubuntu where neither the deadsnakes PPA nor uv can provide Python 3.9 (for example no internet access to astral.sh), and macOS older than 12 (RacecarSim v2.9.1+ needs macOS 12; the 2026-27 autograders need RacecarSim v2.9.4+).

You do **not** need to install Python yourself. `setup.sh` installs Python 3.9 and creates a dedicated virtual environment (`racecar-venv`) with all of the RACECAR Python dependencies from `racecar-student/scripts/requirements.txt`.

## How to install Racecar Neo

1. `cd` into the folder that you want to install your project files in (on Windows, a folder in your WSL home directory, such as `~`)
2. run the command `git clone https://github.com/MITRacecarNeo/racecar-neo-installer.git`
3. run the command `bash racecar-neo-installer/racecar-student/scripts/setup.sh`
    - Follow the prompts to select your operating system (`windows`, `mac`, or `linux`) and your course curriculum (`oneshot`, `outreach`, `prereq`, or `mites`; the menu explains each one; choose the one your course names)
    - Wait ~15 minutes as the libraries and dependencies install. You may be asked for your password.
    - Review the post-setup checks at the end. A setup log is saved in `racecar-student/scripts/.logs/`.
4. Close and re-open your terminal (or run `source ~/.bashrc`, or `source ~/.zshrc` on macOS). This activates `racecar-venv` and loads the `racecar` command.
5. Verify the installation:
    - run `racecar test` to check that the racecar tool is set up
    - run `racecar open_sim` to launch the simulator, then run `racecar cd` and `racecar sim demo.py` to run a program in it

Run `racecar help` for the full list of commands.

> **Do not re-run `setup.sh` on an existing installation.** It will stop if it detects one. To reinstall, delete the entire `racecar-neo-installer` folder and start again from step 2.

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

Before doing anything else, `update.sh` downloads the latest installer scripts and re-runs the new `update.sh` (`--no-self-update` skips this). At the end it prints the simulator version and the library protocol and warns loudly if they do not match. The log is in `racecar-student/scripts/.logs/`.

After updating, close and re-open your terminal to load the new `racecar` tool.

## Windows (WSL) notes

- **WSL 2 is required.** Check with `wsl -l -v` in PowerShell (VERSION column). `setup.sh` and `diagnose.py` detect WSL 1 and print the conversion command, `wsl --set-version <distro name> 2` (your files are kept). If you must stay on WSL 1, `setup.sh` (and `update.sh scripts`) write the fallback to `racecar-student/scripts/.config`: `RACECAR_SIM_IP=127.0.0.1`, and `DISPLAY=localhost:42.0` only if an X server (XLaunch/Xming, display 42) is running at that moment.

- The simulator is installed on the Windows drive at `%USERPROFILE%\RacecarNeo-Simulator` (Windows cannot load the simulator's DLLs from a WSL path). `racecar-neo-installer/RacecarNeo-Simulator` is a link to that folder.
- **No Windows Firewall rule is needed.** In WSL2's default (NAT) networking mode, `racecar sim` automatically starts a small relay that carries simulator traffic between WSL and Windows. Set `RACECAR_SIM_RELAY=0` to turn the relay off.
- **WSL2 mirrored networking** (`networkingMode=mirrored` in `%USERPROFILE%\.wslconfig`; check with `wslinfo --networking-mode`): `racecar sim` connects directly, without the relay. If camera labs freeze, switch back to NAT (remove that line, run `wsl --shutdown`, reopen Ubuntu), or try the relay with `RACECAR_SIM_RELAY=1 racecar sim <file.py>` (experimental: not yet verified in mirrored mode; if the relay cannot start, `racecar sim` falls back to the direct connection). `diagnose.py` reports the mode.
- Run simulator programs with `racecar sim`. Running a lab directly with `python3 lab.py -s` (or VS Code's Run button) skips the relay, and camera labs may freeze.
- If the simulator will not connect, run `python3 racecar-neo-installer/racecar-student/scripts/diagnose.py` and share its output with your instructor.

## What does the racecar-neo-installer do?

racecar-neo-installer is a flexible and efficient way of installing the RACECAR Neo software onto your computer. The repository only contains a `scripts` folder inside a template `racecar-student` folder. Upon cloning the folder into your computer and running the `setup.sh` script, the installer will ask you to input your computer's **operating system and curriculum type**.

Then, it will **clone the simulator, library, and labs** for your platform and curriculum, **install Python 3.9 and the RACECAR Python dependencies** into a virtual environment (`racecar-venv`), and **add the `racecar` command** to your shell, setting up the Racecar Neo installation to your unique specifications.

Since the installation process slightly varies between operating systems and types of RACECAR curriculum, the installer strives to simplify the setup process (making it less painful to go through), and make the course more accessible to those with less technical experience.

## Legacy Information

RACECAR Neo is based on RACECAR-MN (Model Neo), the course version supported between the years of 2019-2022. RACECAR-MN development is no longer ongoing and is considered to be deprecated. More on RACECAR-MN and the outdated installation process can be found here: [RACECAR-MN Installation](https://mitll-racecar-mn.readthedocs.io/en/latest/gettingStarted/computerSetup.html#)
