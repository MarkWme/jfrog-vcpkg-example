#!/usr/bin/env bash
# scripts/setup-env.sh
#
# One-time environment setup. Source this file (don't execute it):
#   source scripts/setup-env.sh
#
# Then build:
#   cmake --preset default
#   cmake --build build

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

# ── vcpkg ─────────────────────────────────────────────────────────────────────
# VCPKG_ROOT must point to a clone of https://github.com/microsoft/vcpkg.
# The Homebrew `vcpkg` binary is just the compiler; the ports tree comes from
# the git clone.

VCPKG_CLONE_DIR="${HOME}/vcpkg"

if [[ -z "${VCPKG_ROOT:-}" ]]; then
    if [[ -f "${VCPKG_CLONE_DIR}/scripts/buildsystems/vcpkg.cmake" ]]; then
        export VCPKG_ROOT="${VCPKG_CLONE_DIR}"
    else
        echo "vcpkg ports tree not found. Cloning (shallow)…"
        git clone --depth=1 https://github.com/microsoft/vcpkg.git "${VCPKG_CLONE_DIR}"
        export VCPKG_ROOT="${VCPKG_CLONE_DIR}"
    fi
fi

echo "VCPKG_ROOT=${VCPKG_ROOT}"

# Use Homebrew's pre-compiled binary rather than building from source
if command -v vcpkg &>/dev/null; then
    VCPKG_BIN="$(command -v vcpkg)"
else
    VCPKG_BIN="${VCPKG_ROOT}/vcpkg"
fi

export PATH="$(dirname "${VCPKG_BIN}"):${PATH}"

# ── Artifactory binary cache (optional) ───────────────────────────────────────
# Uncomment and fill in to cache compiled vcpkg packages in Artifactory.
# This dramatically speeds up CI builds once the cache is warm.
#
# export JF_URL="https://myorg.jfrog.io"
# export JF_ACCESS_TOKEN="<your-access-token>"
# export VCPKG_BINARY_SOURCES="clear;http,${JF_URL}/artifactory/vcpkg-cache/{sha},readwrite,Authorization: Bearer ${JF_ACCESS_TOKEN}"

echo "Ready. Run:"
echo "  cmake --preset default"
echo "  cmake --build build"
