# ADR-0003: Desktop Shell and Robotics Hub Architecture

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), UI/UX Lead  
**Consulted:** `docs/PROJECT_CHARTER.md`, `docs/SYSTEM_ARCHITECTURE.md`, `AGENTS.md`  

---

## 1. Context and Problem Statement

Robotics workstations demand a responsive desktop environment supporting hardware-accelerated 3D tools, multiple high-resolution displays, Wayland protocols, and a dedicated platform control center (**Robotics Hub**).
Key engineering constraints:
1. Memory must be conserved for heavy engineering tools (compilers, simulators, perception pipelines) on an 8 GB RAM baseline.
2. Custom Wayland compositors (written from scratch) are rejected as massive, unnecessary engineering overhead violating `AGENTS.md`.
3. Memory targets (350 MB, 520 MB, 650 MB, 1.2 GB) and boot times must be treated as **empirical benchmarks to establish and validate**, not marketing claims or rigid guarantees.

## 2. Options Considered

- **Base Desktop Environment:**
  - Option A: **KDE Plasma 6 (Wayland session)**
  - Option B: **GNOME 4x / Mutter**
  - Option C: **Custom wlroots / Smithay compositor** (Rejected: huge maintenance cost)
  - Option D: **XFCE (X11)** (Rejected: legacy display server, poor Wayland roadmap)
- **Robotics Hub Application Framework:**
  - Option 1: **Native compiled UI (Qt6/QML with Rust backend core)**
  - Option 2: **Electron / Chromium wrapper** (Rejected: excessive memory waste)
  - Option 3: **Python (PySide6 / PyQt)** (Secondary utility scripts, but not main Hub)

## 3. Evaluation Criteria

- **Wayland Maturity & Display Features:** Multi-monitor fractional scaling, PipeWire screen sharing, color management.
- **Resource Footprint:** Benchmark idle memory usage and CPU wakeups.
- **Integration with System IPC:** Clean native integration with D-Bus (`org.quasar.*`).
- **Packaging Stability:** Alignment with upstream LTS distributions.

## 4. Decision

**Adopt KDE Plasma 6 (Wayland) as the system desktop environment, and build the Robotics Hub (`quasar-hub`) as a native Qt6/QML desktop application powered by a Rust backend core.**

### Subsystem Architecture:
1. **Desktop Shell (KDE Plasma 6 on Wayland):**
   - Evaluates upstream Ubuntu 26.04 packages (tracking KDE Plasma 6.x LTS series and Qt 6.x LTS).
   - Provides standard display management, audio routing (PipeWire), power management, and accessibility out of the box.
   - Configured with a clean, dark-mode, distraction-free QUASAR desktop profile.
2. **Robotics Hub Application (`quasar-hub`):**
   - Serves as the developer's mission control for hardware discovery, project enclaves, and incident timelines.
   - Built with a **Rust backend core** (for async D-Bus communication, device polling, and SQLite queries) and a **Qt6/QML frontend** (for hardware-accelerated fluid UI rendering).
   - **Phase 1 Scope:** A lightweight single-window desktop dashboard showing system health (CPU/RAM/storage), Btrfs snapshot count, and real-time USB hardware presence.

### Performance Benchmarks (Empirical Targets to Establish):
Performance metrics are defined as **benchmarks to establish and track**, not guaranteed marketing promises:
- **Benchmark 1 (Headless Base OS):** Target ~350 MB RAM RSS at `multi-user.target`.
- **Benchmark 2 (Desktop Shell Idle):** Target ~520 MB RAM RSS at `graphical.target` (Plasma 6 Wayland session with zero user apps).
- **Benchmark 3 (Baseline Platform Services Active):** Target ~650 MB RAM RSS (Desktop + `quasard-*` daemons + `quasar-hub` open).
- **Benchmark 4 (Active Development Baseline):** Target 1.2 GB – 2.5 GB RAM RSS (Desktop + Hub + active project enclave + code editor), leaving ≥ 5.5 GB RAM free for compilers and simulation on an 8 GB workstation.
- **Boot Time Target:** Remove the rigid "8-second boot guarantee". Systemd boot time depends on hypervisor virtual disk I/O and firmware initialization. The benchmark target is systemd userspace initialization under 12 seconds on standard virtualized NVMe storage.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Production-Grade Display Stack:** Leverages millions of hours of upstream KDE/KWin testing on Wayland protocols.
- **Memory Conservation:** Consumes significantly less memory than GNOME, leaving maximum headroom for robotics workloads.
- **Native IPC Integration:** Qt6 and Rust integrate seamlessly with Linux D-Bus and Polkit.

### Negative Consequences & Mitigations
- *Qt / Plasma Version Packaging:* Ubuntu 26.04 may package an earlier minor version than the absolute latest upstream release.  
  *Mitigation:* Standardize on the supported distribution package versions to preserve stability and avoid packaging maintenance sprawl.

## 6. Proof-of-Concept Validation Plan (Phase 1)

1. **Memory Measurement Benchmark:** Inside the Phase 1 QEMU VM, measure memory usage across all 4 benchmark tiers using `free -m`, `systemd-cgtop`, and `ps_mem`. Record exact numbers as baseline telemetry.
2. **Wayland Acceleration Smoke Test:** Run Wayland client tests (`vkcube`, `glxgears`) inside the VM with virtio-gpu to confirm 3D acceleration.
3. **Hub Window Render Test:** Launch the minimal Qt6/QML Hub window in the VM and verify responsive rendering and low CPU idle usage (<1%).
