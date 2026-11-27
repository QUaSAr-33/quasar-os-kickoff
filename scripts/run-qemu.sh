#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1 QEMU Launch Script
# Runs the QCOW2 image in QEMU with UEFI (OVMF) in headless/serial mode.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
QCOW2_IMAGE="${REPO_ROOT}/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2"

if [[ ! -f "${QCOW2_IMAGE}" ]]; then
    echo "ERROR: Image ${QCOW2_IMAGE} does not exist! Run scripts/build-image.sh first."
    exit 1
fi

echo "Launching QUASAR OS in QEMU with UEFI (OVMF)..."
echo "Press Ctrl+A then X to exit QEMU."

docker run --rm -it \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    qemu-system-x86_64 \
        -name "quasar-os-prototype" \
        -machine q35 \
        -accel tcg \
        -m 4096 \
        -smp 2 \
        -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
        -drive if=pflash,format=raw,file=/tmp/OVMF_VARS.fd \
        -drive file=/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2,if=virtio,format=qcow2,snapshot=on \
        -net none \
        -nographic \
        -serial mon:stdio
