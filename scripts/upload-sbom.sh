#!/usr/bin/env bash
# scripts/upload-sbom.sh
#
# Upload the app binary + SBOM to JFrog Artifactory, publish build info,
# trigger an Xray scan, then create a signed Release Bundle that packages
# both artifacts together with cryptographic integrity.
#
# Prerequisites:
#   jf config add   (configure your JFrog Platform instance)
#   A GPG signing key pair configured in Artifactory (Administration →
#     Signing Keys) — the default key is used if --signing-key is not set.
#
# Usage:
#   ./scripts/upload-sbom.sh <repo-name> [build-number] [server-id] [signing-key]
#
# Examples:
#   ./scripts/upload-sbom.sh my-cpp-local
#   ./scripts/upload-sbom.sh my-cpp-local 2.0.0
#   ./scripts/upload-sbom.sh my-cpp-local 1.0.0 my-server-id
#   ./scripts/upload-sbom.sh my-cpp-local 1.0.0 my-server-id my-signing-key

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
SIGNING_KEY="${4:-}"

if [[ -z "${REPO}" ]]; then
    echo "Usage: $0 <repo-name> [build-number] [server-id] [signing-key]" >&2
    echo "  repo-name    Artifactory generic repository to upload to" >&2
    echo "  build-number (default: 1.0.0)" >&2
    echo "  server-id    jf CLI server ID (default: uses jf's configured default)" >&2
    echo "  signing-key  GPG key name in Artifactory (default: platform default key)" >&2
    exit 1
fi

if [[ ! -f "${SBOM_FILE}" ]]; then
    echo "ERROR: SBOM not found at ${SBOM_FILE}" >&2
    echo "Run: cmake --preset default && cmake --build build" >&2
    exit 1
fi

# Build optional flag strings rather than arrays to avoid bash 3.2 (macOS)
# empty-array expansion errors under set -u.
SERVER_ARG=""
[[ -n "${SERVER_ID}" ]] && SERVER_ARG="--server-id=${SERVER_ID}"

SIGNING_KEY_ARG=""
[[ -n "${SIGNING_KEY}" ]] && SIGNING_KEY_ARG="--signing-key=${SIGNING_KEY}"

# ── 1. Upload artifacts ───────────────────────────────────────────────────────
echo "==> Uploading artifacts to Artifactory (${REPO})..."
jf rt upload \
    "${BINARY}" \
    "${REPO}/${BUILD_NAME}/${BUILD_NUMBER}/jfrog-demo" \
    --build-name="${BUILD_NAME}" \
    --build-number="${BUILD_NUMBER}" \
    ${SERVER_ARG}

jf rt upload \
    "${SBOM_FILE}" \
    "${REPO}/${BUILD_NAME}/${BUILD_NUMBER}/sbom.spdx.json" \
    --build-name="${BUILD_NAME}" \
    --build-number="${BUILD_NUMBER}" \
    ${SERVER_ARG}

# ── 2. Publish build info ─────────────────────────────────────────────────────
echo "==> Publishing build info..."
jf rt build-publish "${BUILD_NAME}" "${BUILD_NUMBER}" ${SERVER_ARG}

# ── 3. Xray scans ────────────────────────────────────────────────────────────
echo "==> Triggering Xray build scan (checks against configured policies)..."
jf bs "${BUILD_NAME}" "${BUILD_NUMBER}" ${SERVER_ARG}

echo ""
echo "==> Direct SBOM file scan (shows all CVEs regardless of policy)..."
jf scan "${SBOM_FILE}" ${SERVER_ARG}

# ── 4. Release Bundle ─────────────────────────────────────────────────────────
# Creates a signed Release Bundle from the published build info, packaging
# the binary and SBOM together with a cryptographic signature for integrity.
# The bundle provides an immutable, verifiable unit that can be promoted
# through environments (dev → staging → prod) or distributed to edge nodes.
echo ""
echo "==> Creating Release Bundle ${BUILD_NAME}/${BUILD_NUMBER}..."

BUILDS_SPEC=$(mktemp)
trap 'rm -f "${BUILDS_SPEC}"' EXIT

cat > "${BUILDS_SPEC}" << EOF
{
  "builds": [
    {
      "name": "${BUILD_NAME}",
      "number": "${BUILD_NUMBER}"
    }
  ]
}
EOF

jf rbc "${BUILD_NAME}" "${BUILD_NUMBER}" \
    --builds="${BUILDS_SPEC}" \
    ${SIGNING_KEY_ARG} \
    --sync \
    ${SERVER_ARG}

echo ""
echo "Done."
echo "  Build info:      <host>/ui/builds/${BUILD_NAME}/${BUILD_NUMBER}"
echo "  Xray results:    <host>/ui/scans-list/builds-scans/${BUILD_NAME}/"
echo "  Release Bundle:  <host>/ui/release-lifecycle"
