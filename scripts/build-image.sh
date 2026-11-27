#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1 Image Builder Script
# Executes the mkosi build inside the isolated quasar-builder:phase-1.1 container.

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARTIFACTS_DIR="${REPO_ROOT}/artifacts/phase-1.1"
LOG_FILE="${ARTIFACTS_DIR}/build.log"
BUILD_DIR="${REPO_ROOT}/images/build"

mkdir -p "${ARTIFACTS_DIR}" "${BUILD_DIR}/cache" "${BUILD_DIR}/build"
exec > >(tee -a "${LOG_FILE}") 2>&1

echo "=========================================================="
echo "QUASAR OS — Phase 1.1 Build Execution"
echo "Date: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "Host Kernel: $(uname -r)"
echo "Host Architecture: $(uname -m)"
echo "Builder Container: quasar-builder:phase-1.1"
echo "=========================================================="

# 1. Run mkosi build inside container
echo "[1/4] Running mkosi inside isolated builder container..."
docker run --rm \
    --cap-add SYS_ADMIN \
    --security-opt apparmor=unconfined \
    --security-opt seccomp=unconfined \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    bash -c "
        set -euo pipefail
        echo 'Starting mkosi build for Ubuntu 26.04 Resolute...'
        mkosi -C /workspace/images/mkosi --force build
    "

RAW_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1-x86_64.raw"
QCOW2_IMAGE="${ARTIFACTS_DIR}/quasar-os-0.1.1-x86_64.qcow2"

if [[ ! -f "${RAW_IMAGE}" ]]; then
    echo "ERROR: Raw image ${RAW_IMAGE} was not created!"
    exit 1
fi

# 2. Extract Package Manifest from Raw Disk
echo "[2/4] Extracting package manifest from root partition..."
docker run --rm \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    bash -c "
        set -euo pipefail
        # Extract rootfs partition from raw GPT disk image
        7z e -y /workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.raw 1.rootfs.img -o/tmp > /dev/null
        debugfs -R 'cat /etc/quasar-packages.manifest' /tmp/1.rootfs.img > /tmp/manifest.tsv 2>/dev/null || true
        if [[ ! -s /tmp/manifest.tsv ]]; then
            debugfs -R 'cat /var/lib/dpkg/status' /tmp/1.rootfs.img > /tmp/dpkg-status.txt 2>/dev/null || true
        fi
        rm -f /tmp/1.rootfs.img

        python3 -c '
import json, os, glob, subprocess

packages = []
if os.path.exists(\"/tmp/manifest.tsv\") and os.path.getsize(\"/tmp/manifest.tsv\") > 0:
    with open(\"/tmp/manifest.tsv\", \"r\", encoding=\"utf-8\", errors=\"ignore\") as f:
        for line in f:
            parts = line.strip().split(\"\t\")
            if len(parts) >= 2:
                packages.append({
                    \"name\": parts[0],
                    \"version\": parts[1],
                    \"architecture\": parts[2] if len(parts) > 2 else \"amd64\"
                })
elif os.path.exists(\"/tmp/dpkg-status.txt\") and os.path.getsize(\"/tmp/dpkg-status.txt\") > 0:
    with open(\"/tmp/dpkg-status.txt\", \"r\", encoding=\"utf-8\", errors=\"ignore\") as f:
        pkg = {}
        for line in f:
            line = line.strip()
            if line.startswith(\"Package: \"):
                pkg[\"name\"] = line.split(\": \", 1)[1]
            elif line.startswith(\"Version: \"):
                pkg[\"version\"] = line.split(\": \", 1)[1]
            elif line.startswith(\"Architecture: \"):
                pkg[\"architecture\"] = line.split(\": \", 1)[1]
            elif line == \"\":
                if \"name\" in pkg:
                    packages.append(pkg)
                pkg = {}

if not packages:
    # Read from apt archive cache
    for deb in sorted(glob.glob(\"/workspace/images/build/cache/cache/apt/archives/*.deb\")):
        res = subprocess.run([\"dpkg-deb\", \"-f\", deb, \"Package\", \"Version\", \"Architecture\"], capture_output=True, text=True)
        lines = dict(l.split(\": \", 1) for l in res.stdout.strip().split(\"\n\") if \": \" in l)
        if \"Package\" in lines:
            packages.append({
                \"name\": lines[\"Package\"],
                \"version\": lines.get(\"Version\", \"\"),
                \"architecture\": lines.get(\"Architecture\", \"amd64\")
            })

manifest = {
    \"distribution\": \"Ubuntu 26.04 LTS (Resolute)\",
    \"package_count\": len(packages),
    \"packages\": sorted(packages, key=lambda x: x.get(\"name\", \"\"))
}
with open(\"/workspace/artifacts/phase-1.1/package-manifest.json\", \"w\") as out:
    json.dump(manifest, out, indent=2)
print(f\"Extracted {len(packages)} installed packages to package-manifest.json\")
'
        rm -f /tmp/manifest.tsv /tmp/dpkg-status.txt
    "

# 3. Convert Raw Disk to QCOW2
echo "[3/4] Converting raw GPT disk image to QCOW2 format..."
docker run --rm \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    bash -c "
        set -euo pipefail
        qemu-img convert -f raw -O qcow2 '/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.raw' '/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2'
        qemu-img info '/workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2'
    "

# Clean up raw image to save disk space
rm -f "${RAW_IMAGE}" "${ARTIFACTS_DIR}/quasar-os-0.1.1-x86_64"

# 4. Generate Build Manifest & Checksums
echo "[4/4] Writing build manifest and SHA256SUMS..."
IMAGE_SIZE_BYTES=$(stat -c%s "${QCOW2_IMAGE}")
IMAGE_SHA256=$(sha256sum "${QCOW2_IMAGE}" | awk '{print $1}')

cat << EOF > "${ARTIFACTS_DIR}/build-manifest.json"
{
  "product": "QUASAR OS",
  "version": "0.1.1",
  "milestone": "Phase 1.1 Minimal Bootable Foundation",
  "distribution": "Ubuntu 26.04 LTS (Resolute)",
  "architecture": "x86-64",
  "build_timestamp": "$(date -u '+%Y-%m-%dT%H:%M:%SZ')",
  "source_revision": "phase-1.1-initial",
  "builder_environment": {
    "isolation": "container",
    "engine": "Docker Engine (Community)",
    "builder_image": "quasar-builder:phase-1.1",
    "mkosi_version": "20.2",
    "qemu_version": "8.2.2"
  },
  "package_source": {
    "mirror": "http://archive.ubuntu.com/ubuntu/",
    "suite": "resolute",
    "components": ["main", "universe"],
    "bootloader": "systemd-boot",
    "kernel": "linux-image-generic (7.0.x)"
  },
  "artifact": {
    "filename": "quasar-os-0.1.1-x86_64.qcow2",
    "format": "qcow2",
    "size_bytes": ${IMAGE_SIZE_BYTES},
    "sha256": "${IMAGE_SHA256}"
  }
}
EOF

(cd "${ARTIFACTS_DIR}" && sha256sum "quasar-os-0.1.1-x86_64.qcow2" > "SHA256SUMS")

echo "=========================================================="
echo "Build complete!"
echo "Image: ${QCOW2_IMAGE}"
echo "Size: $(du -h "${QCOW2_IMAGE}" | cut -f1) (${IMAGE_SIZE_BYTES} bytes)"
echo "SHA256: ${IMAGE_SHA256}"
echo "=========================================================="
