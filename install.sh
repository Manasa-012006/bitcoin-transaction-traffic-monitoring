#!/usr/bin/env bash
#
# Offline installer for Trinetra (SIH26146).
#
# Target: clean Ubuntu 24.04 LTS with no network connection.
# Ubuntu 24.04 is chosen deliberately -- it ships Python 3.12 in the base image,
# so no PPA (and therefore no network) is needed to get a supported interpreter.
#
# Usage:  ./install.sh && make demo

set -euo pipefail

cd "$(dirname "$0")"

# --- options -----------------------------------------------------------------
# Dev tools are installed by default. They are already in the wheelhouse, they
# cost about 30 MB, and without them `make verify` cannot run on the target --
# which turns "the tests pass" from something a judge can check into something
# they have to believe.
WITH_DEV=1
for arg in "$@"; do
    case "$arg" in
        --no-dev) WITH_DEV=0 ;;
        -h|--help)
            echo "usage: ./install.sh [--no-dev]"
            echo "  --no-dev   skip pytest and ruff (runtime only)"
            exit 0
            ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

RED=$'\033[31m'; GREEN=$'\033[32m'; YELLOW=$'\033[33m'; RESET=$'\033[0m'
ok()   { echo "${GREEN}[ ok ]${RESET} $*"; }
warn() { echo "${YELLOW}[warn]${RESET} $*"; }
die()  { echo "${RED}[fail]${RESET} $*" >&2; exit 1; }

echo "Trinetra offline installer"
echo "=========================="

# --- interpreter -------------------------------------------------------------
PYTHON=""
for candidate in python3.12 python3.11 python3; do
    if command -v "$candidate" >/dev/null 2>&1; then
        version=$("$candidate" -c 'import sys; print("%d.%d" % sys.version_info[:2])')
        major=${version%%.*}; minor=${version##*.}
        if [ "$major" -eq 3 ] && [ "$minor" -ge 11 ]; then
            PYTHON="$candidate"
            break
        fi
    fi
done
[ -n "$PYTHON" ] || die "need Python 3.11 or newer (Ubuntu 24.04 ships 3.12; 22.04 ships 3.10 and will not work)"
ok "interpreter: $PYTHON ($($PYTHON --version 2>&1))"

$PYTHON -c 'import venv' 2>/dev/null || die "python3-venv is missing (apt install python3-venv, needs a network)"

# --- dependencies ------------------------------------------------------------
if [ -d wheelhouse ] && [ -n "$(find wheelhouse -name '*.whl' -print -quit)" ]; then
    ok "wheelhouse found -- installing with no network"
    INSTALL_ARGS=(--no-index --find-links=wheelhouse/)
else
    warn "no wheelhouse; falling back to PyPI (THIS REQUIRES A NETWORK)"
    warn "build one first with: ./scripts/build_wheelhouse.sh"
    INSTALL_ARGS=()
fi

echo "==> creating virtual environment"
$PYTHON -m venv .venv

echo "==> installing dependencies"
.venv/bin/python -m pip install --quiet "${INSTALL_ARGS[@]}" --upgrade pip

# setuptools and wheel must be installed explicitly, before the editable
# install. Python 3.12 dropped setuptools from ensurepip, so a fresh venv has no
# build backend at all -- and `--no-build-isolation` uses the *current*
# environment's backend rather than fetching one. Without this, the editable
# install fails offline with "Cannot import 'setuptools.build_meta'", which is
# precisely what it did on the first real clean-machine test.
.venv/bin/python -m pip install --quiet "${INSTALL_ARGS[@]}" setuptools wheel

.venv/bin/python -m pip install --quiet "${INSTALL_ARGS[@]}" -r requirements.txt
.venv/bin/python -m pip install --quiet "${INSTALL_ARGS[@]}" --no-build-isolation -e .
ok "runtime dependencies installed"

if [ "$WITH_DEV" -eq 1 ] && [ -f requirements-dev.txt ]; then
    if .venv/bin/python -m pip install --quiet "${INSTALL_ARGS[@]}" \
            -r requirements-dev.txt 2>/dev/null; then
        ok "dev tools installed -- 'make verify' will run here"
    else
        warn "dev tools unavailable in this wheelhouse; runtime install is complete"
    fi
fi

# --- bundled data ------------------------------------------------------------
if [ -f data/geoip/dbip-city-lite.mmdb ]; then
    ok "GeoIP databases present"
else
    warn "GeoIP databases missing -- see data/geoip/MANIFEST.txt"
    warn "geo and ASN features will be unavailable until they are in place"
fi

if [ -f frontend/dist/index.html ]; then
    ok "dashboard build present"
else
    warn "frontend/dist is missing -- the API will run but serve no dashboard"
fi

echo
ok "install complete"
echo
echo "  next:  make info     # confirm the environment"
echo "         make demo     # build the pipeline and serve the dashboard"
