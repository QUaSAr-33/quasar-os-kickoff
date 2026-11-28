# QUASAR OS 0.1.1.1 — Foundation Hardening Plan (Revised)

**Document Status:** Complete (Awaiting Human Authorization)  
**Date:** 2026-11-27  
**Author:** QUASAR OS Systems Architecture Team  
**Governing Standard:** [AGENTS.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/AGENTS.md), [MVP_SPEC.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/MVP_SPEC.md), [PHASE_1_1_ACCEPTANCE_AUDIT.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/PHASE_1_1_ACCEPTANCE_AUDIT.md)  
**Milestone:** Phase 1.1.1 (Pre-Phase 1.2 Engineering Hardening)

---

## 1. Executive Overview

Following human architectural review of the initial Phase 1.1.1 hardening draft, this revised plan establishes definitive engineering corrections for the four core platform areas before Milestone 1.2:

1. **Builder Security:** Formally repudiates rootful Docker with custom seccomp profiles as an acceptable substitute for rootless isolation. Evaluates all four builder isolation architectures and identifies the exact boundary requiring human authorization before image generation begins.
2. **Boot Validation & Authenticated Login:** Replaces root autologin with an authenticated, non-root user account (`quasar`). Strictly decouples test-specific console telemetry from production defaults and verifies genuine interactive command execution inside the guest.
3. **Reproducible Snapshot Sourcing:** Confirms live package availability for Ubuntu 26.04 Resolute under snapshot ID `20261125T000000Z` across `main`, `universe`, `resolute-updates`, and `resolute-security` pockets with cryptographic GPG signature validation.
4. **Selective UKI Optimization & Empirical Targets:** Defines the minimal boot-critical storage and filesystem driver set for `KernelModulesInitrdInclude`, establishes transitive dependency closure, and treats the 60 MB UKI and 512 MiB ESP targets as empirical measurements to validate rather than assumed guarantees.

> [!IMPORTANT]
> **Strict Non-Destructive Invariant:** The existing prototype artifact [artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2) remains completely untouched (SHA-256: `02fcb92ef8824248a4b8a79a03ba7fb2b66e6dad5b85b12e27a27b31f7feb763`). The hardened candidate will be produced as an independent artifact: `quasar-os-0.1.1.1-x86_64.qcow2`.

---

## 2. Engineering Area 1: Builder Security Evaluation & Decision

### 2.1 Rejection of Rootful Docker
The initial proposal to run `mkosi` under the host rootful Docker daemon using a custom seccomp profile (`images/builder/seccomp-builder.json`) and `CAP_SYS_ADMIN` is **formally rejected**. 

Running a container with `CAP_SYS_ADMIN` under a root daemon communicates directly with the host kernel and provides root-equivalent privilege on the host. Packaging a custom seccomp filter does not transform a rootful container into unprivileged rootless isolation. Under the governing instructions of [AGENTS.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/AGENTS.md) and explicit user directive, **rootful Docker must not be used for the Phase 1.1.1 build**.

### 2.2 Exhaustive Evaluation of Builder Choices

To identify a truly unprivileged and host-safe builder, we evaluated the four authorized options against the immutable Pop!_OS host environment:

| Builder Architecture | Technical Feasibility & Mechanism | Host Modification Required? | Viability Status |
| :--- | :--- | :--- | :--- |
| **Choice 1: External Disposable Builder VM** | A dedicated virtual machine running Ubuntu 24.04/26.04 on a separate virtualization host, cloud instance (AWS/GCP/Hetzner), or local hypervisor. The build pipeline runs natively inside the ephemeral VM; the VM is destroyed after outputting the QCOW2 and manifests. | **Zero host modification.** Pop!_OS host remains 100% untouched. | **VIABLE (Subject to External VM Provisioning).** |
| **Choice 2: Hosted CI Build Runner** | An automated ephemeral CI workflow (e.g. GitHub Actions `ubuntu-latest`). GitHub runners provide native `/dev/kvm`, disposable root/container environments, and automated artifact uploads. The Pop!_OS host only pulls the verified final artifacts. | **Zero host modification.** Pop!_OS host remains 100% untouched. | **VIABLE (Subject to Repository Remote / CI Authorization).** |
| **Choice 3: Properly Configured Rootless Docker or Podman on Host** | Requires subordinate UID mapping (`newuidmap`/`newgidmap`) to unpack multi-user root filesystems (`debootstrap`). Host inspection: `podman` is not installed; `dockerd-rootless-setuptool.sh check` fails with `Missing system requirements: apt-get install -y uidmap`. | **Requires installing official package `uidmap` or `podman` on host.** Strictly prohibited without explicit human approval. | **BLOCKED on current host without explicit approval to install `uidmap` or `podman`.** |
| **Choice 4: Unprivileged User Space on Current Pop!_OS Host** | Evaluated unprivileged user namespaces (`unshare -U -r` and `bwrap`). While `bwrap` executes on the host, a single-UID namespace maps only UID 1000 to UID 0. When `debootstrap`/`dpkg` unpacks system users (`systemd-network`, `messagebus`, `shadow`), the kernel returns `EPERM` on `chown`. Furthermore, `mkosi`, `ukify`, `systemd-boot`, and `qemu-img` are not installed on Pop!_OS 22.04. | **Zero host modification.** However, single-UID user namespace cannot unpack multi-user Debian packages. | **NOT VIABLE technically without subordinate UIDs.** |

### 2.3 Builder Security Decision & Human Authorization Request

Because Choice 4 is technically incapable of multi-user package unpacking in single-UID user namespaces, and rootful Docker is prohibited:

> [!IMPORTANT]
> **Builder Security Decision Gate:**
> We request human authorization for one of the following two approved build execution paths before any image building commences:
>
> - **Option A (External Disposable Environment — Zero Host Changes):** Execute the Phase 1.1.1 build on an external disposable builder VM or a hosted CI runner (e.g., GitHub Actions), and download the verified QCOW2 disk and manifests into `artifacts/phase-1.1.1/`.
> - **Option B (Authorized Minimal Host Prerequisite):** Explicitly authorize a one-time host installation of the official `uidmap` package (`sudo apt install -y uidmap`), enabling user `admirer` to configure and run **rootless Docker** (`dockerd-rootless-setuptool.sh install`) with zero root daemon involvement.
>
> Implementation remains paused until the human owner selects Option A or Option B.

---

## 3. Engineering Area 2: Robust Boot Validation, Non-Root Login, and Console Telemetry

### 3.1 Removal of Root Autologin and Static Default Credentials
- **Correction:** Root autologin and static default credentials are permanently eliminated from the production OS configuration.
- `Autologin=yes` is removed from `images/mkosi/mkosi.conf`.
- The autologin drop-in `/etc/systemd/system/serial-getty@ttyS0.service.d/autologin.conf` is deleted.
- **Account Lockdown on Disk:**
  - Root account is permanently locked (`passwd -l root`).
  - Standard user `quasar` (UID 1000) is provisioned with an initially locked password (`passwd -l quasar`).
  - The published disk artifact contains **zero default or universal passwords**. Both accounts are verified locked in `/etc/shadow`.
- **Ephemeral Test-Only Authentication:**
  - For automated CI boot testing, an ephemeral, high-entropy random password is generated at test runtime (`secrets.token_hex(16)`).
  - This ephemeral credential is supplied dynamically to QEMU via SMBIOS type 11 (`io.systemd.credential.binary:passwd.plaintext-password.quasar`), which systemd-firstboot/PAM reads into transient memory only.
  - Because QEMU enforces `snapshot=on`, the underlying disk image is never written, ensuring the published candidate remains completely locked and devoid of usable credentials.


### 3.2 Decoupling Test Console Configuration from Production Defaults
- In production, `systemd-mute-console` remains fully functional to provide clean, uncorrupted graphical and TUI setup screens.
- Test-specific console arguments are **not** hardcoded into the base image's default kernel command line.
- Instead, the automated test harness passes telemetry parameters dynamically via QEMU:
  ```bash
  -append "console=tty0 console=ttyS0,115200 systemd.show_status=1 systemd.journald.forward_to_console=1 systemd.default_timeout_start_sec=45"
  ```
  Placing `console=ttyS0` last establishes the serial port as `/dev/console` for the test session without modifying production kernel defaults.

### 3.3 Interactive End-to-End Boot Verification
The test harness ([tests/vm/test-boot-hardened.sh](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/tests/vm/test-boot-hardened.sh)) enforces strict serial verification:
1. Rejects intermediate targets (`paths.target`, `basic.target`) as proof of boot completion.
2. Asserts log line: `Reached target (multi-user.target|Multi-User System)`.
3. Asserts log line: `Started (serial-getty@ttyS0.service|Serial Getty on ttyS0)`.
4. Detects the login prompt: `quasar-vm login:`.
5. Sends non-root username `quasar` and the ephemeral test password generated in memory.
6. Asserts successful shell prompt: `quasar@quasar-vm:~$ `.
7. Executes probe commands and asserts output:
   - `id`: verifies `uid=1000(quasar)`.
   - `systemctl is-active multi-user.target`: verifies `active`.
   - `systemctl is-active serial-getty@ttyS0.service`: verifies `active`.
   - `uname -r`: verifies `7.0.0-44-generic`.

---

## 4. Engineering Area 3: Verified Snapshot Package Sourcing & Chroot Post-Installation

### 4.1 Verification of Ubuntu Snapshot `20261125T000000Z`
Live HTTP queries against `https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/` confirmed:
- **Suite & Pockets:** `resolute`, `resolute-updates`, `resolute-security` all return HTTP 200 with cryptographically signed `InRelease` digests.
- **Archive InRelease Digests:**
  - `resolute`: `45f95ce276cdba3e41870516a130e03c58b8b7a79e9546b0efe9e526d255740c`
  - `resolute-updates`: `99b1ff5c82c5a40c74d6b163874eb8b82a9413d4d2aa386e9b782697548547d6`
  - `resolute-security`: `e7ccce41e4e13320ea6e51b0b47c82fe23367c493207fd515eb4307575e9e61c`
- **Core Packages Verified:**
  - `base-files` (v16ubuntu1)
  - `linux-image-generic` (Linux 7.0 ABI)
  - `systemd` / `udev` (v259.9-0ubuntu0.1)
  - `systemd-boot` / `systemd-boot-efi`
  - `util-linux`, `coreutils`, `iproute2`

### 4.2 Configuration Specification
In APT and Debian/Ubuntu terminology, repository components (`main`, `universe`, `restricted`, `multiverse`) are distinct from release suites or pockets (`resolute`, `resolute-updates`, `resolute-security`). 

Configuring release pocket names inside `Repositories=` causes APT to warn of invalid components. Furthermore, configuring a timestamped `Mirror=` without `Snapshot=` causes mkosi's internal resolver to leave `snapshot=None`, which falls back to live, unpinned queries against `security.ubuntu.com`.

The correct, fully supported configuration uses mkosi's native snapshot directive:
```ini
[Distribution]
Distribution=ubuntu
Release=resolute
Snapshot=20261125T000000Z
Repositories=universe
RepositoryKeyCheck=yes
```
Under this configuration:
1. `mkosi` automatically includes component `main` and appends `universe`.
2. `mkosi` generates three distinct DEB822 repository stanzas for `resolute`, `resolute-updates`, and `resolute-security`, populating each stanza with `Snapshot: 20261125T000000Z`.
3. APT routes all package downloads—including security updates—deterministically through `snapshot.ubuntu.com`.
4. The build manifest records the snapshot ID and cryptographic `InRelease` digests for all three pockets.

### 4.3 Chroot Post-Installation Execution Context (`mkosi.postinst.chroot`)
In mkosi v26, scripts named `mkosi.postinst` execute in the host sandbox outside the image chroot. While wrapper commands for `useradd` and `groupadd` redirect to the build root, native utilities such as `passwd` and `usermod` operate on host databases, failing with `passwd: user 'quasar' does not exist`.

Appending the `.chroot` suffix (`images/mkosi/mkosi.postinst.chroot`) ensures the script runs inside the target rootfs environment (`/buildroot` mounted as `/`), allowing all account provisioning, group additions, password lockouts, and shadow verifications to execute natively against `/etc/passwd` and `/etc/shadow`.

---

## 5. Engineering Area 4: UKI Optimization & Empirical Storage Targets

### 5.1 Selective Storage & Filesystem Module Closure
To eliminate the 747.9 MiB UKI bloat without disabling module initrd generation, `KernelModulesInitrdInclude` is populated with the complete transitive dependency closure for storage and boot:

```ini
KernelModulesInitrdInclude=
    virtio
    virtio_ring
    virtio_pci
    virtio_pci_modern_dev
    virtio_blk
    virtio_scsi
    ahci
    libahci
    nvme
    nvme_core
    sd_mod
    scsi_mod
    ext4
    crc16
    mbcache
    btrfs
    libcrc32c
    xxhash
    zstd_decompress
    dm_mod
    dm_crypt
```

- **Transitive Dependency Closure:** `mkosi/kmod.py` automatically runs `modinfo` to resolve all `depends` and `softdep` dependencies for the listed modules, pulling in CRC helpers, crypto modules, and bus drivers.
- **Root Filesystem Integrity:** All peripheral modules (Ethernet, WiFi, Bluetooth, sound, CAN, camera V4L2, serial converters, GPUs) remain installed in `/usr/lib/modules/7.0.0-44-generic/` on the root filesystem and load via `systemd-udevd` post-switch-root.

### 5.2 Empirical Measurement Targets
Rather than claiming guaranteed sizing, we establish empirical targets to be measured and validated during the build gate:
- **UKI Size Target:** ~60 MiB (Measurement Threshold: strictly < 100 MiB).
- **ESP Partition Target:** 512 MiB (`SizeMinBytes=512M`, `SizeMaxBytes=512M`).
  - Headroom validation: At ~60 MiB per UKI, a 512 MiB ESP holds the primary UKI, the fallback UKI, and diagnostic stubs with over 300 MiB of reserve capacity.

### 5.3 Artifact Separation
- Prototype artifact `artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2` remains untouched.
- Hardened candidate outputs to `artifacts/phase-1.1.1/quasar-os-0.1.1.1-x86_64.qcow2`.

---

## 6. Revised Implementation Sequence

```mermaid
flowchart TD
    Gate["HUMAN AUTHORIZATION GATE<br/>Select Option A (External VM / CI)<br/>or Option B (Host uidmap)"] --> Step1
    Step1["Step 1: Configure Builder Environment<br/>Setup rootless environment based on selected path"] --> Step2
    Step2["Step 2: Update mkosi Configuration<br/>Pin snapshot 20261125T000000Z<br/>Add selective KernelModulesInitrdInclude<br/>Configure non-root user 'quasar'"] --> Step3
    Step3["Step 3: Update Partition Sizing<br/>Set ESP SizeMinBytes=512M in 00-esp.conf"] --> Step4
    Step4["Step 4: Execute Hardened Build<br/>Output to artifacts/phase-1.1.1/"] --> Step5
    Step5["Step 5: Interactive Verification<br/>Execute test-boot-hardened.sh<br/>Verify non-root login & multi-user.target"] --> Step6
    Step6["Step 6: Measurement Sign-off<br/>Record exact UKI size and ESP geometry"]
```

---

## 7. Host Safety & Risk Matrix

| Risk | Severity | Mitigation Strategy |
| :--- | :--- | :--- |
| **Root Daemon Compromise** | CRITICAL | Rootful Docker is eliminated. Only Option A (External VM / CI) or Option B (User-namespace Rootless) is permitted. |
| **Prototype Overwrite** | HIGH | Build and test scripts reference distinct directories (`phase-1.1.1`) and separate artifact filenames. |
| **Missing Boot Driver** | HIGH | Full VirtIO, NVMe, AHCI, Ext4, and Btrfs dependency closure is included in `KernelModulesInitrdInclude`. Test boots will fail early if `/sysroot` cannot be mounted. |
| **Account Lockout on Serial** | MEDIUM | Pre-seeded user `quasar` with verified PAM credentials is confirmed during interactive automated login testing. |
