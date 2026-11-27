# QUASAR OS — Phase 0.1 Architecture Review & Hardening Report

**Status:** HARDENED ARCHITECTURAL BASELINE  
**Author:** Antigravity (Principal Systems Architect)  
**Date:** November 2026 (Phase 0.1 Revision)  
**Scope:** Architecture hardening, risk mitigation, boundary definitions, decision classification, and Phase 1 scope reduction.  
**Governing Rule:** `AGENTS.md` (Host preservation, VM-first validation, no host modifications)  

---

## 1. Executive Summary & Hardening Objectives

Following review of the initial Phase 0 draft, this document hardens the architecture of QUASAR OS. It addresses seven critical architectural domains: environment isolation rigor, AI security boundaries, update/rollback models, device broker scope, performance benchmarks, base system packaging, and Phase 1 scope reduction.

Implementation remains **strictly unauthorized** until this hardened architecture receives explicit human approval.

---

## 2. Hardened Architectural Domains

### 2.1 Environment Isolation: Podman Enclaves vs. Distrobox
- **Finding:** Blurring project containerization with Distrobox compromised security and reproducibility. Distrobox mounts the user's host `$HOME` wholesale, sharing dotfiles, SSH keys, credentials, and unrelated repositories.
- **Hardened Decision:** Enforce a strict dual-tier model ([ADR-0005](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0005-project-and-environment-isolation-strategy.md)):
  1. **Primary (Mandatory for Projects & CI): Project-Isolated Rootless Podman Enclaves.**
     - Strictly scoped volume mounts: `/workspace` (project dir) and `/cache` (project build cache).
     - **Host `$HOME` is unmounted**; no access to credentials or dotfiles.
     - Specific device nodes passed via `--device` based on explicit Polkit leases.
     - Pinned OCI image digests (`sha256:...`) and declarative lockfiles (`quasar-lock.yaml`).
  2. **Secondary (Optional): Distrobox.**
     - Retained strictly as an optional developer convenience tool for unconfined interactive terminal exploration.

### 2.2 AI Security Architecture: Decomposed Containment & Hardware Interlocks
- **Finding:** A monolithic AI daemon is an unacceptable security hazard. Relying on software or cryptographic controls to prevent unintended robot actuation is a dangerous fallacy. Software policies can have bugs, misconfigurations, or privilege escalations.
- **Hardened Decision:** Decompose AI security into four distinct architectural components with zero direct actuation permissions and independent hardware safety interlocks ([ADR-0007](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0007-ai-model-gateway-and-safety-execution-sandbox.md)):
  1. **AI Model Gateway (`quasard-ai-gateway`):** Has external network access strictly to communicate with upstream cloud models (Gemini, Anthropic, OpenAI) or local LLMs (Ollama). Strips private keys, credentials, and tokens from prompts.
  2. **Policy and Authorization Service (`quasard-ai-policy`):** Evaluates proposed tool calls. **Physical actuation commands are hard-blocked** (HTTP 403 / Policy Violation). Writes immutable records to the audit log.
  3. **AI Execution Sandbox (`bwrap`):** Ephemeral unprivileged Bubblewrap container with **ZERO network access (`--unshare-net`)**. Read-only binds for system tools (`/usr`, `/bin`). Ephemeral `tmpfs` for build/test scratch. Cannot communicate with cloud models or the internet.
  4. **Host-Side Action Broker:** Trusted host platform daemon that applies user-approved staged patches (`staged.patch`) to the project workspace on disk. Cannot be called directly by the execution sandbox.
  5. **Controlled Dependency Downloads:** When AI-generated code requires an external package, the zero-network execution sandbox cannot fetch it. An isolated download worker fetches the specific pinned package hash only upon user approval.
  6. **Independent Hardware Safety Boundaries:** Physical hardware safety does NOT rely on software or AI policies:
     - Hardwired physical emergency stop (E-stop) cutting direct actuator power.
     - Certified industrial safety relays and mechanical limit switches.
     - Hardware watchdog timers in microcontrollers requiring continuous microsecond heartbeats from dedicated real-time control loops.
     - Keyed physical actuator power switch remaining open/unpowered during workstation bring-up.

### 2.3 Rollback and Updates: Workstation Btrfs vs. Edge `systemd-sysupdate`
- **Finding:** Conflating developer workstation recovery with deployed robot updates created contradictions. Arbitrary claims of "guaranteed rollback in under 30 seconds" were technically unverified.
- **Hardened Decision:** Formally separate update models by product edition ([ADR-0008](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0008-system-update-signing-and-atomic-rollback-model.md)):
  1. **Workstation Edition:** Uses Btrfs subvolumes (`@`, `@home`, `@projects`, `@var_log`) + Snapper pre/post package hooks and bootloader integration. Preserves developer package flexibility and DKMS builds while enabling instant reboot into a working rootfs snapshot. User files and project code are never reverted. Rollback time is framed as an empirical benchmark to establish based on hardware reboot duration, not a 30-second guarantee.
  2. **Edge Edition (Deferred to Phase 6):** Uses dual A/B partitions, `systemd-repart`, and `systemd-sysupdate` with `dm-verity` authenticated read-only root filesystems and automatic hardware watchdog fallback.

### 2.4 Device Broker: Discovery & Lifecycle Service (NOT a Sensor Data Broker)
- **Finding:** Suggesting that the device broker would transport video streams, CAN traffic, and point clouds would create a severe CPU and latency bottleneck.
- **Hardened Decision:** Define `quasard-hardware` strictly as a **Discovery, Metadata, Lifecycle, and Authorization Service** ([ADR-0004](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0004-device-broker-daemon-and-ipc-bus.md)):
  - **Control Plane:** Debounced netlink hotplug handling (50 ms), persistent URN synthesis, stable symlink creation under `/dev/quasar/by-id/`, bus topology fallback, and dynamic Polkit POSIX ACL delegation.
  - **Data Plane (Direct Access):** High-throughput sensor streams bypass the broker entirely:
    - *Video:* Direct V4L2 (`/dev/video*`) via `libcamera`, `OpenCV`, `GStreamer`.
    - *IMU/Sensors:* Direct Linux IIO (`/dev/iio:device*`) via `libiio` and sysfs buffers.
    - *CAN Bus:* Direct SocketCAN (`socket(PF_CAN, SOCK_RAW, CAN_RAW)`) via standard network sockets.
    - *Serial:* Direct POSIX termios serial interfaces (`/dev/quasar/by-id/...`).
    - *Probes:* Direct USB communication via `OpenOCD`, `esptool`, `dfu-util`.

### 2.5 Performance Benchmarks & Measurement Methodology
- **Finding:** Unreconciled memory targets (350 MB, 520 MB, 650 MB, 1.2 GB) and rigid boot guarantees (8 seconds) needed empirical framing and rigorous measurement definitions.
- **Hardened Decision:** Frame all performance figures as **empirical benchmarks to establish and record** across four explicit workload tiers ([ADR-0003](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0003-desktop-shell-and-robotics-hub-architecture.md), [docs/MVP_SPEC.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/MVP_SPEC.md)):
  - **Tier 1 (Minimal Base Headless):** Measured via `free -m` and `systemd-cgtop` at `multi-user.target`. Benchmark target: ~350 MB RAM RSS.
  - **Tier 2 (Desktop Shell Idle):** Measured at `graphical.target` (Plasma 6 Wayland session with zero user apps). Benchmark target: ~520 MB RAM RSS.
  - **Tier 3 (Platform Services Active):** Measured with Desktop + `quasard-hardware` + `quasard-diagnostics` + `quasar-hub` open. Benchmark target: ~650 MB RAM RSS.
  - **Tier 4 (Active Development Baseline):** Measured with Desktop + Hub + active Podman enclave + code editor. Benchmark target: ~1.2 GB – 2.5 GB RAM RSS.
  - **Boot Duration Target:** Remove rigid 8s guarantee. Boot duration is recorded via `systemd-analyze` from UEFI handoff to desktop, targeting userspace initialization under 12 seconds on virtualized NVMe storage.

### 2.6 Base System: Pinned Source, Dependency Analysis & Desktop Packaging
- **Finding:** Blindly purging `snapd` or base components risks breaking desktop dependencies and meta-packages.
- **Hardened Decision:** Adopt Ubuntu 26.04 LTS via pinned snapshot mirrors, subject to strict dependency analysis ([ADR-0001](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0001-base-os-distribution-and-release-cadence.md)):
  - In Phase 1 VM builds, a formal dependency graph analysis (`apt-cache rdepends`) will determine whether any required desktop utilities depend on snapd. If snapd is removed, replacement native packages must be validated in CI.
  - Evaluate KDE Plasma 6.x LTS and Qt 6.x LTS packages from upstream Ubuntu archive. If upstream freezes on an earlier minor version, QUASAR standardizes on the supported upstream package versions to preserve stability.
  - Keep `mkosi` as the proposed image builder, **subject to a successful first VM build proof-of-concept in Phase 1**.

### 2.7 Reduced Phase 1 MVP Scope
- **Finding:** The initial Phase 0 MVP attempted too much (full installer, AI copilot, custom repo, Edge image).
- **Hardened Decision:** Radically reduce Phase 1 to the **smallest independently testable virtual workstation prototype** ([docs/MVP_SPEC.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/MVP_SPEC.md)):
  - Reproducible x86_64 QCOW2 image via `mkosi`.
  - Base OS foundation (Btrfs subvolumes `@`, `@home`, `@projects`, `@var_log`, basic Plasma desktop boot in QEMU).
  - Hardware discovery skeleton (`quasard-hardware` detecting simulated USB UART via QMP).
  - Diagnostics foundation (`quasard-diagnostics` reading system journal).
  - Minimal `quasar-hub` desktop window showing system status and detected hardware.
  - **Explicitly deferred:** Calamares installer, AI agent system, custom package repository, Edge edition, heavy toolchains.

---

## 3. Comprehensive Decision Register

### 3.1 Accepted Decisions
1. **Ubuntu 26.04 LTS Minimal Base:** Pinned snapshot tree providing Tier 1 ROS 2 compatibility, deep driver support, and long-term stability ([ADR-0001](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0001-base-os-distribution-and-release-cadence.md)).
2. **`mkosi` for Phase 1 VM Image Generation:** Declarative, unprivileged QCOW2 builds for CI and local QEMU testing ([ADR-0002](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0002-reproducible-image-builder-and-installer.md)).
3. **KDE Plasma 6 (Wayland) + Native Qt6/QML/Rust Robotics Hub:** Low idle memory footprint, proven Wayland display stack, native D-Bus integration ([ADR-0003](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0003-desktop-shell-and-robotics-hub-architecture.md)).
4. **`quasard-hardware` Metadata Service:** Rust daemon handling discovery, URN synthesis, lifecycle events, and Polkit ACL delegation, with direct Linux kernel data planes for sensor streams ([ADR-0004](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0004-device-broker-daemon-and-ipc-bus.md)).
5. **Project-Isolated Rootless Podman Enclaves:** Mandatory hermetic project isolation; unmounted host `$HOME`; explicit `/workspace` and `/cache` mounts; leased device passthrough; pinned OCI digests and lockfiles ([ADR-0005](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0005-project-and-environment-isolation-strategy.md)).
6. **Two-Tier Observability Engine:** Embedded SQLite (WAL mode) store for discrete diagnostic logs, referencing external MCAP files for continuous high-rate sensor streams ([ADR-0006](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0006-diagnostics-event-model-and-observability-store.md)).
7. **Decomposed 4-Part AI Security Subsystem:** Gateway, Policy Service, zero-network Bubblewrap sandbox (`--unshare-net`), Host Action Broker, and independent hardware safety interlocks. Zero direct physical actuation permissions in initial releases ([ADR-0007](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0007-ai-model-gateway-and-safety-execution-sandbox.md)).
8. **Workstation Btrfs Recovery & Edge `systemd-sysupdate`:** Btrfs subvolumes with Snapper bootloader recovery for Workstation; atomic A/B `systemd-sysupdate` with `dm-verity` for Edge ([ADR-0008](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0008-system-update-signing-and-atomic-rollback-model.md)).

### 3.2 Rejected Decisions
1. **REJECTED: Universal Sensor Data Broker:** Routing camera video frames, CAN frames, or point clouds through a central userspace broker causes fatal CPU saturation and packet drops.
2. **REJECTED: Distrobox as Primary Project Isolation:** Distrobox mounts host `$HOME` wholesale, exposing private keys and dotfiles. Retained strictly as an optional developer convenience shell.
3. **REJECTED: Custom Wayland Compositor from Scratch:** Rebuilding a display compositor wastes person-years and violates `AGENTS.md`.
4. **REJECTED: Monolithic AI Agent with Direct Shell Access:** Extreme security and actuation hazard. Direct subshell execution without sandboxing is strictly forbidden.
5. **REJECTED: Direct Physical Actuation Permissions for AI in Early Releases:** AI models must not directly energize motors, publish actuation commands, or modify live control setpoints.
6. **REJECTED: Blind / Destructive Removal of `snapd`:** Removing system components without dependency graph analysis risks breaking desktop meta-packages.
7. **REJECTED: All-in-One Database for Logs and High-Rate Telemetry:** Storing video frames and point clouds in SQLite or ClickHouse on an 8 GB workstation causes OOM crashes.
8. **REJECTED: Unverified Performance and Rollback Time Guarantees:** Marketing claims of "8-second boot" and "30-second rollback" are replaced with rigorous empirical benchmarks.

### 3.3 Unresolved Decisions (To Resolve in Phase 1 Prototyping)
1. **UNRESOLVED: `mkosi` Toolchain Validation:** Confirm whether `mkosi` builds the Ubuntu 26.04 minimal QCOW2 cleanly in an unprivileged container, or if a containerized `debootstrap` + `virt-make-fs` script is required as fallback.
2. **UNRESOLVED: Upstream Plasma / Qt Minor Version Snapshot:** Confirm exact minor versions packaged in Ubuntu 26.04 LTS archive (e.g. Plasma 6.4 vs 6.6; Qt 6.8 vs 6.10).
3. **UNRESOLVED: `snapd` Package Replacement Matrix:** Establish whether any required base utilities have hard snap dependencies in 26.04, and identify verified native `.deb` alternatives.
4. **UNRESOLVED: Bootloader Snapshot Hook Implementation:** Evaluate `systemd-boot` with `kernel-install` snapshot plugins versus GRUB with `grub-btrfs` for seamless snapshot booting.

---

## 4. Epistemic Classification

### Verified Facts
1. Host system is Pop!_OS (Linux x86_64). Zero host packages or files were modified during Phase 0 and Phase 0.1.
2. In-tree Linux kernel subsystems (`cdc-acm`, `ftdi_sio`, `v4l2`, `SocketCAN`, `iio`) provide battle-tested driver abstractions for robotics hardware without out-of-tree kernel modules.
3. Bubblewrap unprivileged sandboxes with `--unshare-net` completely eliminate outbound network access at the kernel namespace level.
4. Rootless Podman enclaves support unmounting the user's host `$HOME` while selectively mounting only `/workspace` and explicit `/dev/dri` GPU nodes.

### Engineering Assumptions
1. Upstream ROS 2 releases will target Ubuntu 26.04 LTS as their primary Tier 1 platform.
2. QEMU/KVM virtual USB (`device_add usb-serial`) and virtual CAN (`vcan`) simulation provide sufficient fidelity to validate `quasard-hardware` prior to physical hardware testing.
3. Developers will use external editors (VS Code, Cursor, CLion, Neovim) alongside the Robotics Hub rather than expecting QUASAR to build an entirely new IDE from scratch.

---

## 5. Next Immediate Action

Implementation of Phase 1 code, build scripts, package manifests, or QEMU disk images remains **paused**.

The hardened architecture is complete and ready for human review. Upon explicit human authorization, Phase 1 implementation will commence with the reproducible `mkosi` QCOW2 workstation prototype.
