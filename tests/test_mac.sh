# shellcheck shell=bash
# RC27-02: macOS setup must not depend on Homebrew's python@3.9 (disabled 2026-10-15).
# A fake macOS (uname/sw_vers/xcode-select/brew stubs) runs the real mac branch of setup.sh;
# the "installed" Python 3.9 is this machine's python3.9, hidden from PATH beforehand.

PY39_REAL=$(command -v python3.9 2>/dev/null || true)

_fake_mac_tools() {
    fake_macos 14.6.1
    hide_commands 'python3.9*' 'uname' 'sed'
    # GNU sed standing in for BSD sed (setup.sh uses: sed -i '' ...).
    printf '%s\n' '#!/bin/sh' 'if [ "$1" = "-i" ] && [ "$2" = "" ]; then shift 2; exec /bin/sed -i "$@"; fi' \
        'exec /bin/sed "$@"' > "$SB/bin/sed"
    printf '#!/bin/sh\n[ "$1" = -p ] && { echo /Library/Developer/CommandLineTools; exit 0; }\nexit 1\n' > "$SB/bin/xcode-select"
    # Homebrew as of 2026-10-15: python@3.9 is disabled.
    printf '%s\n' '#!/bin/sh' 'echo "brew $*" >> "$SB/state/brew_calls"' 'case "$*" in' \
        '  "install python@3.9") echo "Error: python@3.9 has been disabled because it is deprecated upstream! It was disabled on 2026-10-15." >&2; exit 1 ;;' \
        '  shellenv) echo "export HOMEBREW_FAKE=1" ;;' \
        '  --prefix) echo /nonexistent-brew ;;' \
        'esac' 'exit 0' > "$SB/bin/brew"
    printf '#!/bin/sh\necho "curl $*" >> "$SB/state/curl_calls"\nexit 22\n' > "$SB/bin/curl"
    chmod +x "$SB/bin/"*
}

# uv already installed: 'uv python find 3.9' answers with this machine's python3.9.
_fake_uv() {
    printf '%s\n' '#!/bin/sh' 'echo "uv $*" >> "$SB/state/uv_calls"' \
        "[ \"\$1 \$2\" = \"python find\" ] && echo '$PY39_REAL'" 'exit 0' > "$SB/bin/uv"
    chmod +x "$SB/bin/uv"
}

test_mac_setup_completes_without_brew_python39() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    make_fresh_installer
    _fake_mac_tools
    _fake_uv
    RACECAR_SKIP_SIM=1 run_setup '2\n3\n'           # 2) mac, 3) prereq
    assert_eq "$(rc)" 0 "(setup.sh exit code)"
    assert_contains "$SB/out" "checks passed"
    assert_not_contains "$SB/state/brew_calls" "install python@3.9"
    assert_contains "$SB/state/uv_calls" "python install 3.9"
    "$NEO/racecar-venv/bin/python3" -c 'import sys; assert sys.version_info[:2] == (3, 9)' || fail "racecar-venv is not Python 3.9"
    assert_file "$(venv_site)/racecar_student.pth"
    assert_contains "$HOME/.zprofile" 'shellenv'
    [ "$(grep -c shellenv "$HOME/.zprofile")" = 1 ] || fail "brew shellenv line duplicated"
}

test_mac_prefers_existing_python39() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    _fake_mac_tools
    _fake_uv
    . "$SCRIPTS_SRC/installer_common.sh"
    got=$(RACECAR_PYTHON39="$PY39_REAL" rc_provision_python39_mac 2>/dev/null)
    assert_eq "$got" "$PY39_REAL"
    assert_no_file "$SB/state/uv_calls"
}

test_mac_installs_uv_into_home_when_missing() {
    [ -n "$PY39_REAL" ] || fail "needs python3.9 on the test machine"
    _fake_mac_tools
    # The official uv installer (curl ... | sh) drops uv into $UV_INSTALL_DIR.
    _fake_uv
    mv "$SB/bin/uv" "$SB/uv-binary"
    printf '%s\n' 'mkdir -p "$UV_INSTALL_DIR"' "cp '$SB/uv-binary' \"\$UV_INSTALL_DIR/uv\"" > "$SB/uv-install.sh"
    printf '%s\n' '#!/bin/sh' 'echo "curl $*" >> "$SB/state/curl_calls"' \
        'case "$*" in *astral.sh/uv/install.sh*) cat "$SB/uv-install.sh"; exit 0 ;; esac' 'exit 22' > "$SB/bin/curl"
    chmod +x "$SB/bin/curl"
    . "$SCRIPTS_SRC/installer_common.sh"
    got=$(RACECAR_PYTHON_PROVIDER=uv rc_provision_python39_mac 2>"$SB/err")
    cat "$SB/err"
    assert_file "$HOME/.local/bin/uv"
    assert_eq "$got" "$PY39_REAL"
}

test_mac_refuses_python_pkg_with_wrong_signature() {
    _fake_mac_tools
    printf '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && echo pkg > "$2"; shift; done\nexit 0\n' > "$SB/bin/curl"
    printf '#!/bin/sh\necho "Status: signed by a developer certificate"\necho "   1. Developer ID Installer: Someone Else (XXXX)"\n' > "$SB/bin/pkgutil"
    chmod +x "$SB/bin/curl" "$SB/bin/pkgutil"
    . "$SCRIPTS_SRC/installer_common.sh"
    if RACECAR_PYTHON_PROVIDER=pkg rc_provision_python39_mac > "$SB/out" 2>&1; then fail "must refuse"; fi
    assert_contains "$SB/out" "not signed by python.org's release signer"
    assert_no_file "$SB/state/sudo_calls"
}

# RC27-83: the python.org package is accepted only when it is signed by python.org's release
# signer (for 3.9.13: Ned Deily, Apple team ID DJ3H93M7VJ) through Apple's Developer ID chain.
# pkgutil/spctl are stubs that print the given output; the package "downloads" from the curl stub.
# A refusal shows pkgutil's own output.

# _pkg_chain <leaf>: a pkgutil certificate chain (fingerprints are placeholders).
_pkg_chain() {
    printf '%s\n' '   Certificate Chain:' "    1. $1" '       Expires: 2026-05-01 00:00:00 +0000' \
        '       SHA256 Fingerprint:' '           00 11 22 33 44 55 66 77 88 99 AA BB CC DD EE FF' \
        '       ------------------------------------------------------------------------' \
        '    2. Developer ID Certification Authority' '       Expires: 2027-02-01 22:12:15 +0000' \
        '       SHA256 Fingerprint:' '           FF EE DD CC BB AA 99 88 77 66 55 44 33 22 11 00' \
        '       ------------------------------------------------------------------------' \
        '    3. Apple Root CA' '       Expires: 2035-02-09 21:40:36 +0000' \
        '       SHA256 Fingerprint:' '           0F 1E 2D 3C 4B 5A 69 78 87 96 A5 B4 C3 D2 E1 F0'
}

PY_ORG_CERT='Developer ID Installer: Ned Deily (DJ3H93M7VJ)'

# _fake_pkg_tools: pkgutil prints $SB/pkgutil.txt; spctl prints $SB/spctl.txt and exits with
# $SB/spctl.rc (default: Gatekeeper rejects); sudo (make_stubs) records 'installer -pkg ...'.
_fake_pkg_tools() {
    _fake_mac_tools
    printf '#!/bin/sh\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && echo pkg > "$2"; shift; done\nexit 0\n' > "$SB/bin/curl"
    printf '#!/bin/sh\ncat "$SB/pkgutil.txt"\n' > "$SB/bin/pkgutil"
    printf '#!/bin/sh\necho "spctl $*" >> "$SB/state/spctl_calls"\ncat "$SB/spctl.txt" >&2\nexit "$(cat "$SB/spctl.rc")"\n' > "$SB/bin/spctl"
    chmod +x "$SB/bin/curl" "$SB/bin/pkgutil" "$SB/bin/spctl"
    printf '%s: rejected\nsource=no usable signature\n' "$SB/pkg" > "$SB/spctl.txt"
    echo 3 > "$SB/spctl.rc"
}

_run_pkg_provider() {
    . "$SCRIPTS_SRC/installer_common.sh"
    RACECAR_PYTHON_PROVIDER=pkg TMPDIR="$SB" rc_provision_python39_mac > "$SB/out" 2>&1
    echo $? > "$SB/rc"
    cat "$SB/out"
}

_assert_pkg_installed() {
    assert_contains "$SB/state/sudo_calls" "installer -pkg"
    assert_contains "$SB/out" "Package signature OK"
    assert_not_contains "$SB/out" "not installing"
}

_assert_pkg_refused() { # <line of pkgutil output that must be shown, indented>
    assert_eq "$(rc)" 1 "(must refuse)"
    assert_contains "$SB/out" "not signed by python.org's release signer"
    assert_no_file "$SB/state/sudo_calls"
    assert_contains "$SB/out" "^ {4,}$1"
}

test_mac_pkg_valid_developer_id_signature_is_installed() {
    _fake_pkg_tools
    { printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' \
        '   Status: signed by a developer certificate issued by Apple for distribution' \
        '   Notarization: trusted by the Apple notary service' \
        '   Signed with a trusted timestamp on: 2022-05-17 20:43:08 +0000'
      _pkg_chain "$PY_ORG_CERT"; } > "$SB/pkgutil.txt"
    _run_pkg_provider
    _assert_pkg_installed
}

# What macOS 15.8.2 prints for python-3.9.13-macos11.pkg (GitHub's macos-15 runner, Nov 2026).
test_mac_pkg_real_python_org_3913_output_is_installed() {
    _fake_pkg_tools
    printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' \
        '   Status: signed by a developer certificate issued by Apple for distribution' \
        '   Notarization: trusted by the Apple notary service' \
        '   Signed with a trusted timestamp on: 2022-05-17 15:43:33 +0000' \
        '   Certificate Chain:' \
        '    1. Developer ID Installer: Ned Deily (DJ3H93M7VJ)' \
        '       SHA256 Fingerprint:' \
        '           19 18 C4 CF DA F7 2C 84 20 B4 33 E1 FA D1 AF 8B 00 46 1C AE 02 23 ' \
        '           F2 56 53 D2 FF 2E 08 35 30 67' \
        '       ------------------------------------------------------------------------' \
        '    2. Developer ID Certification Authority' \
        '       Expires: 2027-02-01 22:12:15 +0000' \
        '       SHA256 Fingerprint:' \
        '           7A FC 9D 01 A6 2F 03 A2 DE 96 37 93 6D 4A FE 68 09 0D 2D E1 8D 03 ' \
        '           F2 9C 88 CF B0 B1 BA 63 58 7F' \
        '       ------------------------------------------------------------------------' \
        '    3. Apple Root CA' \
        '       Expires: 2035-02-09 21:40:36 +0000' \
        '       SHA256 Fingerprint:' \
        '           B0 B1 73 0E CB C7 FF 45 05 14 2C 49 F1 29 5E 6E DA 6B CA ED 7E 2C ' \
        '           68 C5 BE 91 B5 A1 10 01 F0 24' '' > "$SB/pkgutil.txt"
    _run_pkg_provider
    _assert_pkg_installed
}

# Apple: a package with a trusted timestamp still installs after its certificate expires.
test_mac_pkg_expired_but_timestamped_signature_is_installed() {
    _fake_pkg_tools
    { printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' \
        '   Status: signed by a certificate that has since expired' \
        '   Signed with a trusted timestamp on: 2022-05-17 20:43:08 +0000'
      _pkg_chain "$PY_ORG_CERT"; } > "$SB/pkgutil.txt"
    _run_pkg_provider
    _assert_pkg_installed
}

test_mac_pkg_expired_signature_without_timestamp_is_refused() {
    _fake_pkg_tools
    { printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' \
        '   Status: signed by a certificate that has since expired'
      _pkg_chain "$PY_ORG_CERT"; } > "$SB/pkgutil.txt"
    _run_pkg_provider
    _assert_pkg_refused "Status: signed by a certificate that has since expired"
}

test_mac_pkg_unsigned_is_refused() {
    _fake_pkg_tools
    printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' '   Status: no signature' > "$SB/pkgutil.txt"
    _run_pkg_provider
    _assert_pkg_refused "Status: no signature"
    assert_contains "$SB/out" "^ {4,}.*: rejected"
}

# Same name, different Apple team: even if Gatekeeper accepts it, it is not python.org's signer.
test_mac_pkg_other_team_is_refused() {
    _fake_pkg_tools
    { printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' \
        '   Status: signed by a developer certificate issued by Apple for distribution'
      _pkg_chain 'Developer ID Installer: Ned Deily (ABCDE12345)'; } > "$SB/pkgutil.txt"
    printf '%s: accepted\nsource=Notarized Developer ID\norigin=Developer ID Installer: Ned Deily (ABCDE12345)\n' "$SB/pkg" > "$SB/spctl.txt"
    echo 0 > "$SB/spctl.rc"
    _run_pkg_provider
    _assert_pkg_refused "1\. Developer ID Installer: Ned Deily \(ABCDE12345\)"
}

# A self-made certificate with the signer's exact name is not trusted by macOS.
test_mac_pkg_self_signed_lookalike_is_refused() {
    _fake_pkg_tools
    printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' '   Status: signed by untrusted certificate' \
        '   Certificate Chain:' "    1. $PY_ORG_CERT" '       Expires: 2030-01-01 00:00:00 +0000' > "$SB/pkgutil.txt"
    _run_pkg_provider
    _assert_pkg_refused "Status: signed by untrusted certificate"
}

# Gatekeeper accepting the package without a Developer ID origin (ad-hoc/unknown) is not enough.
test_mac_pkg_refused_when_gatekeeper_names_no_developer_id_origin() {
    _fake_pkg_tools
    printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' '   Status: no signature' > "$SB/pkgutil.txt"
    printf '%s: accepted\nsource=Insufficient Context\n' "$SB/pkg" > "$SB/spctl.txt"
    echo 0 > "$SB/spctl.rc"
    _run_pkg_provider
    _assert_pkg_refused "Status: no signature"
}

# If pkgutil's report cannot be read as the signer's Developer ID chain (format change, chain not
# shown), Gatekeeper's own verdict decides: accepted, Developer ID source, that signer as origin.
test_mac_pkg_accepted_by_gatekeeper_when_pkgutil_shows_no_chain() {
    _fake_pkg_tools
    printf '%s\n' 'Package "racecar-python-3.9.13-macos11.pkg":' \
        '   Status: signed by a certificate that has since expired' > "$SB/pkgutil.txt"
    printf '%s: accepted\nsource=Notarized Developer ID\norigin=%s\n' "$SB/pkg" "$PY_ORG_CERT" > "$SB/spctl.txt"
    echo 0 > "$SB/spctl.rc"
    _run_pkg_provider
    _assert_pkg_installed
    assert_contains "$SB/state/spctl_calls" "--assess --type install"
}
