# shellcheck shell=bash
# RC27-74: dependencies are installed with the tested versions in constraints/py3.X.txt
# (tools/compile_constraints.sh: uv pip compile --universal --no-build). The Python whose lock file
# is marked "# racecar: default" is the default (3.12), else the newest one; a legacy (3.9)
# racecar-venv keeps its packages.
# In the sandbox the tested Pythons are 3.9 (legacy) and 3.10 (helpers.sh: test_constraints).

_native_linux() { fake_proc "Linux version 6.8.0-49-generic" "6.8.0-49-generic"; }

# A uv that also keeps a copy of the constraints file it was given.
_uv_keeping_constraints() {
    make_fake_uv "$SB/uv-real"
    printf '%s\n' '#!/bin/sh' 'prev=""; for a in "$@"; do [ "$prev" = -c ] && cp "$a" "$SB/state/constraints_used"; prev=$a; done' \
        'exec "$SB/uv-real" "$@"' > "$SB/bin/uv"
    chmod +x "$SB/bin/uv"
}

test_default_is_the_newest_tested_python_and_its_lock_is_used() {
    make_fresh_installer
    fake_os_release ubuntu 24.04 noble
    _native_linux
    run_setup '' --yes --curriculum prereq
    assert_contains "$SB/out" "All [0-9]+ checks passed"
    "$NEO/racecar-venv/bin/python3" -c 'import sys; assert sys.version_info[:2] == (3, 10)' || fail "default is not 3.10"
    assert_contains "$SB/state/uv_calls" "pip install --python .* -r $SDIR/requirements.txt -c $SDIR/constraints/py3.10.txt"
}

test_marked_default_wins_over_the_newest_python() {
    local d="$SB/scripts-marker"
    mkdir -p "$d/constraints"
    printf '# lock
numpy==1.26.2
' > "$d/constraints/py3.9.txt"
    printf '# lock
# racecar: default (new installs use this Python)
numpy==2.0.0
' > "$d/constraints/py3.10.txt"
    printf '# lock
numpy==2.1.0
' > "$d/constraints/py3.11.txt"
    . "$SCRIPTS_SRC/installer_common.sh"
    assert_eq "$(rc_default_python "$d")" "3.10"
    assert_eq "$(rc_resolve_python "$d")" "3.10"
    assert_eq "$(rc_resolve_python "$d" 3.11)" "3.11"
    sed -i '/racecar: default/d' "$d/constraints/py3.10.txt"     # no marker: the newest, as before
    assert_eq "$(rc_default_python "$d")" "3.11"
}

test_untested_python_is_refused_before_any_change() {
    make_fresh_installer
    run_setup '' --yes --os linux --curriculum prereq --python 3.8
    assert_eq "$(rc)" 2
    assert_contains "$SB/out" "Python 3.8 is not tested with RACECAR Neo. Choose one of: 3.9 3.10 \(default 3.10\)"
    assert_no_file "$NEO/RacecarNeo-Simulator"
}

test_legacy_venv_keeps_its_packages_but_a_new_one_is_locked() {
    make_install                                     # racecar-venv on Python 3.9 (legacy)
    . "$SCRIPTS_SRC/installer_common.sh"
    SDIR_TEST="$SDIR"
    rc_install_requirements "$NEO" "$SDIR_TEST" >/dev/null 2>&1
    assert_contains "$SB/state/uv_calls" "pip install --python .* -r $SDIR/requirements.txt$"
    : > "$SB/state/uv_calls"
    rc_install_requirements "$NEO" "$SDIR_TEST" fresh >/dev/null 2>&1
    assert_contains "$SB/state/uv_calls" "-c $SDIR/constraints/py3.9.txt$"
}

test_mac_leaves_the_opencv_pin_to_pip() {
    make_install
    fake_macos 14.6.1
    _uv_keeping_constraints
    printf 'numpy==1.26.2\nopencv-python==4.8.1.78\n' >> "$SDIR/constraints/py3.9.txt"
    . "$SCRIPTS_SRC/installer_common.sh"
    rc_install_requirements "$NEO" "$SDIR" fresh >/dev/null 2>&1
    assert_contains "$SB/state/constraints_used" "^numpy==1.26.2$"
    assert_not_contains "$SB/state/constraints_used" "opencv-python"
    [ -z "$(ls "${TMPDIR:-/tmp}"/racecar-constraints.* 2>/dev/null)" ] || fail "temporary constraints file left behind"
}

# The real files in the repository.
test_repository_lock_files_cover_every_requirement() {
    local f v names
    names=$(grep -v '^#' "$SCRIPTS_SRC/requirements.txt" | sed 's/[=<>~!].*//' | xargs -n1 | sort -u | xargs)
    assert_eq "$names" "ipywidgets jupyterlab matplotlib numpy opencv-python pandas scipy" "(names the post-checks read)"
    # Every requirement has a version operator before any ';' marker.
    if grep -v '^#' "$SCRIPTS_SRC/requirements.txt" | grep -v '^[[:space:]]*$' | grep -qv '^[A-Za-z0-9._-]* *[=<>~!]'; then
        fail "a requirements.txt line has no version operator"
    fi
    v=$(ls "$SCRIPTS_SRC"/constraints/py3.*.txt | wc -l)
    [ "$v" -ge 2 ] || fail "expected lock files for several Pythons"
    for f in "$SCRIPTS_SRC"/constraints/py3.*.txt; do
        for n in $names; do
            grep -q "^${n}==" "$f" || fail "$(basename "$f") does not pin $n"
        done
        assert_not_contains "$f" "file://|/home/|/mnt/|[A-Z]:\\\\"
    done
    . "$SCRIPTS_SRC/installer_common.sh"
    # The shipped default is Python 3.12, the system Python of Ubuntu 24.04 LTS (marked in its file).
    assert_eq "$(rc_resolve_python "$SCRIPTS_SRC")" "3.12"
    assert_eq "$(grep -l '^# racecar: default' "$SCRIPTS_SRC"/constraints/py3.*.txt | wc -l | tr -d ' ')" "1"
    if rc_python_is_legacy "$SCRIPTS_SRC" 3.12; then fail "the default Python must not be legacy"; fi
    rc_python_is_legacy "$SCRIPTS_SRC" 3.9 || fail "3.9 must be legacy (existing installs keep their packages)"
}

# RC27-103: the course's chapter 5 code imports scipy (scipy.optimize.curve_fit, scipy.integrate.quad).
test_every_lock_file_pins_scipy_for_the_course_code() {
    local f
    for f in "$SCRIPTS_SRC"/constraints/py3.*.txt; do
        grep -q '^scipy==' "$f" || fail "$(basename "$f") has no scipy"
    done
    # Python 3.9 keeps the scipy the course has used since 2023 (fix/mathisi-2027: scipy == 1.10).
    assert_contains "$SCRIPTS_SRC/constraints/py3.9.txt" "^scipy==1\.10\.0 ; python_full_version < '3\.10'$"
}
