# QUASAR OS — Phase 1.1 Final Acceptance Audit

**Document Status:** Complete  
**Date:** 2026-11-27  
**Auditor:** QUASAR OS Architecture & Verification Agent  
**Governing Standard:** [AGENTS.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/AGENTS.md), [MVP_SPEC.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/MVP_SPEC.md), [TEST_STRATEGY.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/TEST_STRATEGY.md)  
**Target Artifact:** `quasar-os-0.1.1-x86_64.qcow2` (`artifacts/phase-1.1/`)  
**SHA-256 Checksum:** `02fcb92ef8824248a4b8a79a03ba7fb2b66e6dad5b85b12e27a27b31f7feb763`

---

## 1. Executive Summary

This document reports the formal read-only acceptance audit of the **QUASAR OS Phase 1.1 Minimal Bootable Foundation** artifact and its associated build and verification infrastructure.

Phase 1.1 successfully generated a bootable x86-64 QCOW2 virtual machine image based on Ubuntu 26.04 LTS (Resolute) using `mkosi` and `systemd-boot`/UKI. The master disk image passes cryptographic integrity checks and QEMU virtual disk checks, and executes under UEFI firmware through the Linux 7.0 kernel into systemd 259 userspace.

However, the audit identified three consequential technical caveats:
1. **Container Privilege Boundary:** The build was executed using a rootful Docker daemon (`/usr/bin/dockerd` running as root on the host) with `--cap-add SYS_ADMIN --security-opt apparmor=unconfined --security-opt seccomp=unconfined`. While host isolation was maintained by restricting mounts to `/workspace`, container isolation under rootful Docker is **not** equivalent to rootless user namespaces.
2. **Boot Target Assertion Discrepancy:** The Phase 1.1 automated test script reported `[PASS] System Reached Target or Login` by matching intermediate target completions (`paths.target`, `remote-fs.target`, `slices.target`, `swap.target`). The system **did not reach `multi-user.target`** in the recorded serial console output, and no login prompt was captured because `systemd-mute-console` silenced the serial console during service startup.
3. **Archive Snapshot Pinning:** The package repository used was rolling live `http://archive.ubuntu.com/ubuntu/` (resolute) rather than an immutable timestamped snapshot (e.g., `snapshot.ubuntu.com`), which guarantees package-version recording but not long-term build immutability.

### Overall Verdict: **CONDITIONAL PASS**
The Phase 1.1 artifact is structurally sound, validly formatted, and bootable into early userspace. Corrective actions detailed in Section 9 must be approved before Phase 1.2 implementation begins.

---

## 2. Acceptance Audit Matrix

| Audit Area | Item / Test | Status | Evidence Summary |
| :--- | :--- | :--- | :--- |
| **Container Security** | Rootless vs Rootful Daemon | **NEEDS INVESTIGATION** | Host runs rootful `/usr/bin/dockerd` (PID 17978, root). User is member of `docker` group. |
| **Container Security** | Privilege & Capabilities | **NEEDS INVESTIGATION** | Container ran with `--cap-add SYS_ADMIN --security-opt apparmor=unconfined --security-opt seccomp=unconfined`. Not `--privileged`. |
| **Container Security** | Host Device & Socket Mounts | **PASS** | No `/dev` mounts, no `/var/run/docker.sock` mounted. |
| **Container Security** | Bind Mount Isolation | **PASS** | Only `-v ${REPO_ROOT}:/workspace` mounted. No other host directories exposed. |
| **Image Integrity** | SHA-256 Checksum | **PASS** | Matched `02fcb92ef8824248a4b8a79a03ba7fb2b66e6dad5b85b12e27a27b31f7feb763` (`OK`). |
| **Image Integrity** | `qemu-img check` | **PASS** | 0 errors found. 28,933/56,785 clusters allocated (50.95%), 0% fragmentation. |
| **Image Integrity** | Master Immutability | **PASS** | Checksum verified before and after boot execution; `snapshot=on` prevented writes to master. |
| **Boot Validation** | UEFI Firmware Execution | **PASS** | BdsDxe loaded systemd-boot successfully. |
| **Boot Validation** | Linux Kernel Initialization | **PASS** | Linux kernel 7.0.0-44-generic initialized at timestamp `0.000000`. |
| **Boot Validation** | systemd Initialization | **PASS** | `systemd 259.9-0ubuntu0.1` initialized in system mode at `10.577414s`. |
| **Boot Validation** | Rootfs Ext4 Mount | **PASS** | `EXT4-fs (vda2)` mounted read-write with ordered data mode at `33.054754s`. |
| **Boot Validation** | Target Assertion vs Actual | **FAIL / MISLEADING** | Assertion matched `paths.target`, but `multi-user.target` was not reached in log. |
| **Boot Validation** | Serial Login Prompt | **NEEDS INVESTIGATION** | Serial autologin configured, but silenced by `systemd-mute-console` before prompt captured. |
| **Reproducibility** | Package Version Recording | **PASS** | 145 packages and exact version strings recorded in `package-manifest.json`. |
| **Reproducibility** | Immutable Snapshot Mirror | **FAIL** | Rolling mirror `http://archive.ubuntu.com/ubuntu/` used instead of `snapshot.ubuntu.com`. |
| **Reproducibility** | Build Manifest Completeness | **PASS** | Tool versions (mkosi 20.2, QEMU 8.2.2), base image, and suite documented in `build-manifest.json`. |
| **Reproducibility** | Byte-for-Byte Determinism | **NEEDS INVESTIGATION** | Package-level reproducibility achieved; byte-level determinism requires fixed timestamps & UUID seeds. |
| **Partition Geometry** | GPT Layout & Alignment | **PASS** | Valid GPT structure: Partition 1 (ESP, 1500 MiB), Partition 2 (rootfs, 2048 MiB). |
| **Partition Geometry** | 1.5 GiB ESP Sizing | **PASS (Justified)** | Required for current UKI: `quasar-7.0.0-44-generic.efi` is 747.9 MiB due to bundled modules. |
| **Host Protection** | Host State Preservation | **PASS** | Pop!_OS host untouched: no packages installed, no sysctl modified, no root commands run on host. |

---

## 3. Container Security Audit

### 3.1 Docker Daemon Architecture
- **Host Process Inspection:**
  ```bash
  ps -ef | grep dockerd
  # root 17978 1 0 11:15 ? 00:00:02 /usr/bin/dockerd -H fd:// --containerd=/run/containerd/containerd.sock
  ```
- **Finding:** The Docker daemon running on the host is a **rootful daemon** running as `root` (UID 0). The calling user (`admirer`) is in the `docker` UNIX group.
- **Architectural Clarification:** Access to a rootful Docker daemon via UNIX group membership is root-equivalent on the host. It does **not** constitute rootless container isolation. The build environment cannot be described as "rootless".

### 3.2 Container Invocation Parameters
From [scripts/build-image.sh](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/scripts/build-image.sh#L25-L35):
```bash
docker run --rm \
    --cap-add SYS_ADMIN \
    --security-opt apparmor=unconfined \
    --security-opt seccomp=unconfined \
    -v "${REPO_ROOT}:/workspace" \
    quasar-builder:phase-1.1 \
    bash -c "mkosi -C /workspace/images/mkosi --force build"
```

- **Privileged Mode:** The container was **not** run with `--privileged`.
- **Capabilities & Security Options:**
  - `--cap-add SYS_ADMIN`: Granted to allow `bubblewrap` (bwrap) and `mkosi` to create user namespaces and perform `pivot_root` inside the container.
  - `--security-opt apparmor=unconfined`: Relaxed AppArmor confinement inside the container to prevent Ubuntu 24.04 AppArmor restrictions on unprivileged user namespaces.
  - `--security-opt seccomp=unconfined`: Relaxed seccomp filtering to permit `unshare` and filesystem mounting syscalls.
- **Host Devices:** No host device nodes (e.g., `/dev`, `/dev/kvm`, `/dev/loop*`) were mounted into the container.
- **Docker Socket:** `/var/run/docker.sock` was **not** mounted into the container, preventing container breakout into Docker API control.
- **Host Mount Enumeration:**
  - Host Bind Mounts: Exactly one bind mount: `-v "${REPO_ROOT}:/workspace"`.
  - Writable Boundaries: Writes were strictly confined to `${REPO_ROOT}/artifacts/` and `${REPO_ROOT}/images/build/`. No host root directories (`/etc`, `/usr`, `/var`, `/home/admirer` outside the repo) were mounted.

---

## 4. Image Integrity Audit

### 4.1 Verification Output
Running [scripts/verify-build.sh](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/scripts/verify-build.sh):
```
=== Verifying QUASAR OS Phase 1.1 Artifacts ===
[1/3] Verifying SHA256 checksum...
quasar-os-0.1.1-x86_64.qcow2: OK
[2/3] Checking QCOW2 format and virtual disk structure...
No errors were found on the image.
28933/56785 = 50.95% allocated, 0.00% fragmented, 0.00% compressed clusters
Image end offset: 1896873984
image: /workspace/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2
file format: qcow2
virtual size: 3.47 GiB (3721416704 bytes)
disk size: 1.77 GiB
cluster_size: 65536
Format specific information:
    compat: 1.1
    compression type: zlib
    lazy refcounts: false
    refcount bits: 16
    corrupt: false
    extended l2: false
```

### 4.2 Master Artifact Immutability
- **Initial Build Checksum:** `02fcb92ef8824248a4b8a79a03ba7fb2b66e6dad5b85b12e27a27b31f7feb763`
- **Post-Boot Test Checksum:** `02fcb92ef8824248a4b8a79a03ba7fb2b66e6dad5b85b12e27a27b31f7feb763`
- **Status:** **PASS**. The disk image checksum remained perfectly identical before and after QEMU execution due to the explicit `-drive ...,snapshot=on` parameter in [tests/vm/test-boot.sh](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/tests/vm/test-boot.sh#L42) and [scripts/run-qemu.sh](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/scripts/run-qemu.sh#L45).

---

## 5. Boot Validation Audit

### 5.1 Analysis of Boot Log & Test Assertions
The test script [tests/vm/test-boot.sh](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/tests/vm/test-boot.sh#L71-L75) evaluated five assertions:
1. `UEFI Firmware Execution`: Checked `(BdsDxe|UEFI|EFI|systemd-boot|Linux version)` -> **PASS**
2. `Linux Kernel Loaded`: Checked `Linux version [0-9]` -> **PASS** (`Linux version 7.0.0-44-generic`)
3. `Systemd Init Process Started`: Checked `systemd(\[[0-9]+\])?: (systemd|Starting|Mounted|Reached target|Queued|Created|Started|Listening)` -> **PASS** (`systemd[1]: systemd 259.9-0ubuntu0.1 running in system mode`)
4. `Root Filesystem Mounted`: Checked `(Mounted /|Mounted root|EXT4-fs)` -> **PASS** (`EXT4-fs (vda2): mounted filesystem 802dff8e-... r/w with ordered data mode`)
5. `System Reached Target or Login`: Checked `(Reached target|login:|QUASAR OS|Welcome to)` -> **FALSE POSITIVE / DEFECTIVE ASSERTION**

### 5.2 Target Assertion Discrepancy
- **The Defect:** Assertion #5 used a loose regex `(Reached target|login:|QUASAR OS|Welcome to)`.
- In [boot-test.log](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/artifacts/phase-1.1/boot-test.log#L656-L659), systemd printed:
  ```
  [   31.934466] systemd[1]: Reached target paths.target - Path Units.
  [   31.939831] systemd[1]: Reached target remote-fs.target - Remote File Systems.
  [   31.945001] systemd[1]: Reached target slices.target - Slice Units.
  [   31.949816] systemd[1]: Reached target swap.target - Swaps.
  ```
- This caused the assertion to mark `[PASS] System Reached Target or Login`.
- **Actual Status:** `multi-user.target` was **never reached** in `boot-test.log`. The boot sequence did not proceed past early system initialization within the recorded serial trace.

### 5.3 Serial Console Muting & Login Prompt
- In [boot-test.log](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/artifacts/phase-1.1/boot-test.log#L701):
  ```
  [   37.898445] audit: ... msg='unit=systemd-mute-console@0-1-251_4230-0 comm="systemd" exe="/usr/lib/systemd/systemd" hostname=? addr=? terminal=? res=success'
  ```
- **Root Cause:** In systemd 259 on Ubuntu 26.04, `systemd-mute-console.socket` and `systemd-mute-console@.service` active behavior silences serial/virtual console output during service startup to suppress clutter.
- **Autologin Configuration:** The image properly contains `/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf` with:
  ```ini
  [Service]
  ExecStart=
  ExecStart=-/sbin/agetty -o '-p -- \u' --noclear --autologin root %I $TERM
  ```
- However, because the console was muted and the headless test terminated at timeout, the actual login prompt or root prompt was not captured in the serial stream.

### 5.4 Warnings and Non-Fatal Errors Logged
- `KHO: Failed to reserve lowmem scratch buffer, disabling kexec handover`: Normal for QEMU TCG without kexec reservation.
- `systemd-pcrextend.socket ... skipped, unmet condition check ConditionSecurity=measured-uki`: Expected because TPM measurements were not configured for this QEMU instance.
- `Unknown modifier 'u!' in /usr/lib/sysusers.d/systemd-network.conf`: Harmless syntax warning from systemd 259 sysusers parsing.

---

## 6. Reproducibility Audit

### 6.1 Package Recording vs Source Immutability
- **Package Manifest:** [package-manifest.json](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/artifacts/phase-1.1/package-manifest.json) exhaustively records all 145 installed packages with architecture and exact upstream version strings (e.g., `linux-image-7.0.0-44-generic: 7.0.0-44.44`, `systemd: 259.9-0ubuntu0.1`, `base-files: 16ubuntu1`).
- **Archive Source:** [build-manifest.json](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/artifacts/phase-1.1/build-manifest.json) documents:
  ```json
  "package_source": {
    "mirror": "http://archive.ubuntu.com/ubuntu/",
    "suite": "resolute",
    "components": ["main", "universe"]
  }
  ```
- **Finding:** The archive URL is a **live rolling mirror**. If Ubuntu Resolute updates any packages (e.g., to `systemd 259.9-0ubuntu0.2`), an identical rebuild run tomorrow would fetch newer package binaries.
- **Remediation:** True package immutability requires pointing to an immutable timestamped snapshot URL (such as `http://snapshot.ubuntu.com/ubuntu/YYYYMMDDTHHMMSSZ/`) once Resolute snapshots are published.

### 6.2 Binary Determinism (Byte-for-Byte)
- Even with fixed package versions, byte-for-byte image bit identity is not currently achieved because:
  1. `systemd-repart` generates random partition UUIDs unless seeded with `--seed=`.
  2. Ext4 and VFAT filesystems embed creation timestamps and random UUIDs unless pinned.
  3. UKI packaging does not currently set `SOURCE_DATE_EPOCH`.

---

## 7. Partition & Storage Layout Review

### 7.1 Geometry and Sizing
- **Partition Table:** GUID Partition Table (GPT).
  - Partition 1 (`ESP`): Type `c12a7328-f81f-11d2-ba4b-00a0c93ec93b`, 1500 MiB (1.5 GiB), VFAT (FAT32).
  - Partition 2 (`rootfs`): Type `4f68bce3-e8cd-4db1-96e7-fbcaf984b709`, 2048 MiB (2.0 GiB), Ext4.
- **Total Image Size:** Virtual size 3.47 GiB, QCOW2 sparse allocated size 1.77 GiB.

### 7.2 Justification for the 1.5 GiB ESP
- During the Phase 1.1 build, mkosi generated a Unified Kernel Image (`quasar-7.0.0-44-generic.efi`) measuring **747.9 MiB**.
- **Root Cause:** By default, `mkosi` without `KernelModulesInitrd=no` bundles the entire generic Linux kernel module tree and firmware dependencies into the initrd (`initrd-kernel-modules-7.0.0-44-generic.img`), which is subsequently bundled into the UKI.
- An ESP of 512 MiB failed during `mcopy` with `Disk full`. Therefore, expanding ESP to 1500 MiB was strictly necessary for the build to succeed under this configuration.

### 7.3 Recommended Future Partition Layout
For Phase 1.2 and subsequent milestones:
1. Set `KernelModulesInitrd=no` in `mkosi.conf` or configure strict module filtering.
2. The UKI will reduce from ~748 MiB to **~38 MiB**.
3. ESP can safely be reduced to **256 MiB – 512 MiB**, freeing over 1 GiB of disk space.
4. Future layouts should transition the root partition to Btrfs with subvolume layout (`@`, `@home`, `@snapshots`) per [ADR-0004](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0004-btrfs-snapper-storage-design.md).

---

## 8. Host Protection & Verification Boundaries

### 8.1 Verifiable Host Properties
The following host protection claims are verified by direct host inspection:
- Host OS remains Pop!_OS 22.04 LTS (`Linux pop-os 6.9.3-76060903-generic`).
- No Debian/Ubuntu packages were installed on the host (verified via host package manager status).
- Host `/etc/sysctl.conf` and `/etc/sysctl.d/` were not modified.
- Host `/etc/subuid` and `/etc/subgid` were not touched.
- Host AppArmor policies were not modified.
- No files outside `/home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/` were created or modified.

### 8.2 Evidentiary Boundaries
- **Container Execution Records:** We rely on the invocation script and build logs to verify what processes ran inside the container.
- **Docker Privilege:** Because Docker daemon runs as host root, protection of the host was enforced by the script parameters (no host root mounts, no `--privileged`), not by an unprivileged kernel sandbox boundary.

---

## 9. Corrective Action Plan for Phase 1.2

Before Phase 1.2 implementation is authorized, the following corrective actions must be scheduled:

1. **Fix Boot Test Assertion:**
   - Update `tests/vm/test-boot.sh` to explicitly require `Reached target (multi-user.target|Graphical Interface|Multi-User System)` or wait for serial login prompt specifically, rather than matching `paths.target`.
2. **Disable Serial Muting in Dev/Test Builds:**
   - Add kernel command-line parameter `systemd.show_status=1 systemd.journald.forward_to_console=1 console=ttyS0` and mask or override `systemd-mute-console.service` in test images so serial boot logging is uninhibited.
3. **UKI and ESP Optimization:**
   - Configure `mkosi.conf` to avoid bundling all generic kernel modules into the UKI (`KernelModulesInitrd=no` or `KernelModulesInclude=`), reducing UKI to ~38 MiB and reducing ESP partition size to 256–512 MiB.
4. **Btrfs Integration (Phase 1.2 Scope):**
   - Implement the Btrfs subvolume layout and Snapper integration specified in [ADR-0004](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0004-btrfs-snapper-storage-design.md).
5. **Snapshot Repository Pinning:**
   - Pin the package source to a fixed snapshot URL or record repository hash manifests to ensure deterministic package reproducibility.
6. **Explicit Rootless/Builder VM Strategy:**
   - Formally document the Docker daemon privilege model in repository security documentation, and investigate a true unprivileged build mechanism (such as a disposable builder VM) if host root privileges must be entirely avoided.
