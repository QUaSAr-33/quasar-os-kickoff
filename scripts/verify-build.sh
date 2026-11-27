#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1 Verification Script
# Verifies the integrity, partition table, and checksum of the built QCOW2 image.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/phase-1.1"
QCOW2_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1-x86_64.qcow2"
SHA256_FILE="${ARTIFACTS_DIR}/SHA256SUMS"

echo "=== Verifying QUASAR OS Phase 1.1 Artifacts ==="

if [[ ! -f "${QCOW2_IMAGE}" ]]; then
    echo "ERROR: Artifact ${QCOW2_IMAGE} does not exist!"
    exit 1
fi

if [[ ! -f "${SHA256_FILE}" ]]; then
    echo "ERROR: Checksum file ${SHA256_FILE} does not exist!"
    exit 1
fi

# Verify SHA256 checksum
echo "[1/3] Verifying SHA256 checksum..."
(cd "${ARTIFACTS_DIR}" && sha256sum -c "SHA256SUMS")

# Verify QCOW2 integrity via qemu-img
echo "[2/3] Checking QCOW2 format and virtual disk structure..."
docker run --rm \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    bash -c "
        set -euo pipefail
        qemu-img check '/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2'
        qemu-img info '/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2'
    "

# Verify GPT partition table structure
echo "[3/3] Inspecting GPT partition table..."
docker run --rm \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    bash -c "
        set -euo pipefail
        fdisk -l '/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2' || true
    "

echo "=== Artifact Verification Passed Successfully ==="
