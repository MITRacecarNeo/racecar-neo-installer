#!/usr/bin/env bash
# Regenerates racecar-student/scripts/constraints/py3.X.txt: the tested versions of every package
# racecar-venv gets, one file per supported Python. Each file is resolved by uv for every platform
# at once (--universal: Linux and WSL on x86_64/aarch64, macOS on arm64/x86_64), from wheels only
# (--no-build), with nothing published after EXCLUDE_NEWER, so running this again gives the same
# files. A Python is only listed when its resolution has wheels on all four platforms. DEFAULT is the
# Python new installs get (marked "# racecar: default" in its file); without it, the newest listed.
#
#   bash tools/compile_constraints.sh           regenerate the files
#   bash tools/compile_constraints.sh --check   exit 1 if a file is out of date (CI)
#
# Needs uv (https://docs.astral.sh/uv/) and access to PyPI. To move to newer packages, raise
# EXCLUDE_NEWER, run this, then test setup.sh on every Python listed.
set -eu

PYTHONS="3.9 3.10 3.11 3.12 3.13 3.14 3.15"
LEGACY="3.9"   # existing installs keep their packages: update.sh only adds missing ones
DEFAULT="3.12" # new installs: the system Python of Ubuntu 24.04 LTS
EXCLUDE_NEWER="2026-11-27T00:00:00Z"
PLATFORMS="x86_64-manylinux_2_28 aarch64-manylinux_2_28 aarch64-apple-darwin x86_64-apple-darwin"

cd "$(dirname "$0")/../racecar-student/scripts"
UV="${UV:-uv}"
CHECK=false
[ "${1:-}" = --check ] && CHECK=true
OUT=constraints
$CHECK && OUT=$(mktemp -d)
mkdir -p "$OUT"
rc=0

compile() { # python-version extra-args...
    local v="$1"; shift
    "$UV" pip compile requirements.txt --python-version "$v" --no-build --exclude-newer "$EXCLUDE_NEWER" \
        --no-annotate --quiet "$@"
}

for v in $PYTHONS; do
    ok=true
    for p in $PLATFORMS; do
        if ! compile "$v" --python-platform "$p" -o /dev/null; then
            echo "Python $v: no wheels-only resolution for $p; not listed." >&2
            ok=false
        fi
    done
    $ok || { rm -f "$OUT/py$v.txt"; continue; }
    {
        echo "# Tested versions for racecar-venv on Python $v (all platforms). Generated: do not edit."
        echo "# Regenerate with: bash tools/compile_constraints.sh (EXCLUDE_NEWER=$EXCLUDE_NEWER)"
        case " $LEGACY " in
            *" $v "*) echo "# racecar: legacy (an existing racecar-venv on this Python keeps its packages)" ;;
        esac
        [ "$v" = "$DEFAULT" ] && echo "# racecar: default (new installs use this Python)"
        compile "$v" --universal --no-header
    } > "$OUT/py$v.txt.new"
    mv "$OUT/py$v.txt.new" "$OUT/py$v.txt"
    echo "Python $v: $OUT/py$v.txt ($(grep -c '==' "$OUT/py$v.txt") packages)"
done

if $CHECK; then
    if ! diff -r constraints "$OUT"; then
        echo "constraints/ is out of date: run bash tools/compile_constraints.sh" >&2
        rc=1
    fi
    rm -rf "$OUT"
fi
exit $rc
