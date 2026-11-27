# QUASAR OS 0.1.1.1 — Foundation Hardening Test Plan (Revised)

**Document Status:** Complete (Awaiting Human Authorization)  
**Date:** 2026-11-27  
**Author:** QUASAR OS Quality & Verification Team  
**Governing Standard:** [TEST_STRATEGY.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/TEST_STRATEGY.md), [PHASE_1_1_ACCEPTANCE_AUDIT.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/PHASE_1_1_ACCEPTANCE_AUDIT.md), [PHASE_1_1_1_HARDENING_PLAN.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/PHASE_1_1_1_HARDENING_PLAN.md)  
**Target Milestone:** Phase 1.1.1 Test & Validation Suite

---

## 1. Overview & Objectives

This revised test plan establishes the formal verification specification for **QUASAR OS Milestone 0.1.1.1**.

The suite replaces passive regex log scraping with an end-to-end, multi-stage, interactive verification harness. It rigorously validates system startup, eliminates false positives from intermediate targets (`paths.target`), confirms `multi-user.target`, validates `serial-getty@ttyS0`, performs authenticated non-root login, and executes probe commands inside the running guest.

### Invariants:
1. **Prototype Immutability:** The original Phase 1.1 artifact (`artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2`) must remain completely untouched. All tests on disk images enforce `snapshot=on`.
2. **Production Setting Cleanliness:** Production images retain default console and display settings. Test-specific console logging is passed dynamically via QEMU invocation parameters without altering the base image.
3. **No Root Autologin:** The operating system presents a standard login prompt. Automated tests authenticate as non-root user `quasar`.

---

## 2. Test Architecture & Staged Execution

```mermaid
flowchart TD
    Build["Artifact Build Gate (0.1.1.1)"] --> Suite1["Suite 1: Empirical Storage & Artifact Audit"]
    Suite1 --> Suite2["Suite 2: Snapshot Repository & Signature Verification"]
    Suite2 --> Suite3["Suite 3: Multi-Stage Boot & Interactive Serial Console"]
    Suite3 --> Signoff["Final Audit & Checksum Verification"]
```

---

## 3. Test Suite 1: Empirical Storage & Artifact Audit

### TC-STORAGE-01: UKI Size Empirical Measurement
- **Description:** Measure the size of the generated Unified Kernel Image (`quasar-os-0.1.1.1-x86_64.efi`).
- **Target to Measure:** ~60 MiB.
- **Strict Upper Bound:** < 100 MiB (104,857,600 bytes).
- **Procedure:**
  ```bash
  UKI_FILE="artifacts/phase-1.1.1/quasar-os-0.1.1.1-x86_64.efi"
  ACTUAL_SIZE=$(stat -c%s "${UKI_FILE}")
  echo "Empirical UKI Size: ${ACTUAL_SIZE} bytes ($((ACTUAL_SIZE / 1024 / 1024)) MiB)"
  test "${ACTUAL_SIZE}" -lt 104857600
  ```
- **Pass Criteria:** File size is strictly below 100 MiB, proving that the generic kernel module tree was pruned from the initrd.

### TC-STORAGE-02: ESP Partition Geometry & Sizing
- **Description:** Verify the EFI System Partition geometry in the GPT disk image.
- **Target to Measure:** Exactly 512 MiB (1,048,576 sectors).
- **Procedure:**
  ```bash
  fdisk -l artifacts/phase-1.1.1/quasar-os-0.1.1.1-x86_64.qcow2 | grep -E "ESP|EFI System"
  ```
- **Pass Criteria:** Partition 1 is typed as EFI System, formatted as VFAT (FAT32), with size 512 MiB.

### TC-STORAGE-03: Root Filesystem Peripheral Driver Availability
- **Description:** Confirm that non-storage kernel modules remain available on the root filesystem in `/usr/lib/modules/7.0.0-44-generic/` after switch-root.
- **Pass Criteria:** Inspection of the root filesystem shows full driver subdirectories (`kernel/drivers/net`, `kernel/drivers/usb`, `kernel/drivers/media`) intact.

---

## 4. Test Suite 2: Snapshot Archive & Signature Verification

### TC-ARCHIVE-01: Snapshot ID Enforcement
- **Description:** Verify that all package downloads during image generation were restricted to Canonical's snapshot `https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/`.
- **Pass Criteria:** Zero rolling `archive.ubuntu.com` requests in build logs.

### TC-ARCHIVE-02: Cryptographic Signature & Pocket Verification
- **Description:** Verify that `InRelease` GPG signature check passed (`RepositoryKeyCheck=yes`) for `resolute`, `resolute-updates`, and `resolute-security`.
- **Pass Criteria:** Build log confirms valid GPG signature verification against `/usr/share/keyrings/ubuntu-archive-keyring.gpg`.

### TC-ARCHIVE-03: Manifest Completeness
- **Description:** Assert that `build-manifest.json` records the snapshot ID, InRelease SHA-256, and that `package-manifest.json` enumerates all installed packages with exact version strings.
- **Pass Criteria:** Valid JSON with zero unversioned packages.

---

## 5. Test Suite 3: Multi-Stage Boot & Interactive Serial Console

### 5.1 Test Invariants & Console Parameterization
To prevent polluting the production operating system, test-specific console logging is passed dynamically at QEMU boot:
```bash
-drive file=artifacts/phase-1.1.1/quasar-os-0.1.1.1-x86_64.qcow2,if=virtio,format=qcow2,snapshot=on \
-append "console=tty0 console=ttyS0,115200 systemd.show_status=1 systemd.journald.forward_to_console=1 systemd.default_timeout_start_sec=45"
```
Placing `console=ttyS0` last routes PID 1 status messages and the serial getty to `ttyS0` during the test run, while production boots from disk preserve clean display behavior.

### 5.2 Sequential Boot Milestones

| Milestone ID | Description | Exact Pattern / Criterion | Timeout |
| :--- | :--- | :--- | :--- |
| **M-01** | **UEFI Firmware Loading** | `(BdsDxe: loading Boot0001\|systemd-boot\|EFI stub)` | 15s |
| **M-02** | **Linux Kernel Initialization** | `Linux version 7.0` | 20s |
| **M-03** | **VirtIO Storage Discovery** | `(virtio_blk\|vda: vda1 vda2)` | 30s |
| **M-04** | **Root Filesystem Mounting** | `EXT4-fs \(vda2\): mounted filesystem` | 35s |
| **M-05** | **systemd PID 1 Initialization** | `systemd\[1\]: systemd [0-9.]+ running in system mode` | 40s |
| **M-06** | **Basic System Target** | `Reached target (basic.target\|Basic System)` | 60s |
| **M-07** | **Multi-User Target Reached** | `Reached target (multi-user.target\|Multi-User System)` | 90s |
| **M-08** | **Serial Getty Started** | `(Started .*Serial Getty on ttyS0\|Started serial-getty@ttyS0.service)` | 100s |
| **M-09** | **Login Prompt Detected** | `quasar-vm login:` (No autologin) | 120s |

> [!CAUTION]
> Matching intermediate targets (`paths.target`, `remote-fs.target`, `slices.target`, `swap.target`) is explicitly **rejected** as evidence of system boot. The test will fail if `M-07` (`multi-user.target`) is not reached.

### 5.3 Interactive Authenticated Login & Guest Probing Procedure
Upon detecting `quasar-vm login:` at milestone `M-09`, the automated harness executes the interactive dialogue:

1. **Authentication:**
   - Harness sends username: `quasar\n`
   - Harness awaits prompt: `Password:`
   - Harness sends ephemeral test credential generated at CI runtime (via SMBIOS credential)
   - Harness awaits non-root shell prompt: `quasar@quasar-vm:~$ `
2. **Command Probe 1 — Non-Root Identity:**
   - Harness sends: `id -u\n`
   - Asserts response: `1000`
3. **Command Probe 2 — Multi-User Target Verification:**
   - Harness sends: `systemctl is-active multi-user.target\n`
   - Asserts response: `active`
4. **Command Probe 3 — Serial Getty Verification:**
   - Harness sends: `systemctl is-active serial-getty@ttyS0.service\n`
   - Asserts response: `active`
5. **Command Probe 4 — Kernel Version Verification:**
   - Harness sends: `uname -r\n`
   - Asserts response: `7.0.0-44-generic`
6. **Command Probe 5 — Clean Shutdown:**
   - Harness sends: `sudo poweroff\n` (or QEMU system_powerdown)
   - VM exits cleanly with code `0`.

---

## 6. Pass / Fail Acceptance Criteria

Milestone 0.1.1.1 will be approved for Phase 1.2 readiness if and only if:
1. `TC-STORAGE-01`: UKI size is measured and confirmed strictly < 100 MiB (target ~60 MiB).
2. `TC-STORAGE-02`: ESP partition is measured and confirmed at 512 MiB.
3. `TC-ARCHIVE-01` & `02`: All packages originate exclusively from snapshot `20261125T000000Z` with valid GPG signatures.
4. `M-01` through `M-09` pass sequentially in `boot-hardened.log`.
5. Authenticated non-root login completes successfully without autologin.
6. All five guest probe commands return expected responses.
7. Original Phase 1.1 image checksum remains identical.
