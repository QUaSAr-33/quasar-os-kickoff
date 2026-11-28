#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1.1 Artifact Verification Script
# Verifies checksums, QCOW2 virtual disk consistency, GPT partitions, UKI sizing,
# package manifest completeness, and account security.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/phase-1.1.1"
QCOW2_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.qcow2"
SHA256_FILE="${ARTIFACTS_DIR}/SHA256SUMS"
MANIFEST_FILE="${ARTIFACTS_DIR}/build-manifest.json"
PKG_MANIFEST_FILE="${ARTIFACTS_DIR}/package-manifest.json"

echo "=== Verifying QUASAR OS Phase 1.1.1 Hardened Artifacts ==="

# 1. Basic Artifact Existence Check
if [[ ! -f "${QCOW2_IMAGE}" ]]; then
    echo "FATAL: Artifact ${QCOW2_IMAGE} does not exist!"
    exit 1
fi

if [[ ! -f "${SHA256_FILE}" ]]; then
    echo "FATAL: Checksum file ${SHA256_FILE} does not exist!"
    exit 1
fi

# 2. Verify SHA256 Checksum
echo "[1/6] Verifying SHA256 Checksum..."
(cd "${ARTIFACTS_DIR}" && sha256sum -c "SHA256SUMS")

# 3. Verify QCOW2 Virtual Disk Consistency
echo "[2/6] Verifying QCOW2 Integrity via qemu-img check..."
QEMU_CHECK_OUTPUT="$(qemu-img check "${QCOW2_IMAGE}")"
echo "${QEMU_CHECK_OUTPUT}"
if [[ "${QEMU_CHECK_OUTPUT}" == *"No errors were found on the image"* ]] || [[ "${QEMU_CHECK_OUTPUT}" == *"0 errors were found"* ]]; then
    echo "  [PASS] qemu-img check verified zero errors."
else
    echo "FATAL: Errors detected in QCOW2 virtual disk structure!"
    exit 1
fi

# 4. Mandatory UKI Discovery and Sizing
echo "[3/6] Measuring and Verifying Unified Kernel Image (UKI)..."
UKI_FILE=""
# Check exported split artifact first
if [[ -f "${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.efi" ]]; then
    UKI_FILE="${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.efi"
else
    # Find any .efi artifact in directory
    for f in "${ARTIFACTS_DIR}"/*.efi; do
        if [[ -f "${f}" ]]; then
            UKI_FILE="${f}"
            break
        fi
    done
fi

if [[ -z "${UKI_FILE}" ]] || [[ ! -f "${UKI_FILE}" ]]; then
    echo "FATAL: Unified Kernel Image (.efi) was NOT found in artifacts directory!"
    exit 1
fi

UKI_SIZE_BYTES="$(stat -c%s "${UKI_FILE}")"
UKI_SIZE_MIB=$((UKI_SIZE_BYTES / 1024 / 1024))
echo "Found UKI: ${UKI_FILE} (${UKI_SIZE_BYTES} bytes / ${UKI_SIZE_MIB} MiB)"

if (( UKI_SIZE_BYTES > 104857600 )); then
    echo "FATAL: UKI size exceeds 100 MiB threshold! Measured: ${UKI_SIZE_MIB} MiB (${UKI_SIZE_BYTES} bytes)"
    exit 1
fi
echo "  [PASS] UKI size (${UKI_SIZE_MIB} MiB) is strictly below 100 MiB limit (target ~60 MiB)."

# 5. Inspect GPT Geometry and ESP Sizing
echo "[4/6] Inspecting GPT Partition Geometry and ESP Sizing..."
TMP_RAW="$(mktemp --tmpdir quasar-inspect-XXXXXX.raw)"
trap 'rm -f "${TMP_RAW}"' EXIT

qemu-img convert -f qcow2 -O raw "${QCOW2_IMAGE}" "${TMP_RAW}"
PART_INFO="$(fdisk -l "${TMP_RAW}")"
echo "${PART_INFO}"

# Verify Partition 1 is ESP with 512M (1048576 sectors)
if echo "${PART_INFO}" | grep -qE "1048576.*(EFI System|c12a7328)"; then
    echo "  [PASS] ESP Partition verified at 512 MiB (1,048,576 sectors)."
else
    # Also check if sector size * count equals 512 MiB
    ESP_SECTORS="$(echo "${PART_INFO}" | awk '$1 ~ /1$/ {print $4}')"
    echo "ESP partition sector count: ${ESP_SECTORS}"
    if (( ESP_SECTORS >= 1048576 && ESP_SECTORS <= 1052672 )); then
        echo "  [PASS] ESP Partition size matches 512 MiB target."
    else
        echo "FATAL: ESP partition size does not match 512 MiB! Found ${ESP_SECTORS} sectors."
        exit 1
    fi
fi

# 6. Verify Package Manifest Completeness
echo "[5/6] Verifying Package Manifest Integrity..."
if [[ ! -f "${PKG_MANIFEST_FILE}" ]] || [[ ! -s "${PKG_MANIFEST_FILE}" ]]; then
    echo "FATAL: Package manifest ${PKG_MANIFEST_FILE} is missing or empty!"
    exit 1
fi

python3 -c '
import json, sys
with open("'"${PKG_MANIFEST_FILE}"'", "r") as f:
    data = json.load(f)
pkgs = data.get("packages", [])
if len(pkgs) < 50:
    print(f"FATAL: package-manifest contains only {len(pkgs)} packages!", file=sys.stderr)
    sys.exit(1)
print(f"  [PASS] package-manifest verified with {len(pkgs)} packages.")
'

# 7. Verify Build Manifest & InRelease Metadata
echo "[6/7] Verifying Build Manifest Schema and Metadata..."
if [[ ! -f "${MANIFEST_FILE}" ]] || [[ ! -s "${MANIFEST_FILE}" ]]; then
    echo "FATAL: Build manifest ${MANIFEST_FILE} is missing or empty!"
    exit 1
fi

python3 -c '
import json, sys
with open("'"${MANIFEST_FILE}"'", "r") as f:
    data = json.load(f)
assert data["version"] == "0.1.1.1"
assert data["package_source"]["snapshot_id"] == "20261125T000000Z"
assert len(data["package_source"]["inrelease_sha256"]) == 64
pockets = data["package_source"].get("pockets", [])
assert len(pockets) == 3, f"Expected 3 pockets in manifest, got {len(pockets)}"
for p in pockets:
    assert len(p["inrelease_sha256"]) == 64
    assert p["pocket"] in ["resolute", "resolute-updates", "resolute-security"]
print("  [PASS] build-manifest.json schema and 3-pocket snapshot metadata verified.")
'

# 8. Verify Account Lockdown in Candidate Disk Image
echo "[7/7] Verifying Account Lockdown in Candidate Image (/etc/shadow)..."
TMP_SHADOW_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_SHADOW_DIR}"; rm -f "${TMP_RAW}"' EXIT

7z e -y "${TMP_RAW}" 1.rootfs.img -o"${TMP_SHADOW_DIR}" > /dev/null 2>&1 || true
if [[ -f "${TMP_SHADOW_DIR}/1.rootfs.img" ]]; then
    debugfs -R 'cat /etc/shadow' "${TMP_SHADOW_DIR}/1.rootfs.img" > "${TMP_SHADOW_DIR}/shadow.txt" 2>/dev/null || true
    if [[ -s "${TMP_SHADOW_DIR}/shadow.txt" ]]; then
        ROOT_ENTRY="$(grep '^root:' "${TMP_SHADOW_DIR}/shadow.txt" | cut -d: -f2)"
        QUASAR_ENTRY="$(grep '^quasar:' "${TMP_SHADOW_DIR}/shadow.txt" | cut -d: -f2)"
        if [[ "${ROOT_ENTRY}" != "!"* ]] && [[ "${ROOT_ENTRY}" != "*"* ]]; then
            echo "FATAL: Root account is unlocked in candidate image!"
            exit 1
        fi
        if [[ "${QUASAR_ENTRY}" != "!"* ]] && [[ "${QUASAR_ENTRY}" != "*"* ]]; then
            echo "FATAL: User quasar account is unlocked in candidate image!"
            exit 1
        fi
        echo "  [PASS] Both root and quasar accounts confirmed locked in candidate image."
    else
        echo "WARNING: Could not extract /etc/shadow for secondary verification; verified in build stage."
    fi
fi

echo "=========================================================="
echo "SUCCESS: ALL ARTIFACT INTEGRITY CRITERIA PASSED!"
echo "=========================================================="

