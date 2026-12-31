# shellcheck shell=bash
# RC27-57: update.sh's self-update must never replace newer installed scripts with older ones
# from GitHub (e.g. upstream main still at 49c75ec while a student runs this branch).

# Publish a variant of the scripts under test as the "GitHub" installer:
#   old  - an update.sh without UPDATE_PROTOCOL (like 49c75ec), every file marked
#   same - same UPDATE_PROTOCOL, every file marked
_publish_installer_variant() {
    local d="$SB/src/inst_$1" f
    rm -rf "$d"; mkdir -p "$d/racecar-student"
    cp -a "$SCRIPTS_SRC" "$d/racecar-student/scripts"
    rm -rf "$d/racecar-student/scripts/.logs"
    : > "$d/racecar-student/scripts/requirements.txt"
    [ "$1" = old ] && sed -i '/^UPDATE_PROTOCOL=/d' "$d/racecar-student/scripts/update.sh"
    for f in diagnose.py racecar_tool.sh setup.sh update.sh sim_relay/relay_wsl.py; do
        echo "# UPSTREAM-$1-MARKER" >> "$d/racecar-student/scripts/$f"
    done
    _publish racecar-neo-installer main "$d"
}

# Checksums of the installer-provided scripts (local state excluded).
_scripts_sums() {
    ( cd "$SDIR" && find . -type f ! -path './.logs/*' ! -name '.config*' ! -name '.local_bashrc.sh' \
        ! -name requirements.txt -print0 | sort -z | xargs -0 sha256sum )
}

test_all_keeps_newer_scripts_when_github_is_older() {
    make_install
    _publish_installer_variant old
    _scripts_sums > "$SB/before.sums"
    run_update all --os linux
    _scripts_sums > "$SB/after.sums"
    diff "$SB/before.sums" "$SB/after.sums" || fail "update.sh all replaced newer scripts with older ones"
    assert_contains "$SB/out" "The installer scripts on GitHub are older than yours \(update protocol 0 < [0-9]+\); keeping yours"
    assert_not_contains "$SB/out" "Re-running the updated update.sh"
    assert_eq "$(lib_protocol)" 2 "(the rest of 'all' still ran)"
}

test_scripts_action_keeps_newer_scripts_when_github_is_older() {
    make_install
    _publish_installer_variant old
    _scripts_sums > "$SB/before.sums"
    run_update scripts
    _scripts_sums > "$SB/after.sums"
    diff "$SB/before.sums" "$SB/after.sums" || fail "update.sh scripts replaced newer scripts with older ones"
    assert_contains "$SB/out" "The installer scripts on GitHub are older than yours"
}

test_same_protocol_upstream_still_replaces_and_reexecs() {
    make_install
    _publish_installer_variant same
    run_update all --os linux
    assert_contains "$SDIR/diagnose.py" "UPSTREAM-same-MARKER"
    assert_contains "$SDIR/sim_relay/relay_wsl.py" "UPSTREAM-same-MARKER"
    [ "$(grep -c 'Re-running the updated update.sh' "$SB/out")" = 1 ] || fail "expected exactly one re-exec"
    assert_not_contains "$SB/out" "older than yours"
    assert_eq "$(rc)" 0
}
