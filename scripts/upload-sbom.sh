#!/usr/bin/env bash
# scripts/upload-sbom.sh
#
# Upload the app binary + SBOM to JFrog Artifactory, publish build info,
# then trigger an Xray scan.  Also runs a direct SBOM file scan.
#
# Prerequisites:
#   jf config add   (configure your JFrog Platform instance)
#
# Usage:
#   ./scripts/upload-sbom.sh <repo-name> [build-number] [server-id]
#
# Examples:
#   ./scripts/upload-sbom.sh my-cpp-local
#   ./scripts/upload-sbom.sh my-cpp-local 2.0.0
#   ./scripts/upload-sbom.sh my-cpp-local 1.0.0 my-server-id

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
BUILD_DIR="${PROJECT_ROOT}/build"
SBOM_FILE="${BUILD_DIR}/sbom.spdx.json"
BINARY="${BUILD_DIR}/jfrog-demo"

REPO="${1:-}"
BUILD_NAME="jfrog-vcpkg-demo"
BUILD_NUMBER="${2:-1.0.0}"
SERVER_ID="${3:-}"

if [[ -z "${REPO}" ]]; then
    echo "Usage: $0 <repo-name> [build-number] [server-id]" >&2
    echo "  repo-name   Artifactory generic repository to upload to" >&2
    echo "  build-number  (default: 1.0.0)" >&2
    echo "  server-id   jf CLI server ID (default: uses jf's configured default)" >&2
    exit 1
fi

if [[ ! -f "${SBOM_FILE}" ]]; then
    echo "ERROR: SBOM not found at ${SBOM_FILE}" >&2
    echo "Run: cmake --preset default && cmake --build build" >&2
    exit 1
fi

# Build --server-id flag only if a server ID was provided
SERVER_FLAG=()
[[ -n "${SERVER_ID}" ]] && SERVER_FLAG=(--server-id="${SERVER_ID}")

echo "==> Uploading artifacts to Artifactory (${REPO})..."
jf rt upload \
    "${BINARY}" \
    "${REPO}/${BUILD_NAME}/${BUILD_NUMBER}/jfrog-demo" \
    --build-name="${BUILD_NAME}" \
    --build-number="${BUILD_NUMBER}" \
    "${SERVER_FLAG[@]}"

jf rt upload \
    "${SBOM_FILE}" \
    "${REPO}/${BUILD_NAME}/${BUILD_NUMBER}/sbom.spdx.json" \
    --build-name="${BUILD_NAME}" \
    --build-number="${BUILD_NUMBER}" \
    "${SERVER_FLAG[@]}"

echo "==> Publishing build info..."
jf rt build-publish "${BUILD_NAME}" "${BUILD_NUMBER}" "${SERVER_FLAG[@]}"

echo "==> Triggering Xray build scan (checks against configured policies)..."
jf bs "${BUILD_NAME}" "${BUILD_NUMBER}" "${SERVER_FLAG[@]}"

echo ""
echo "==> Direct SBOM file scan (shows all CVEs regardless of policy)..."
jf scan "${SBOM_FILE}" "${SERVER_FLAG[@]}"
