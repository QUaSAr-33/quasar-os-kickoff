#!/usr/bin/env bash
set -euo pipefail

# QUASAR OS Phase 1.1.1 Runner Preflight Check
# Validates the host/runner environment before dependencies and build execution.

echo "=========================================================="
echo "QUASAR OS — Phase 1.1.1 Runner Preflight Inspection"
echo "Date: $(date -u '+%Y-%m-%dT%H:%M:%SZ')"
echo "=========================================================="

PASSED=true

# 1. Architecture Check
ARCH="$(uname -m)"
echo "[-] CPU Architecture: ${ARCH}"
if [[ "${ARCH}" != "x86_64" ]]; then
    echo "  [FAIL] x86_64 architecture required, found ${ARCH}"
    PASSED=false
else
    echo "  [PASS] Architecture is x86_64"
fi

# 2. Disk Space Check (Require at least 15 GB free for image build)
FREE_KB="$(df -k . | awk 'NR==2 {print $4}')"
FREE_GB=$((FREE_KB / 1024 / 1024))
echo "[-] Available Disk Space: ${FREE_GB} GiB"
if (( FREE_GB < 15 )); then
    echo "  [FAIL] Insufficient disk space: ${FREE_GB} GiB free (minimum 15 GiB required)"
    PASSED=false
else
    echo "  [PASS] Disk space sufficient (${FREE_GB} GiB >= 15 GiB)"
fi

# 3. RAM Check (Require at least 4 GB total RAM)
TOTAL_MEM_KB="$(grep MemTotal /proc/meminfo | awk '{print $2}')"
TOTAL_MEM_GB=$((TOTAL_MEM_KB / 1024 / 1024))
echo "[-] Available System Memory: ${TOTAL_MEM_GB} GiB"
if (( TOTAL_MEM_GB < 4 )); then
    echo "  [FAIL] Insufficient RAM: ${TOTAL_MEM_GB} GiB (minimum 4 GiB required)"
    PASSED=false
else
    echo "  [PASS] Memory sufficient (${TOTAL_MEM_GB} GiB >= 4 GiB)"
fi

# 4. User Namespace Support Check
echo "[-] Checking unprivileged user namespace support..."
if unshare -U -r id >/dev/null 2>&1; then
    echo "  [PASS] User namespaces functional (unshare -U -r succeeded)"
else
    echo "  [WARN] Unprivileged user namespace creation failed; runner may require standard container sandbox"
fi

# 5. Snapshot Repository Reachability Check
SNAPSHOT_URL="https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/dists/resolute/Release"
echo "[-] Checking snapshot repository connectivity (${SNAPSHOT_URL})..."
HTTP_CODE="$(curl -s -o /dev/null -w "%{http_code}" --connect-timeout 10 "${SNAPSHOT_URL}" || echo "000")"
if [[ "${HTTP_CODE}" == "200" ]]; then
    echo "  [PASS] Snapshot repository accessible (HTTP 200)"
else
    echo "  [FAIL] Snapshot repository returned HTTP ${HTTP_CODE}"
    PASSED=false
fi

echo "=========================================================="
if [[ "${PASSED}" == "true" ]]; then
    echo "PREFLIGHT RESULT: SUCCESS — Runner environment is qualified for Phase 1.1.1 build."
    exit 0
else
    echo "PREFLIGHT RESULT: FAILED — Runner environment does not meet prerequisites."
    exit 1
fi
