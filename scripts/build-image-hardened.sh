#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1.1 Hardened Native Build Script
# Executes mkosi within the disposable CI runner environment with root privileges,
# then restores unprivileged ownership for subsequent verification steps.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/phase-1.1.1"
LOG_FILE="${ARTIFACTS_DIR}/build.log"
BUILD_DIR="${REPO_ROOT}/images/build"

mkdir -p "${ARTIFACTS_DIR}" "${BUILD_DIR}/cache" "${BUILD_DIR}/build" "${BUILD_DIR}/pkgcache"
exec > >(tee -a "${LOG_FILE}") 2>&1

echo "=========================================================="
echo "QUASAR OS — Phase 1.1.1 Hardened Build Execution"
echo "Date: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "Host Kernel: $(uname -r)"
echo "Host Architecture: $(uname -m)"
echo "Artifact Directory: ${ARTIFACTS_DIR}"
echo "=========================================================="

# 1. Run mkosi build with sudo inside disposable runner VM with bounded retries for transient network errors
echo "[1/4] Running native mkosi build inside disposable runner VM..."

# Record mkosi version
echo "[-] Recording mkosi version..."
sudo mkosi --version

# Run mkosi summary strictly without error suppression; fail immediately if configuration parsing fails
echo "[-] Inspecting resolved mkosi configuration and directory paths..."
MKOSI_SUMMARY="$(sudo mkosi -C "${REPO_ROOT}/images/mkosi" summary 2>&1)"
echo "${MKOSI_SUMMARY}"

# Strictly assert that the summary reports Snapshot=20261125T000000Z
echo "[-] Verifying snapshot configuration in mkosi summary..."
if ! echo "${MKOSI_SUMMARY}" | grep -qiE "Snapshot[:=]\s*20261125T000000Z"; then
    echo "FATAL: mkosi summary did not report Snapshot 20261125T000000Z!" >&2
    echo "Actual summary snapshot line: $(echo "${MKOSI_SUMMARY}" | grep -i 'Snapshot' || echo 'none')" >&2
    exit 1
fi
echo "  [PASS] mkosi summary confirmed Snapshot=20261125T000000Z."

# Strictly assert that repository components are correct (universe, no release pocket names)
echo "[-] Verifying repository components in mkosi summary..."
if ! echo "${MKOSI_SUMMARY}" | grep -qiE "Repositories[:=]\s*universe"; then
    echo "FATAL: mkosi summary did not report correct repository components (expected 'universe')!" >&2
    echo "Actual summary repositories line: $(echo "${MKOSI_SUMMARY}" | grep -i 'Repositories' || echo 'none')" >&2
    exit 1
fi
if echo "${MKOSI_SUMMARY}" | grep -qiE "(resolute-updates|resolute-security)"; then
    echo "FATAL: mkosi summary contains invalid release pocket names in Repositories!" >&2
    exit 1
fi
echo "  [PASS] mkosi summary confirmed repository components: universe."

MAX_ATTEMPTS=3
ATTEMPT=1
BUILD_SUCCESS=0

while [[ ${ATTEMPT} -le ${MAX_ATTEMPTS} ]]; do
    echo "[-] Executing mkosi build (attempt ${ATTEMPT} of ${MAX_ATTEMPTS})..."
    ATTEMPT_LOG="${ARTIFACTS_DIR}/build-attempt-${ATTEMPT}.log"
    
    # Run mkosi with --force (to allow overwriting output artifacts) and --wipe-build-dir
    # (to wipe incomplete/dirty rootfs state from BuildDirectory after an interrupted package installation).
    # PackageCacheDirectory (pkgcache) resides outside BuildDirectory and is preserved across retries.
    BUILD_EXIT=0
    sudo mkosi -C "${REPO_ROOT}/images/mkosi" --debug --force --wipe-build-dir build 2>&1 | tee "${ATTEMPT_LOG}" || BUILD_EXIT=$?
    
    # Restore ownership of artifacts and build directories to runner user immediately
    CURRENT_UID="$(id -u)"
    CURRENT_GID="$(id -g)"
    sudo chown -R "${CURRENT_UID}:${CURRENT_GID}" "${ARTIFACTS_DIR}" "${BUILD_DIR}"
    
    if [[ ${BUILD_EXIT} -eq 0 ]]; then
        echo "  [PASS] mkosi build succeeded on attempt ${ATTEMPT}."
        BUILD_SUCCESS=1
        break
    fi
    
    echo "WARNING: mkosi build failed with exit code ${BUILD_EXIT} on attempt ${ATTEMPT}."
    
    if [[ ${ATTEMPT} -ge ${MAX_ATTEMPTS} ]]; then
        echo "FATAL: mkosi build failed after ${MAX_ATTEMPTS} attempts. Exhausted retry allowance."
        break
    fi
    
    # Inspect attempt log for recognized transient errors
    # HTTP 5xx (503 Service Unavailable, 502, 504), connection timeouts, connection resets, DNS resolution failures
    TRANSIENT_MATCH="$(grep -iE "(HTTP/[0-9.]+ 50[0-9]|503 Service Unavailable|502 Bad Gateway|504 Gateway Timeout|500 Internal Server Error|Connection timed out|Operation timed out|Cannot initiate the connection to|Could not connect to|Connection reset by peer|Temporary failure resolving)" "${ATTEMPT_LOG}" | head -n 3 || true)"
    
    if [[ -n "${TRANSIENT_MATCH}" ]]; then
        BACKOFF_SECONDS=$(( ATTEMPT * 15 ))
        echo "[-] Detected recognized transient network error:"
        echo "${TRANSIENT_MATCH}" | sed 's/^/    /'
        echo "[-] Package cache in ${BUILD_DIR}/pkgcache is preserved. Backing off for ${BACKOFF_SECONDS}s before attempt $((ATTEMPT + 1))..."
        sleep "${BACKOFF_SECONDS}"
        ATTEMPT=$(( ATTEMPT + 1 ))
    else
        echo "FATAL: mkosi build failure does not match recognized transient network errors."
        echo "FATAL: Non-transient failure detected. Aborting retries to prevent masking permanent defects."
        break
    fi
done

if [[ ${BUILD_SUCCESS} -ne 1 ]]; then
    echo "FATAL: mkosi build was not successful. Aborting pipeline."
    exit 1
fi

RAW_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.raw"
QCOW2_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.qcow2"

if [[ ! -f "${RAW_IMAGE}" ]]; then
    echo "FATAL: Raw image ${RAW_IMAGE} was not generated by mkosi!"
    exit 1
fi

# 2. Extract and Validate Package Manifest & Account States
echo "[2/4] Extracting package manifest and inspecting account security state..."
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

# Extract rootfs partition from raw disk image
if ! 7z e -y "${RAW_IMAGE}" 1.rootfs.img -o"${TMP_DIR}" > /dev/null; then
    echo "FATAL: Failed to extract rootfs partition (1.rootfs.img) from ${RAW_IMAGE}!"
    exit 1
fi

if [[ ! -f "${TMP_DIR}/1.rootfs.img" ]]; then
    echo "FATAL: Partition image 1.rootfs.img not found after extraction!"
    exit 1
fi

# Extract and verify /etc/shadow
debugfs -R 'cat /etc/shadow' "${TMP_DIR}/1.rootfs.img" > "${TMP_DIR}/shadow.txt" 2>/dev/null || true
if [[ ! -s "${TMP_DIR}/shadow.txt" ]]; then
    echo "FATAL: Failed to read /etc/shadow from root partition!"
    exit 1
fi

# Assert locked accounts in /etc/shadow
echo "[-] Verifying account security state in /etc/shadow..."
ROOT_LINE="$(grep '^root:' "${TMP_DIR}/shadow.txt" || true)"
QUASAR_LINE="$(grep '^quasar:' "${TMP_DIR}/shadow.txt" || true)"

if [[ -z "${ROOT_LINE}" ]]; then
    echo "FATAL: root entry missing from /etc/shadow!"
    exit 1
fi

ROOT_HASH="$(echo "${ROOT_LINE}" | cut -d: -f2)"
if [[ "${ROOT_HASH}" != "!"* ]] && [[ "${ROOT_HASH}" != "*"* ]]; then
    echo "FATAL SECURITY DEFECT: Root account is NOT locked! Hash: ${ROOT_HASH}"
    exit 1
fi
echo "  [PASS] Root account is strictly locked (${ROOT_HASH})"

if [[ -z "${QUASAR_LINE}" ]]; then
    echo "FATAL: quasar entry missing from /etc/shadow!"
    exit 1
fi

QUASAR_HASH="$(echo "${QUASAR_LINE}" | cut -d: -f2)"
if [[ "${QUASAR_HASH}" != "!"* ]] && [[ "${QUASAR_HASH}" != "*"* ]]; then
    echo "FATAL SECURITY DEFECT: User quasar account has a static/unlocked password in image! Hash: ${QUASAR_HASH}"
    exit 1
fi
echo "  [PASS] User quasar account is strictly locked on disk (${QUASAR_HASH})"

# Extract dpkg status
debugfs -R 'cat /var/lib/dpkg/status' "${TMP_DIR}/1.rootfs.img" > "${TMP_DIR}/dpkg-status.txt" 2>/dev/null || true
if [[ ! -s "${TMP_DIR}/dpkg-status.txt" ]]; then
    echo "FATAL: /var/lib/dpkg/status is missing or empty in rootfs!"
    exit 1
fi

python3 -c '
import json, sys

status_file = "'"${TMP_DIR}"'/dpkg-status.txt"
packages = []
with open(status_file, "r", encoding="utf-8", errors="replace") as f:
    content = f.read()

blocks = content.strip().split("\n\n")
for block in blocks:
    pkg, ver, arch, status = None, None, None, None
    for line in block.split("\n"):
        if line.startswith("Package: "):
            pkg = line.split(": ", 1)[1].strip()
        elif line.startswith("Version: "):
            ver = line.split(": ", 1)[1].strip()
        elif line.startswith("Architecture: "):
            arch = line.split(": ", 1)[1].strip()
        elif line.startswith("Status: "):
            status = line.split(": ", 1)[1].strip()
    if pkg and ver and status and "installed" in status:
        packages.append({"package": pkg, "version": ver, "architecture": arch or "amd64"})

if len(packages) < 20:
    print(f"FATAL: Extracted only {len(packages)} packages (minimum 20 expected)!", file=sys.stderr)
    sys.exit(1)

packages.sort(key=lambda x: x["package"])
out_file = "'"${ARTIFACTS_DIR}"'/package-manifest.json"
with open(out_file, "w", encoding="utf-8") as f:
    json.dump({
        "product": "QUASAR OS",
        "milestone": "Phase 1.1.1 Hardened",
        "count": len(packages),
        "packages": packages
    }, f, indent=2)
print(f"PASS: Successfully extracted {len(packages)} installed packages to package-manifest.json")
'

# 3. Convert Raw Disk to QCOW2 Format
echo "[3/4] Converting raw GPT disk image to QCOW2 format..."
qemu-img convert -f raw -O qcow2 -c "${RAW_IMAGE}" "${QCOW2_IMAGE}"
rm -f "${RAW_IMAGE}"

# 4. Generate Reproducibility Metadata & Build Manifest
echo "[4/4] Obtaining signed InRelease digests and writing build-manifest.json..."
SNAPSHOT_BASE="https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/dists"
RESOLUTE_INRELEASE_SHA256="$(curl -s "${SNAPSHOT_BASE}/resolute/InRelease" | sha256sum | awk '{print $1}')"
UPDATES_INRELEASE_SHA256="$(curl -s "${SNAPSHOT_BASE}/resolute-updates/InRelease" | sha256sum | awk '{print $1}')"
SECURITY_INRELEASE_SHA256="$(curl -s "${SNAPSHOT_BASE}/resolute-security/InRelease" | sha256sum | awk '{print $1}')"

if [[ -z "${RESOLUTE_INRELEASE_SHA256}" ]] || [[ ${#RESOLUTE_INRELEASE_SHA256} -ne 64 ]] || \
   [[ -z "${UPDATES_INRELEASE_SHA256}" ]] || [[ ${#UPDATES_INRELEASE_SHA256} -ne 64 ]] || \
   [[ -z "${SECURITY_INRELEASE_SHA256}" ]] || [[ ${#SECURITY_INRELEASE_SHA256} -ne 64 ]]; then
    echo "FATAL: Failed to obtain valid InRelease SHA256 digests for all 3 snapshot pockets!" >&2
    exit 1
fi

echo "  [PASS] Verified InRelease digests for all 3 pockets on snapshot 20261125T000000Z:"
echo "    - resolute:          ${RESOLUTE_INRELEASE_SHA256}"
echo "    - resolute-updates:  ${UPDATES_INRELEASE_SHA256}"
echo "    - resolute-security: ${SECURITY_INRELEASE_SHA256}"

QCOW2_SIZE="$(stat -c%s "${QCOW2_IMAGE}")"
QCOW2_SHA256="$(sha256sum "${QCOW2_IMAGE}" | awk '{print $1}')"

cat << EOF > "${ARTIFACTS_DIR}/build-manifest.json"
{
  "product": "QUASAR OS",
  "version": "0.1.1.1",
  "milestone": "Phase 1.1.1 Foundation Hardening",
  "distribution": "Ubuntu 26.04 LTS (Resolute)",
  "architecture": "x86-64",
  "build_timestamp": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')",
  "source_revision": "${GITHUB_SHA:-$(git rev-parse HEAD 2>/dev/null || echo 'unknown')}",
  "builder_environment": {
    "isolation": "disposable-github-actions-vm",
    "engine": "native-mkosi-sudo",
    "mkosi_version": "$(mkosi --version 2>/dev/null || echo 'mkosi')",
    "qemu_version": "$(qemu-system-x86_64 --version | head -n1 2>/dev/null || echo 'qemu')",
    "kernel": "$(uname -r)"
  },
  "package_source": {
    "type": "snapshot",
    "service": "https://snapshot.ubuntu.com/ubuntu/",
    "snapshot_id": "20261125T000000Z",
    "suite": "resolute",
    "pockets": [
      {
        "pocket": "resolute",
        "inrelease_url": "https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/dists/resolute/InRelease",
        "inrelease_sha256": "${RESOLUTE_INRELEASE_SHA256}"
      },
      {
        "pocket": "resolute-updates",
        "inrelease_url": "https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/dists/resolute-updates/InRelease",
        "inrelease_sha256": "${UPDATES_INRELEASE_SHA256}"
      },
      {
        "pocket": "resolute-security",
        "inrelease_url": "https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/dists/resolute-security/InRelease",
        "inrelease_sha256": "${SECURITY_INRELEASE_SHA256}"
      }
    ],
    "inrelease_sha256": "${RESOLUTE_INRELEASE_SHA256}",
    "keyring": "/usr/share/keyrings/ubuntu-archive-keyring.gpg",
    "signing_key_id": "F6ECB3766D410966EC30B072360AB4AFFE5DBE0F"
  },
  "reproducibility_model": {
    "package_selection_reproducible": true,
    "byte_for_byte_reproducible": false,
    "non_deterministic_factors": [
      "Filesystem creation timestamps in ext4 and vfat",
      "Dynamic systemd-repart partition UUID allocation without seed",
      "Dynamic inode allocation timestamps"
    ]
  },
  "artifact": {
    "filename": "quasar-os-0.1.1.1-x86_64.qcow2",
    "format": "qcow2",
    "size_bytes": ${QCOW2_SIZE},
    "sha256": "${QCOW2_SHA256}"
  }
}
EOF

(cd "${ARTIFACTS_DIR}" && sha256sum "quasar-os-0.1.1.1-x86_64.qcow2" > "SHA256SUMS")

echo "=========================================================="
echo "Phase 1.1.1 Build Complete!"
echo "Artifact: ${QCOW2_IMAGE}"
echo "Size: ${QCOW2_SIZE} bytes"
echo "SHA256: ${QCOW2_SHA256}"
echo "InRelease SHA256 (resolute): ${RESOLUTE_INRELEASE_SHA256}"
echo "InRelease SHA256 (resolute-updates): ${UPDATES_INRELEASE_SHA256}"
echo "InRelease SHA256 (resolute-security): ${SECURITY_INRELEASE_SHA256}"
echo "=========================================================="
