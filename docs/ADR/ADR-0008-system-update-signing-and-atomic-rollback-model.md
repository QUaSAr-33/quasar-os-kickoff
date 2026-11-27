# ADR-0008: System Update, Rollback Models, Workstation Btrfs Recovery, and Edge A/B sysupdate

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), Release & Security Engineering Lead  
**Consulted:** `docs/PROJECT_CHARTER.md`, `docs/SYSTEM_ARCHITECTURE.md`, `AGENTS.md`  

---

## 1. Context and Problem Statement

Robotics deployments have fundamentally divergent update requirements depending on product edition:
1. **Workstation Edition (Developer-Facing):** Engineers need flexibility to install standard packages, compile out-of-tree hardware drivers (DKMS), and configure tools without fighting a rigid read-only OS. When a graphics driver update or kernel package fails, they need rapid bootloader-level snapshot recovery to return to a working workstation.
2. **Edge Edition (Robot Companion Computer / SBC):** Embedded computers on physical robots operate headless, often with unreliable power (subject to sudden battery cutoff) and remote network connectivity. Mutable package managers (`apt`) on Edge devices invite corruption, broken dependencies, and unrecoverable states.
3. **Rollback Performance Reality:** Arbitrary marketing guarantees like "guaranteed rollback in under 30 seconds" are technically unverified, as rollback speed depends heavily on storage hardware, UEFI POST duration, and reboot times. Performance must be framed as empirical benchmarks to establish.

## 2. Options Considered

- **Workstation Update & Recovery Model:**
  - Option A: **Btrfs Subvolume Architecture (`@`, `@home`, `@projects`, `@var_log`) + Snapper + Bootloader Integration**
  - Option B: **Dual A/B Partitions for Workstation** (Rejected: duplicates 50+ GB disk space, rigid for developer package installations)
  - Option C: **OSTree / Flatpak Layering** (Rejected: high friction with DKMS kernel drivers and CUDA)
- **Edge Deployment Update Model:**
  - Option 1: **Atomic A/B Image Updates via `systemd-sysupdate` + `systemd-repart` + `dm-verity`**
  - Option 2: **Package-based `apt upgrade` on Edge** (Rejected: fatal risk of mid-transaction power loss corruption)

## 3. Evaluation Criteria

- **Edition Fitness:** Match developer ergonomics on Workstation with absolute fail-safe immutability on Edge.
- **Power-Fail Resilience:** Protection against sudden power loss during system update transactions.
- **Recovery Access:** Ability to select known-good states directly from the bootloader without network access.
- **Maintenance Overhead:** Leverage upstream systemd and filesystem primitives rather than bespoke update daemons.

## 4. Decision

**Adopt a Dual-Edition Update Architecture: Btrfs Subvolumes with Snapper snapshot recovery for the Workstation Edition, and atomic A/B image updates via `systemd-sysupdate` with dm-verity for the Edge Edition.**

### Architecture Comparison by Edition:

| Dimension | Workstation Edition (Developer Focus) | Edge Edition (Deployed Robot Focus) |
|---|---|---|
| **Target Hardware** | x86_64 Desktop Workstations, Laptops | x86_64 / ARM64 Single Board Computers, Robot PCs |
| **Filesystem Architecture** | Btrfs with dedicated subvolumes (`@`, `@home`, `@projects`, `@var_log`) | Raw disk with dual A/B partitions, verified via `dm-verity` |
| **Update Mechanism** | Pinned APT repositories with Snapper pre/post hooks | `systemd-sysupdate` streaming signed, atomic image payloads |
| **Filesystem State** | Read-write, mutable with CoW snapshots | Read-only immutable rootfs (`usr` read-only), ephemeral/persistent `/var` |
| **Power-Fail Strategy** | Btrfs CoW metadata journalling | Atomic partition slot swap (`try-boot` logic in systemd-boot) |
| **Rollback Trigger** | Manual selection from UEFI bootloader menu or `quasar-rollback` CLI | Automatic hardware watchdog / boot-counter fallback to slot B |

### Detailed Subsystem Architecture:

#### A. Workstation Edition: Btrfs + Snapper Bootloader Recovery
1. **Subvolume Separation:**
   - Root `@` is snapshotted automatically before (`pre`) and after (`post`) any package operation via `/etc/apt/apt.conf.d/80-quasar-snapper`.
   - `@home` (user dotfiles and documents), `@projects` (git repositories), and `@var_log` (diagnostics database and journal) are distinct subvolumes, **guaranteeing user data and crash evidence are NEVER reverted when the OS root is rolled back**.
2. **Bootloader Integration & Technical Nuance:**
   - Evaluates `systemd-boot` with `kernel-install` snapshot hooks, or GRUB with `grub-btrfs`.
   - **Identified Limitations & Mitigations:**
     - *Btrfs Metadata Exhaustion:* Automated Snapper retention policy strictly limits snapshots (max 5 hourly, 7 daily) to avoid metadata allocation exhaustion.
     - *Bootloader Sparse File Quirks:* Boot partition `/boot/efi` resides on standard FAT32 / vfat, keeping bootloader binaries separate from Btrfs root.
3. **Rollback Benchmark:**
   - Frame recovery duration as an empirical benchmark to establish: Target clean reboot into a prior snapshot within typical hardware reboot cycles, rather than making unverified "30-second" claims.

#### B. Edge Edition: `systemd-sysupdate` Atomic Image Updates (Phase 6 Architecture)
1. **Systemd Primitives:**
   - Uses `systemd-sysupdate` to query, download, and apply signed OS partition images.
   - Uses `systemd-repart` to grow and configure partitions dynamically on first boot.
2. **A/B Slot Swapping & dm-verity:**
   - Dual root partitions: Root-A and Root-B.
   - Updates write directly to the passive partition.
   - Upon completion, the bootloader boot counter is set for the new slot.
   - If boot fails or the hardware watchdog trips before `systemd-boot-check-good.service` runs, the bootloader automatically reverts to the previous working partition slot.
   - Root filesystems are verified cryptographically via `dm-verity` signatures, preventing unauthorized tampering on physical robots.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Zero Developer Friction on Workstation:** Developers retain full freedom to install headers, debug tools, and DKMS packages.
- **Fail-Safe Robot Deployments:** Deployed robots on Edge cannot be bricked by partial network drops or mid-flash power cuts.
- **Standard Linux Tooling:** Relies entirely on built-in Linux kernel and systemd tools, eliminating third-party agent dependencies.

### Negative Consequences & Mitigations
- *Two Update Models to Maintain:* Distinct pipelines for Workstation and Edge.  
  *Mitigation:* Workstation is the primary target for Phases 1–5. Edge image builders and sysupdate are staged for Phase 6.

## 6. Proof-of-Concept Validation Plan (Phase 1 Workstation / Phase 6 Edge)

1. **Phase 1 Workstation Snapshot Test:** In the Phase 1 QEMU VM, execute an APT package transaction; verify Snapper creates paired pre/post snapshots in `snapper list`.
2. **Phase 1 Rollback Smoke Test:** Deliberately break a configuration file in `/etc/`; reboot into the pre-snapshot subvolume; confirm system restores functionality.
3. **Phase 6 Edge sysupdate Test:** In a virtualized dual-slot VM, apply an image update via `systemd-sysupdate`; verify automatic A/B slot swap and watchdog fallback.
