#!/usr/bin/env python3
"""
RACECAR Neo Connection Diagnostics

Tests the networking path between WSL2/Linux and the RacecarNeo Simulator, and checks the
installation (racecar-venv, library wiring, Python packages, relay files, shell setup).
Run this script to debug problems before launching the simulator.

Usage:
    racecar doctor [--fix]          (or: python3 diagnose.py [--fix])
    --fix  repairs safe, common problems: library wiring, Windows (CRLF) line endings, missing
           Python packages, missing relay files. Other problems are printed with what to do.
"""

import argparse
import os
import re
import socket
import subprocess
import sys

# Test hook: a directory standing in for /proc.
PROC = os.environ.get("RACECAR_PROC_DIR", "/proc")


def wsl_version():
    """0 outside WSL, 1 for WSL 1, 2 for WSL 2.

    Kernel release: WSL 1 "4.4.0-19041-Microsoft"; WSL 2 "...-microsoft-standard-WSL2"
    (older WSL 2 kernels: "4.19.x-microsoft-standard").
    """
    try:
        with open(os.path.join(PROC, "version")) as f:
            if "microsoft" not in f.read().lower():
                return 0
    except OSError:
        return 0
    try:
        with open(os.path.join(PROC, "sys", "kernel", "osrelease")) as f:
            release = f.read()
    except OSError:
        return 2
    if "wsl2" in release.lower() or "microsoft-standard" in release.lower():
        return 2
    if "Microsoft" in release:
        return 1
    return 2


def resolve_sim_ip():
    """Resolve the simulator IP using the same logic as racecar_core_sim.py."""
    env_ip = os.environ.get("RACECAR_SIM_IP")
    if env_ip:
        return env_ip, "RACECAR_SIM_IP env var"

    # Check if we are running in WSL2
    is_wsl2 = False
    try:
        with open(os.path.join(PROC, "version")) as f:
            is_wsl2 = "microsoft" in f.read().lower()
    except OSError:
        pass

    if not is_wsl2:
        return "127.0.0.1", "localhost (not WSL2)"

    # In WSL2: read default gateway from /proc/net/route
    try:
        with open("/proc/net/route") as f:
            for line in f:
                fields = line.strip().split()
                if fields[1] == "00000000":
                    hex_ip = fields[2]
                    ip = ".".join(
                        str(int(hex_ip[i : i + 2], 16)) for i in range(6, -1, -2)
                    )
                    # Hyper-V NAT gateways live in 172.16.0.0/12
                    first_octet = int(hex_ip[6:8], 16)
                    second_octet = int(hex_ip[4:6], 16)
                    if first_octet == 172 and 16 <= second_octet <= 31:
                        return ip, "WSL2 NAT mode (Hyper-V gateway)"
                    # Gateway outside Hyper-V range — likely mirrored mode
                    return "127.0.0.1", "WSL2 mirrored mode (localhost)"
    except (OSError, IndexError, ValueError):
        pass

    return "127.0.0.1", "fallback (localhost)"


def check_ping(ip):
    """Test ICMP ping to the simulator host."""
    try:
        result = subprocess.run(
            ["ping", "-c", "1", "-W", "2", ip],
            capture_output=True,
            timeout=5,
        )
        return result.returncode == 0
    except Exception:
        return False


def check_udp_port(ip, port):
    """Test UDP send/receive on a specific port."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.settimeout(2)
        # Send a connect packet (Header.connect=1, version=1)
        s.sendto(b"\x01\x01", (ip, port))
        send_ok = True
        try:
            data, addr = s.recvfrom(8)
            response = (addr, data.hex())
        except socket.timeout:
            response = None
        s.close()
        return send_ok, response
    except Exception as e:
        return False, str(e)


def check_local_bind():
    """Test that we can bind a local UDP socket."""
    try:
        s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
        s.bind(("0.0.0.0", 0))
        addr = s.getsockname()
        s.close()
        return True, addr
    except Exception as e:
        return False, str(e)


def relay_applies():
    """Whether 'racecar sim' uses the sim relay here (same gate as racecar_tool.sh).

    Returns (applies, reason). By default the relay is used only on WSL2 in NAT mode; WSL1
    and mirrored mode share localhost with Windows and connect directly.
    RACECAR_SIM_RELAY=0 disables it; RACECAR_SIM_RELAY=1 also uses it in mirrored mode.
    """
    if os.environ.get("RACECAR_SIM_RELAY", "") == "0":
        return False, "disabled by RACECAR_SIM_RELAY=0"
    if os.environ.get("RACECAR_SIM_IP"):
        return False, "RACECAR_SIM_IP is set explicitly"
    if wsl_version() != 2:
        return False, "not running in WSL2"
    if wsl_networking_mode() == "mirrored":
        if os.environ.get("RACECAR_SIM_RELAY", "") == "1":
            return True, "WSL2 mirrored networking, forced by RACECAR_SIM_RELAY=1"
        return False, "WSL2 mirrored networking"
    return True, "WSL2 NAT networking"


def wsl_networking_mode():
    """'nat', 'mirrored', ... from wslinfo; '' when unknown (older WSL supports NAT only)."""
    try:
        return subprocess.run(
            ["wslinfo", "--networking-mode"],
            capture_output=True,
            text=True,
            timeout=5,
        ).stdout.strip()
    except Exception:
        return ""


MIRRORED_ADVICE = [
    "    WSL2 mirrored networking: camera datagrams between WSL and Windows may be lost, and",
    "    'racecar sim' does not use the relay here by default. If camera labs freeze:",
    "      - switch WSL to NAT: remove networkingMode=mirrored from %USERPROFILE%\\.wslconfig,",
    "        run 'wsl --shutdown' in PowerShell and reopen Ubuntu; or",
    "      - try the relay anyway (experimental, not yet verified in mirrored mode):",
    "        RACECAR_SIM_RELAY=1 racecar sim <file.py>",
]


INTEROP_HINT = (
    "Windows programs cannot be started from this Ubuntu (WSL interop is off). In PowerShell"
    " run 'wsl --shutdown', reopen Ubuntu and try again; if it persists, run in Ubuntu:"
    " echo ':WSLInterop:M::MZ::/init:PF' | sudo tee /proc/sys/fs/binfmt_misc/register"
)


def check_relay():
    """Check that the relay's Windows half starts and compiles.

    Runs relay_wsl.py --check, which starts the Windows half exactly as 'racecar sim' does
    (as -EncodedCommand: PowerShell started through WSL interop hangs running a script file
    from the \\\\wsl.localhost share). With stdin closed, a healthy relay exits 0 at once.
    """
    scripts = os.path.dirname(os.path.abspath(__file__))
    relay = os.path.join(scripts, "sim_relay", "relay_wsl.py")
    if not os.path.isfile(relay) or not os.path.isfile(
        os.path.join(scripts, "sim_relay", "relay_win.ps1")
    ):
        return False, f"relay files missing ({os.path.dirname(relay)}); run update.sh scripts"
    try:
        result = subprocess.run(
            [sys.executable, relay, "--check"],
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=45,
        )
    except Exception as e:
        return False, str(e)
    if result.returncode == 0:
        return True, None
    detail = (result.stderr or result.stdout).strip().splitlines()
    detail = detail[-1] if detail else f"exit code {result.returncode}"
    if "Exec format error" in detail:
        detail += ". " + INTEROP_HINT
    return False, detail


def check_wsl_adapter():
    """Get the WSL network adapter name from Windows."""
    try:
        result = subprocess.run(
            [
                "powershell.exe",
                "-Command",
                "Get-NetAdapter -IncludeHidden | "
                "Where-Object { $_.Name -like '*WSL*' } | "
                "Format-Table Name,Status -AutoSize",
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        return result.stdout.strip() if result.stdout.strip() else None
    except FileNotFoundError:
        return None
    except Exception:
        return None


# ---------------------------------------------------------------------------------------------
# [7] Installation checks ('racecar doctor'). With --fix, safe and common problems are repaired:
# the library wiring (racecar_student.pth), Windows line endings in the racecar tool and its
# config, missing Python packages and missing relay files. Anything riskier stays an instruction.
# ---------------------------------------------------------------------------------------------
SCRIPTS = os.path.dirname(os.path.abspath(__file__))
RACECAR_DIR = os.path.dirname(SCRIPTS)
NEO_DIR = os.path.dirname(RACECAR_DIR)
UPDATE = 'bash "%s"' % os.path.join(SCRIPTS, "update.sh")
SETUP = 'bash "%s"' % os.path.join(SCRIPTS, "setup.sh")
RELAY_DIR = "racecar-student/scripts/sim_relay"
RELAY_FILES = ("relay_wsl.py", "relay_win.ps1")


def venv_python():
    for name in ("python3", "python"):
        path = os.path.join(NEO_DIR, "racecar-venv", "bin", name)
        if os.access(path, os.X_OK):
            return path
    return None


def run_quiet(cmd, timeout=900):
    """(exit code, stdout + stderr) of a command run from /, never raising."""
    try:
        r = subprocess.run(
            cmd,
            cwd="/",
            stdin=subprocess.DEVNULL,
            capture_output=True,
            text=True,
            timeout=timeout,
        )
        return r.returncode, (r.stdout + r.stderr).rstrip()  # keep leading spaces (git status)
    except Exception as e:  # missing program, timeout
        return 1, str(e)


def run_common(function, *args):
    """Runs a helper from installer_common.sh (the code setup.sh and update.sh use)."""
    script = '. "$0" && ' + function + ' "$@"'
    common = os.path.join(SCRIPTS, "installer_common.sh")
    return run_quiet(["bash", "-c", script, common] + list(args))


def requirement_names():
    names = []
    try:
        with open(os.path.join(SCRIPTS, "requirements.txt")) as f:
            for line in f:
                m = re.match(r"\s*([A-Za-z0-9][A-Za-z0-9._-]*)", line.split("#", 1)[0])
                if m:
                    names.append(m.group(1))
    except OSError:
        pass
    return names


def missing_requirements(py):
    names = requirement_names()
    if not names:
        return []
    code = (
        "import sys\n"
        "from importlib import metadata\n"
        "for n in sys.argv[1:]:\n"
        "    try:\n"
        "        metadata.version(n)\n"
        "    except metadata.PackageNotFoundError:\n"
        "        print(n)\n"
    )
    rc, out = run_quiet([py, "-c", code] + names)
    return out.split() if rc == 0 else names


def pth_status(py):
    """(path of racecar_student.pth or None, whether it points at this library)."""
    rc, site = run_quiet([py, "-c", "import sysconfig; print(sysconfig.get_paths()['purelib'])"])
    if rc != 0 or not os.path.isdir(site):
        return None, False
    pth = os.path.join(site, "racecar_student.pth")
    try:
        with open(pth) as f:
            return pth, f.read().strip() == os.path.join(RACECAR_DIR, "library")
    except OSError:
        return pth, False


def strip_cr(path):
    with open(path, "rb") as f:
        data = f.read()
    with open(path, "wb") as f:  # rewrite in place: same file, same permissions
        f.write(data.replace(b"\r\n", b"\n").replace(b"\r", b"\n"))


def relay_restorable():
    """True when git can put the relay files back without touching any other script."""
    rc, tracked = run_quiet(["git", "-C", NEO_DIR, "ls-files", "--", RELAY_DIR])
    if rc != 0 or not all(RELAY_DIR + "/" + f in tracked.split() for f in RELAY_FILES):
        return False
    rc, status = run_quiet(
        ["git", "-C", NEO_DIR, "status", "--porcelain", "--", "racecar-student/scripts"]
    )
    changed = [l for l in status.splitlines() if l.strip() and not l.startswith("??")]
    return rc == 0 and all(l[3:].startswith(RELAY_DIR + "/") for l in changed)


def shell_wired():
    found = False
    for path in ("~/.bashrc", "~/.zshrc"):
        try:
            with open(os.path.expanduser(path)) as f:
                found = found or "# RACECAR_ALIASES" in f.read()
        except OSError:
            pass
    return found and os.path.isfile(os.path.join(SCRIPTS, ".local_bashrc.sh"))


def check_install(fix):
    """Prints [7] and returns the problems still open, each with what to do."""
    issues = []
    print(f"[7] Installation ({NEO_DIR}):")

    def ok(text):
        print("    OK      " + text)

    def fixed(text):
        print("    FIXED   " + text)

    def problem(text, todo):
        print("    PROBLEM " + text)
        issues.append(f"{text}: {todo}")

    # Line endings: bash cannot even load a racecar_tool.sh with CRLF line endings.
    crlf = []
    for name in ("racecar_tool.sh", ".config", ".local_bashrc.sh"):
        try:
            with open(os.path.join(SCRIPTS, name), "rb") as f:
                if b"\r" in f.read():
                    crlf.append(name)
        except OSError:
            pass
    for name in crlf:
        if fix:
            strip_cr(os.path.join(SCRIPTS, name))
            fixed(f"Windows (CRLF) line endings removed from {name}")
        else:
            problem(
                f"{name} has Windows (CRLF) line endings",
                "run 'racecar doctor --fix' (if the racecar command does not load: "
                f"python3 {os.path.abspath(__file__)} --fix)",
            )
    if not crlf:
        ok("line endings of racecar_tool.sh, .config and .local_bashrc.sh")

    # Simulator relay files ('racecar sim' on Windows).
    missing = [f for f in RELAY_FILES if not os.path.isfile(os.path.join(SCRIPTS, "sim_relay", f))]
    if not missing:
        ok("simulator relay files")
    elif fix and relay_restorable() and run_quiet(
        ["git", "-C", NEO_DIR, "checkout", "--", RELAY_DIR]
    )[0] == 0:
        fixed("simulator relay files restored from the installer's git checkout")
    else:
        problem(f"simulator relay files missing ({', '.join(missing)})", f"run: {UPDATE} scripts")

    # racecar-venv: missing or broken means reinstalling Python, which is not done here.
    py = venv_python()
    rc, version = run_quiet([py, "-c", "import platform; print(platform.python_version())"]) if py else (1, "")
    if rc != 0:
        problem(
            f"racecar-venv is missing or broken ({os.path.join(NEO_DIR, 'racecar-venv')})",
            f"run: {SETUP} --yes  (it only adds what is missing and never changes your labs)",
        )
        return issues
    ok(f"racecar-venv (Python {version})")

    # Library wiring: racecar_student.pth puts library/ on racecar-venv's sys.path.
    if not os.path.isdir(os.path.join(RACECAR_DIR, "library")):
        problem("the RACECAR library folder is missing", f"run: {UPDATE} library")
    else:
        pth, good = pth_status(py)
        if good:
            ok("library wired into racecar-venv (racecar_student.pth)")
        elif fix and pth:
            with open(pth, "w") as f:
                f.write(os.path.join(RACECAR_DIR, "library") + "\n")
            fixed(f"library wired into racecar-venv ({pth})")
        else:
            problem(
                "racecar_student.pth is missing or points elsewhere, so 'import racecar_core' fails",
                "run 'racecar doctor --fix'",
            )

    # Python packages from requirements.txt.
    missing = missing_requirements(py)
    if missing and fix:
        print("    ...     installing missing Python packages: " + " ".join(missing))
        rc, out = run_common("rc_install_requirements", NEO_DIR, SCRIPTS)
        still = missing_requirements(py)
        if rc == 0 and not still:
            fixed("Python packages installed: " + " ".join(missing))
        else:
            print("\n".join("            " + line for line in out.splitlines()[-5:]))
        missing = still
    if missing:
        problem(
            "Python packages missing from racecar-venv: " + " ".join(missing),
            f"run 'racecar doctor --fix' (needs internet), or: {UPDATE} library",
        )
    else:
        ok("Python packages from requirements.txt")

    if not issues:
        if run_quiet([py, "-c", "import racecar_core, racecar_utils"])[0] == 0:
            ok("import racecar_core, racecar_utils")
        else:
            problem("'import racecar_core, racecar_utils' fails in racecar-venv", f"run: {UPDATE} library")

    # Reported only: shell startup wiring, simulator/library versions.
    if shell_wired():
        ok("new terminals load racecar-venv and the racecar tool")
    else:
        problem("new terminals do not load the racecar tool", f"run: {UPDATE} scripts")
    if run_common("rc_version_check", NEO_DIR, RACECAR_DIR)[0] == 0:
        ok("simulator and library versions match")
    else:
        problem(
            "the simulator and library versions do not match (or are unknown)",
            f"close RacecarSim, then run: {UPDATE} all",
        )
    return issues


def main():
    parser = argparse.ArgumentParser(description="RACECAR Neo diagnostics (racecar doctor).")
    parser.add_argument("--fix", action="store_true", help="repair safe, common problems")
    args = parser.parse_args()

    print("=== RACECAR Neo Connection Diagnostics ===")
    print()

    issues = []

    # 0. WSL version: RACECAR Neo needs WSL 2 on Windows
    wsl = wsl_version()
    if wsl == 2:
        print("[0] WSL: WSL 2 (required for RACECAR Neo): OK")
    elif wsl == 1:
        distro = os.environ.get("WSL_DISTRO_NAME") or "<distro name from wsl -l -v>"
        print("[0] WSL: WSL 1. RACECAR Neo needs WSL 2 (the simulator only accepts programs on")
        print("    the same computer or in WSL 2, and WSL 1 has no WSLg for camera windows).")
        print(f"    Convert (your files are kept): close Ubuntu, then in PowerShell run")
        print(f"        wsl --set-version {distro} 2")
        print("    If you must stay on WSL 1, you need RACECAR_SIM_IP=127.0.0.1 and an X server")
        print("    (XLaunch, display 42) with DISPLAY=localhost:42.0; update.sh scripts writes them.")
        issues.append(f"WSL 1: convert with 'wsl --set-version {distro} 2' in PowerShell")
        if not os.environ.get("RACECAR_SIM_IP"):
            issues.append(
                "WSL 1 without RACECAR_SIM_IP=127.0.0.1: the library may send to your router"
                " instead of the simulator"
            )
        if not os.environ.get("DISPLAY"):
            issues.append("WSL 1 without DISPLAY: camera windows (cv2.imshow) cannot open")

    # 1. Resolve simulator IP
    sim_ip, ip_source = resolve_sim_ip()
    print(f"[1] Simulator IP: {sim_ip} (source: {ip_source})")
    if sim_ip == "127.0.0.1" and ip_source == "fallback (localhost)":
        issues.append(
            "Could not detect WSL2 gateway — if on WSL2, the simulator may not connect."
        )

    # 2. Ping test
    if check_ping(sim_ip):
        print(f"[2] Ping to {sim_ip}: OK")
    else:
        print(f"[2] Ping to {sim_ip}: FAILED (may be normal if ICMP is blocked)")

    # 3. UDP send test
    for port in [5064, 5065]:
        send_ok, response = check_udp_port(sim_ip, port)
        if send_ok:
            print(f"[3] UDP send to {sim_ip}:{port}: OK (packet sent)")
            if response:
                addr, data = response
                print(f"    Response from {addr}: {data} (simulator is running!)")
            else:
                print(f"    No response (expected if simulator is not running)")
        else:
            print(f"[3] UDP send to {sim_ip}:{port}: FAILED ({response})")
            issues.append(f"Cannot send UDP to port {port}")

    # 4. Local UDP bind
    bind_ok, bind_info = check_local_bind()
    if bind_ok:
        print(f"[4] Local UDP bind: OK (bound to {bind_info[0]}:{bind_info[1]})")
    else:
        print(f"[4] Local UDP bind: FAILED ({bind_info})")
        issues.append("Cannot bind local UDP socket")

    # 5. Simulator relay (WSL2 NAT only; replaces the old Windows Firewall rule)
    applies, reason = relay_applies()
    mirrored = wsl_version() == 2 and wsl_networking_mode() == "mirrored"
    if not applies:
        print(f"[5] Simulator relay: not used ({reason})")
        if mirrored:
            print("\n".join(MIRRORED_ADVICE))
    else:
        if mirrored:
            print("\n".join(MIRRORED_ADVICE))
        relay_ok, relay_err = check_relay()
        if relay_ok:
            print(
                "[5] Simulator relay: OK ('racecar sim' connects via 127.0.0.1;"
                " no firewall rule needed)"
            )
        else:
            print(f"[5] Simulator relay: FAILED ({relay_err})")
            issues.append(
                "Simulator relay cannot start — 'racecar sim' will connect directly"
                " and camera labs may freeze"
            )

    # 6. WSL adapter info
    adapter_info = check_wsl_adapter()
    if adapter_info:
        print(f"[6] WSL network adapter:")
        for line in adapter_info.splitlines():
            if line.strip():
                print(f"    {line}")
    else:
        print("[6] WSL network adapter: N/A (not running in WSL2)")

    # 7. Installation (racecar doctor); --fix repairs the safe problems
    issues.extend(check_install(args.fix))

    # Summary
    print()
    if not issues:
        print("=== No issues detected ===")
        print(
            "If the simulator still won't connect, make sure it is running on the host"
        )
        print("and try running: racecar sim demo.py")
    else:
        print(f"=== {len(issues)} potential issue(s) found ===")
        for i, issue in enumerate(issues, 1):
            print(f"  {i}. {issue}")
        print()
        print("Share this output with your instructor for help.")

    return 0 if not issues else 1


if __name__ == "__main__":
    sys.exit(main())
