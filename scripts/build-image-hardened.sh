#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1.1 Hardened Native Build Script
# Executes the mkosi build within a disposable environment.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/phase-1.1.1"
LOG_FILE="${ARTIFACTS_DIR}/build.log"
BUILD_DIR="${REPO_ROOT}/images/build"

mkdir -p "${ARTIFACTS_DIR}" "${BUILD_DIR}/cache" "${BUILD_DIR}/build"
exec > >(tee -a "${LOG_FILE}") 2>&1

echo "=========================================================="
echo "QUASAR OS — Phase 1.1.1 Hardened Build Execution"
echo "Date: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "Host Kernel: $(uname -r)"
echo "Host Architecture: $(uname -m)"
echo "Artifact Directory: ${ARTIFACTS_DIR}"
echo "=========================================================="

# 1. Run mkosi build
echo "[1/4] Running mkosi build..."
mkosi -C "${REPO_ROOT}/images/mkosi" --force build

RAW_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.raw"
QCOW2_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1.1-x86_64.qcow2"

if [[ ! -f "${RAW_IMAGE}" ]]; then
    echo "ERROR: Raw image ${RAW_IMAGE} was not created!"
    exit 1
fi

# 2. Extract Package Manifest from Raw Disk
echo "[2/4] Extracting package manifest from root partition..."
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "${TMP_DIR}"' EXIT

7z e -y "${RAW_IMAGE}" 1.rootfs.img -o"${TMP_DIR}" > /dev/null 2>&1 || true

if [[ -f "${TMP_DIR}/1.rootfs.img" ]]; then
    debugfs -R 'cat /var/lib/dpkg/status' "${TMP_DIR}/1.rootfs.img" > "${TMP_DIR}/dpkg-status.txt" 2>/dev/null || true
    
    python3 -c '
import json, re, sys

status_file = "'"${TMP_DIR}"'/dpkg-status.txt"
packages = []
try:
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
except Exception as e:
    print(f"Warning: Could not parse dpkg status: {e}", file=sys.stderr)

packages.sort(key=lambda x: x["package"])
out_file = "'"${ARTIFACTS_DIR}"'/package-manifest.json"
with open(out_file, "w", encoding="utf-8") as f:
    json.dump({"product": "QUASAR OS", "milestone": "Phase 1.1.1 Hardened", "count": len(packages), "packages": packages}, f, indent=2)
print(f"Extracted {len(packages)} installed packages to package-manifest.json")
'
else
    echo "Warning: Could not extract 1.rootfs.img from raw disk"
fi

# 3. Convert Raw Disk to QCOW2 Format
echo "[3/4] Converting raw GPT disk image to QCOW2 format..."
qemu-img convert -f raw -O qcow2 -c "${RAW_IMAGE}" "${QCOW2_IMAGE}"
rm -f "${RAW_IMAGE}"

# 4. Generate Build Manifest & SHA256SUMS
echo "[4/4] Writing build manifest and SHA256SUMS..."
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
  "source_revision": "phase-1.1.1-hardened",
  "builder_environment": {
    "isolation": "disposable-runner",
    "engine": "github-actions-hosted-vm",
    "mkosi_version": "$(mkosi --version 2>/dev/null || echo 'mkosi')",
    "qemu_version": "$(qemu-system-x86_64 --version | head -n1 2>/dev/null || echo 'qemu')"
  },
  "package_source": {
    "type": "snapshot",
    "service": "https://snapshot.ubuntu.com/ubuntu/",
    "snapshot_id": "20261125T000000Z",
    "suite": "resolute",
    "pockets": ["resolute", "resolute-updates", "resolute-security"],
    "keyring": "/usr/share/keyrings/ubuntu-archive-keyring.gpg"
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
echo "=========================================================="
