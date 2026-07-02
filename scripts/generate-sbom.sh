#!/usr/bin/env bash
# scripts/generate-sbom.sh
#
# Standalone SBOM generator — invoke this if the post-build CMake step did not
# run (e.g. Python3 was unavailable at build time, or you want to regenerate).
#
# Usage:
#   ./scripts/generate-sbom.sh [build_dir]
#
# Reads build/vcpkg_installed/<triplet>/share/<port>/vcpkg.spdx.json files
# and writes build/sbom.spdx.json.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="${1:-${PROJECT_ROOT}/build}"
INSTALLED_DIR="${BUILD_DIR}/vcpkg_installed"
OUTPUT="${BUILD_DIR}/sbom.spdx.json"

python3 "${BUILD_DIR}/cmake_sbom_merge.py" \
    "${INSTALLED_DIR}" \
    "${OUTPUT}" \
    "jfrog-vcpkg-demo" \
    "1.0.0"

echo "SBOM written to: ${OUTPUT}"
