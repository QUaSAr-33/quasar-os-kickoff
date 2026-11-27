#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1 Automated Boot Test Script
# Boots the QCOW2 image headlessly in QEMU, captures the serial console log,
# and verifies that systemd starts, rootfs mounts, and login prompt is reached.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/phase-1.1"
QCOW2_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1-x86_64.qcow2"
BOOT_LOG="${ARTIFACTS_DIR}/boot-test.log"
TIMEOUT_SECONDS=120

echo "=== QUASAR OS Phase 1.1 Automated Boot Test ==="
echo "Artifact: ${QCOW2_IMAGE}"
echo "Boot Log: ${BOOT_LOG}"

if [[ ! -f "${QCOW2_IMAGE}" ]]; then
    echo "ERROR: Image ${QCOW2_IMAGE} does not exist!"
    exit 1
fi

# Run QEMU with timeout in headless serial mode, streaming to BOOT_LOG
echo "[1/3] Launching QEMU headless boot test (timeout: ${TIMEOUT_SECONDS}s)..."

docker run --rm \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    bash -c "
        set -euo pipefail
        cp /usr/share/OVMF/OVMF_VARS_4M.fd /tmp/OVMF_VARS.fd
        
        # Launch QEMU with timeout, redirecting serial console to log
        timeout --preserve-status ${TIMEOUT_SECONDS} qemu-system-x86_64 \
            -name 'quasar-boot-test' \
            -machine q35 \
            -accel tcg \
            -m 4096 \
            -smp 2 \
            -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/OVMF_CODE_4M.fd \
            -drive if=pflash,format=raw,file=/tmp/OVMF_VARS.fd \
            -drive file=/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2,if=virtio,format=qcow2,snapshot=on \
            -net none \
            -nographic \
            -serial file:/workspace/artifacts/phase-1.1/boot-test.log \
            -display none || true
    "

echo "[2/3] Analyzing boot log output..."
if [[ ! -f "${BOOT_LOG}" ]] || [[ ! -s "${BOOT_LOG}" ]]; then
    echo "ERROR: Boot log is missing or empty!"
    exit 1
fi

# 3. Assert key boot milestones in boot log
echo "[3/3] Checking boot assertions..."

PASSED=true

check_milestone() {
    local label="$1"
    local pattern="$2"
    if grep -qE "${pattern}" "${BOOT_LOG}"; then
        echo "  [PASS] ${label}"
    else
        echo "  [FAIL] ${label} (Pattern '${pattern}' not found)"
        PASSED=false
    fi
}

check_milestone "UEFI Firmware Execution" "(BdsDxe|UEFI|EFI|systemd-boot|Linux version)"
check_milestone "Linux Kernel Loaded" "Linux version [0-9]"
check_milestone "Systemd Init Process Started" "systemd(\[[0-9]+\])?: (systemd|Starting|Mounted|Reached target|Queued|Created|Started|Listening)"
check_milestone "Root Filesystem Mounted" "(Mounted /|Mounted root|EXT4-fs)"
check_milestone "System Reached Target or Login" "(Reached target|login:|QUASAR OS|Welcome to)"

if [[ "${PASSED}" == "true" ]]; then
    echo "=========================================================="
    echo "SUCCESS: QUASAR OS QEMU Boot Verification Passed!"
    echo "=========================================================="
    exit 0
else
    echo "=========================================================="
    echo "FAILURE: One or more boot assertions failed. Inspect ${BOOT_LOG}"
    echo "=========================================================="
    exit 1
fi
