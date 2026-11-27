# ADR-0009: Unified Kernel Image (UKI) Optimization, Storage Partitioning, and Boot Telemetry

**Status:** PROPOSED (Phase 1.1.1 Hardening)  
**Date:** November 2026  
**Deciders:** Principal Systems Architect, Core Linux Engineering Lead  
**Consulted:** `docs/PROJECT_CHARTER.md`, `AGENTS.md`, `docs/PHASE_1_1_ACCEPTANCE_AUDIT.md`, `docs/PHASE_1_1_1_HARDENING_PLAN.md`  

---

## 1. Context and Problem Statement

During the Phase 1.1 minimal bootable foundation milestone, two storage and telemetry anomalies occurred:
1. **UKI Bloat & ESP Exhaustion:** The generated Unified Kernel Image (`quasar-7.0.0-44-generic.efi`) measured **747.9 MiB**, forcing the EFI System Partition (ESP) to expand to 1.5 GiB (1500 MiB) to prevent `mcopy` disk-full errors. By default, `mkosi` without module filtering bundled all ~8,500 uncompressed kernel modules and firmware files into `initrd-kernel-modules-7.0.0-44-generic.img` (731 MiB zstd compressed).
2. **Serial Telemetry Suppression:** In systemd v259 (Ubuntu 26.04), `systemd-mute-console.socket` and `systemd-mute-console@.service` muted PID 1 and kernel logging to the serial console (`ttyS0`) during service startup. Furthermore, kernel command line `console=ttyS0 console=tty0` assigned `/dev/console` to the virtual framebuffer (`tty0`), silencing serial boot progress from test harnesses before `multi-user.target` was reached.

A principled architecture is required to prune the UKI to an efficient footprint, properly size the ESP for multi-kernel fallback retention, and guarantee uninhibited boot telemetry during automated testing.

---

## 2. Decision Drivers

- **Storage Efficiency:** An OS disk image should not waste ~1.5 GiB on an initrd containing drivers for obsolete or unrelated hardware.
- **Hardware Agility:** The system must still be capable of loading all hardware drivers (networking, USB, robotics sensors, CAN, GPUs) once booted into userspace.
- **Bootloader Immutability & Fallback:** The ESP must accommodate at least two complete UKIs (active + rollback) plus rescue tools.
- **Observability:** Automated headless test harnesses must reliably observe system startup through `multi-user.target` without relying on intermediate targets (`paths.target`).

---

## 3. Options Considered

### UKI Module Strategy:
- **Option A (Blind Monolithic UKI):** Bundle all distribution modules into the UKI (Phase 1.1 status quo). Consumes ~748 MiB per UKI; requires 1.5+ GiB ESP.
- **Option B (Zero Module Initrd):** Set `KernelModulesInitrd=no`. Relies entirely on built-in kernel drivers. Risks boot failure if VirtIO or storage drivers are built as loadable modules in Ubuntu generic kernels.
- **Option C (Selective Storage & Bus Initrd - Recommended):** Configure `KernelModulesInitrdInclude` with an explicit list of VirtIO, storage controller, and filesystem drivers. All remaining peripheral drivers remain on the root filesystem in `/usr/lib/modules/<version>/` and load on-demand via `systemd-udevd` after switch-root.

### Serial Console Strategy:
- **Option A (Disable systemd-mute-console Globally):** Mask or delete `systemd-mute-console` from the base image. Breaks clean display and TUI behavior in production installations.
- **Option B (Console Ordering & Test Drop-In - Recommended):** Change kernel command line order to `console=tty0 console=ttyS0,115200 systemd.show_status=1 systemd.journald.forward_to_console=1`. Provide a test-harness drop-in to prevent serial suppression during automated CI boots.

---

## 4. Decision

### 4.1 Selective UKI Kernel Module Inclusion
We adopt **Option C**. The `mkosi.conf` configuration will explicitly define `KernelModulesInitrdInclude` with:
- **Virtualization & Bus:** `virtio`, `virtio_ring`, `virtio_pci`, `virtio_pci_modern_dev`, `virtio_blk`, `virtio_scsi`
- **Physical Storage:** `ahci`, `libahci`, `nvme`, `nvme_core`, `sd_mod`, `scsi_mod`
- **Filesystems:** `ext4`, `crc16`, `mbcache`, `btrfs`, `libcrc32c`, `xxhash`, `zstd_decompress`
- **Device Mapper:** `dm_mod`, `dm_crypt`

All other kernel modules remain on the root filesystem under `/usr/lib/modules/7.0.0-44-generic/` and are loaded by `systemd-udevd` post-switch-root.

### 4.2 ESP Partition Geometry & Empirical Targets
With selective inclusion, the UKI footprint is targeted at **~60 MiB** (empirically validated strictly < 100 MiB).  
The ESP partition size in `images/mkosi/mkosi.repart/00-esp.conf` is targeted at **512 MiB** (`SizeMinBytes=512M`, `SizeMaxBytes=512M`).
These values are treated as empirical benchmarks to validate under actual build measurements rather than rigid guarantees.

At ~60 MiB per UKI, a 512 MiB ESP comfortably accommodates:
1. Primary UKI: ~60 MiB target
2. Fallback UKI (rollback): ~60 MiB target
3. Emergency recovery UKI: ~60 MiB target
4. systemd-boot binaries and NVRAM variables: ~10 MiB
5. Reserve safety headroom: > 300 MiB

### 4.3 Serial Telemetry & Authentication Architecture
We adopt **Option B**:
- Production images retain default console configurations; `systemd-mute-console` remains operational for production TUI/display integrity.
- Root autologin and static default credentials are permanently eliminated from the base image. Both root and user `quasar` accounts remain strictly locked on disk in the published candidate image.
- Ephemeral test-only authentication is provisioned transiently in runtime memory via SMBIOS type 11 (systemd credentials) during automated CI testing.
- Test-specific telemetry parameters (`console=tty0 console=ttyS0,115200 systemd.show_status=1 systemd.journald.forward_to_console=1`) are injected dynamically via QEMU during automated test execution.
- Automated tests verify `multi-user.target`, `serial-getty@ttyS0`, authenticated non-root login as `quasar`, and in-guest command probes.


---

## 5. Consequences & Trade-offs

### Positive
- **92% UKI Size Reduction:** Drops UKI from 748 MiB to ~60 MiB.
- **1 GiB Disk Savings:** Frees 1.0 GiB of raw disk space from the virtual image.
- **Uncompromised Hardware Support:** Complete driver package remains fully available on the root filesystem for robotics and sensory peripherals.
- **Reliable CI/Test Automation:** Unambiguous serial telemetry up to `multi-user.target` eliminates false positives in test scripts.

### Negative & Mitigations
- *Risk of Missing Storage Driver on Exotic Bare-Metal Hardware:*  
  *Mitigation:* The inclusion list covers standard VirtIO, NVMe, and SATA controllers. Additional block controller patterns can be added to `KernelModulesInitrdInclude` as bare-metal targets are qualified in later phases.
