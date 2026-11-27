# QUASAR OS — Phase 1 Minimum Viable Product (MVP) Specification (Hardened)

**Status:** APPROVED FOR PHASE 1 IMPLEMENTATION BASELINE  
**Target Delivery:** Phase 1 (Q1 2027)  
**Governing Rule:** `AGENTS.md` (Host preservation, VM-first validation, no host modifications)  

---

## 1. MVP Purpose & Scope Reduction

Following the Phase 0.1 architectural hardening, the Phase 1 MVP is strictly reduced to the **smallest independently testable workstation prototype**. Its sole objective is to prove the foundational Linux OS platform, reproducible virtualization, hardware discovery skeleton, and diagnostic ingestion.

All complex application suites, bare-metal installers, and AI agent execution systems are intentionally deferred to subsequent phases.

The MVP is delivered strictly as a **reproducible, virtualized x86_64 QCOW2 disk image (`quasar-workstation-mvp.qcow2`)** built via `mkosi` and executed in disposable QEMU/KVM virtual machines.

---

## 2. Reduced In-Scope Phase 1 Deliverables

### 2.1 Reproducible Virtual Workstation Image (QCOW2)
- Built via `mkosi` (subject to first VM build proof-of-concept) using pinned Ubuntu 26.04 LTS package snapshots.
- Btrfs subvolume layout:
  - `@` -> `/` (Root system)
  - `@home` -> `/home` (User data)
  - `@projects` -> `/var/quasar/projects` (Isolated project enclaves)
  - `@var_log` -> `/var/log` (Persistent diagnostics & journal)
- Snapper pre/post package snapshot hooks configured.
- Minimal KDE Plasma 6 Wayland desktop session with basic QUASAR dark theme.

### 2.2 Core Hardware Discovery Skeleton (`quasard-hardware`)
- Lightweight Rust daemon listening to kernel uevents via udev netlink.
- Detection of standard USB UART bridges (FTDI, CP210x, CH340, STM32 CDC-ACM, RP2040).
- Deterministic URN generation (`urn:quasar:device:usb:...`) and stable symlinks under `/dev/quasar/by-id/`.
- Fallback handling using USB bus topology when hardware serial numbers are absent.
- Basic D-Bus lifecycle signal emission (`DeviceAdded`, `DeviceRemoved`).

### 2.3 Diagnostics Ingestion Foundation (`quasard-diagnostics`)
- Lightweight Rust daemon reading `systemd-journald` via native `sd-journal` C API.
- Embedded SQLite (WAL mode) store indexing structured timestamps, severity, subsystem, and log message.
- Basic D-Bus query method for retrieving recent log events.

### 2.4 Minimal Desktop Control Window (`quasar-hub` Skeleton)
- Single-window native Qt6/QML desktop application with Rust backend.
- Displays live system status: CPU utilization, RAM usage, storage consumption, Btrfs snapshot count.
- Displays real-time connected USB device list queried from `quasard-hardware`.

### 2.5 Automated QEMU VM Verification Harness
- Python-driven test script using QEMU QMP and serial console.
- Boots `quasar-workstation-mvp.qcow2` headlessly in CI without touching the host OS.
- Injects a simulated USB serial device via QMP (`device_add usb-serial`) and asserts that `quasard-hardware` detects it within 10 ms.
- Records memory usage benchmarks at `multi-user.target` and `graphical.target`.

---

## 3. Explicitly Deferred Features (Out of Phase 1 Scope)

To guarantee quality, host safety, and focus, the following capabilities are **explicitly excluded from Phase 1**:

| Excluded Component | Justification | Deferred Milestone |
|---|---|---|
| **Complete Graphical Installer (Calamares) & Live ISO** | Eliminates live-squashfs packaging complexity; testing remains 100% virtualized in QEMU. | Phase 6 |
| **AI Agent System & Copilot Execution** | AI security architecture requires complex gateway/sandbox machinery; focus remains on OS foundation first. | Phase 5 |
| **Custom Public APT Repository Infrastructure** | Phase 1 packages are bundled directly into the local `mkosi` rootfs tree. | Phase 2 / Phase 3 |
| **Edge Edition Image & `systemd-sysupdate`** | Workstation foundation must be proven before embedded SBC images are generated. | Phase 6 |
| **Heavy Engineering Workspaces (ROS 2 Desktop, Gazebo, Isaac Sim, KiCad)** | Heavy toolchains violate early prototype memory budgets and clutter the minimal baseline. | Phase 4 |
| **Physical Actuation Interfaces & Motor Controllers** | Physical actuation is prohibited during early platform validation. | Phase 4 |

---

## 4. Empirical Performance Benchmarks (To Establish in Phase 1)

All performance values are defined as **empirical benchmarks to establish and record**, NOT guaranteed marketing promises:

| Benchmark Tier | Target Workload | Measurement Tool | Target Benchmark Range |
|---|---|---|---|
| **Tier 1: Minimal Base Headless** | Clean boot to `multi-user.target` (No GUI, core systemd daemons only) | `free -m` / `systemd-cgtop` | ~350 MB RAM RSS |
| **Tier 2: Desktop Shell Idle** | Clean boot to `graphical.target` (KDE Plasma 6 Wayland session, zero user apps) | `ps_mem` / `free -m` | ~520 MB RAM RSS |
| **Tier 3: Platform Services Active** | Desktop + `quasard-hardware` + `quasard-diagnostics` + `quasar-hub` open | `systemd-cgtop` | ~650 MB RAM RSS |
| **Tier 4: Active Development Baseline** | Desktop + Hub + active Podman enclave + code editor | `systemd-cgtop` | ~1.2 GB – 2.5 GB RAM RSS |
| **Boot Duration Benchmark** | UEFI firmware handoff to desktop ready | `systemd-analyze` | Target userspace init < 12s on virtual NVMe |

---

## 5. Phase 1 Exit Criteria

1. **Host Zero-Touch Invariant:** Verified that zero packages were installed, zero configuration files were modified, and zero root commands ran on the host OS.
2. **Reproducible VM Disk Image:** `mkosi` builds `quasar-workstation-mvp.qcow2` cleanly and deterministically in CI.
3. **Automated QEMU Smoke Boot:** The QCOW2 image boots to desktop in QEMU with zero failed systemd units (`systemctl --failed` returns 0).
4. **Hardware Discovery Proof:** Simulated USB serial insertion via QMP is detected and published to the D-Bus bus by `quasard-hardware`.
5. **Observability Proof:** System log messages are indexed into SQLite by `quasard-diagnostics` and queryable via D-Bus.
6. **Hub Visualization Proof:** The minimal `quasar-hub` window renders system status and the detected USB device.
