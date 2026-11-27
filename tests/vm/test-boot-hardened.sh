#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1.1 Automated Boot Test Runner
# Wraps test_boot_interactive.py and verifies master image immutability.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/phase-1.1.1"
QCOW2_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.qcow2"

echo "=== QUASAR OS Phase 1.1.1 Automated Boot Test ==="
echo "Artifact: ${QCOW2_IMAGE}"

if [[ ! -f "${QCOW2_IMAGE}" ]]; then
    echo "ERROR: Artifact ${QCOW2_IMAGE} does not exist!"
    exit 1
fi

PRE_CHECKSUM="$(sha256sum "${QCOW2_IMAGE}" | awk '{print $1}')"
echo "Pre-boot SHA256 Checksum: ${PRE_CHECKSUM}"

# Run interactive python test harness
python3 "${REPO_ROOT}/tests/vm/test_boot_interactive.py"

POST_CHECKSUM="$(sha256sum "${QCOW2_IMAGE}" | awk '{print $1}')"
echo "Post-boot SHA256 Checksum: ${POST_CHECKSUM}"

if [[ "${PRE_CHECKSUM}" != "${POST_CHECKSUM}" ]]; then
    echo "ERROR: Master QCOW2 image was mutated during boot test!"
    exit 1
fi

echo "Master image immutability confirmed: Checksum unchanged."
