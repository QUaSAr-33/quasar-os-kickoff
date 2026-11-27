# QUASAR OS — Development Roadmap (Phase 0.1 Hardened)

**Phase 0.1 Hardened Baseline:** November 2026  
**Governing Rule:** `AGENTS.md` (Host preservation, VM-first validation, evidence before claims)  

---

## Subsystem Dependency & Staged Release Flow

```text
Phase 0.1: Architecture Hardening & Baselining (COMPLETED)
   |
   v
Phase 1: Minimal Workstation Virtual Prototype (QEMU/KVM QCOW2 MVP)
   |  * Reduced scope: QCOW2 via mkosi, base OS, hardware discovery, journal diagnostics, tiny Hub
   |  * Deferred: installer, AI copilot, custom repo, Edge edition
   |
   v
Phase 2: Project Isolation Runtime & Polkit Hardware Leasing (Q2 2027)
   |  * Rootless Podman project enclaves, explicit mounts, dependency pinning
   |  * Unprivileged device leasing via Polkit ACLs, serial/CAN console integration
   |
   v
Phase 3: Observability Engine & Incident Bundler (Q3 2027)
   |  * Full SQLite WAL diagnostics store, nanosecond timeline correlation
   |  * Unified incident capture exporter (.tar.zst)
   |
   v
Phase 4: Robotics Engineering Workspaces & Toolchains (Q4 2027)
   |  * Turnkey enclave packs: ROS 2, Zephyr, controls, vision
   |  * Soft real-time (PREEMPT_RT) evaluation
   |
   v
Phase 5: Decomposed AI Security & Evidence Copilot (Q1 2028)
   |  * 4-part AI architecture: Gateway, Policy Service, bwrap sandbox (no net), Host Action Broker
   |  * Staged dependency downloads and human diff review
   |  * Evidence-grounded diagnostics engine (zero direct actuation permissions)
   |
   v
Phase 6: Production Hardening, Physical Installer & Edge Edition (Q2 2028)
   |  * Live ISO with Calamares graphical installer for physical workstations
   |  * Edge edition A/B image updates via systemd-sysupdate + dm-verity
   |  * Physical hardware compatibility certification
```

---

## Detailed Milestone Breakdown & Exit Criteria

### Phase 0.1 — Architecture Hardening (COMPLETED)
- [x] Distinguish project-isolated rootless Podman enclaves from convenience Distrobox environments ([ADR-0005](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0005-project-and-environment-isolation-strategy.md)).
- [x] Decompose AI into 4-part security architecture; isolate execution sandbox from network; remove unverified cryptographic actuation claims; mandate independent hardware safety boundaries ([ADR-0007](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0007-ai-model-gateway-and-safety-execution-sandbox.md)).
- [x] Separate Workstation Btrfs snapshot recovery from Edge A/B `systemd-sysupdate`; frame rollback times as benchmarks to establish ([ADR-0008](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0008-system-update-signing-and-atomic-rollback-model.md)).
- [x] Define `quasard-hardware` strictly as discovery, metadata, lifecycle, and authorization service; reject universal sensor data streaming ([ADR-0004](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0004-device-broker-daemon-and-ipc-bus.md)).
- [x] Reconcile performance metrics into 4 empirical benchmark tiers; re-evaluate 8s boot requirement as userspace target benchmark ([ADR-0003](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0003-desktop-shell-and-robotics-hub-architecture.md)).
- [x] Enforce base dependency analysis before snapd removal; keep `mkosi` subject to first VM build ([ADR-0001](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0001-base-os-distribution-and-release-cadence.md), [ADR-0002](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/ADR/ADR-0002-reproducible-image-builder-and-installer.md)).
- [x] Reduce Phase 1 MVP to smallest independently testable virtual workstation prototype ([docs/MVP_SPEC.md](file:///home/admirer/workspace/robotics/quasar-os-kickoff/quasar-os-kickoff/docs/MVP_SPEC.md)).

**Exit Criteria:** Architectural baseline approved by human review before any code or build execution.

---

### Phase 1 — Minimal Workstation Virtual Prototype (Target: Q1 2027)
- **Goal:** Build and validate the minimal bootable virtual workstation image in disposable QEMU/KVM hypervisors.
- **Scope (Reduced MVP):**
  - `images/mkosi/`: Declarative image config generating `quasar-workstation-mvp.qcow2` from pinned Ubuntu 26.04 snapshots.
  - Btrfs subvolumes (`@`, `@home`, `@projects`, `@var_log`) + Snapper hooks.
  - KDE Plasma 6 Wayland desktop session with basic dark profile.
  - `services/quasard-hardware` skeleton: USB UART discovery, URN synthesis, D-Bus hotplug signals.
  - `services/quasard-diagnostics` skeleton: `sd-journal` reader and SQLite WAL indexer.
  - `ui/quasar-hub` skeleton: Single-window desktop app showing system health and connected devices.
  - Automated headless QEMU test harness asserting clean boot and memory benchmark baselines.
- **Explicit Exclusions:** Calamares installer, AI agent system, custom package repository, Edge edition, heavy toolchains.

**Exit Criteria:** Automated CI builds `quasar-workstation-mvp.qcow2` in < 10 min; boots to desktop in QEMU with zero failed units; memory benchmarks established; zero host modifications.

---

### Phase 2 — Project Enclaves & Device Leasing (Target: Q2 2027)
- **Goal:** Deliver hermetic rootless Podman enclaves, explicit device leasing via Polkit, and declarative project manifests.
- **Key Deliverables:**
  - `services/quasard-project` + CLI `quasar project`: Scaffolding, launching, and managing rootless Podman enclaves.
  - Explicit volume mounts: `/workspace` and `/cache` only; host `$HOME` unmounted.
  - Polkit device leasing in `quasard-hardware`: dynamic POSIX ACLs for unprivileged container access.
  - Hub Hardware Inspector view showing real-time port states and leasing controls.

**Exit Criteria:** Unprivileged container accesses leased USB UART without `sudo`; host dotfiles inaccessible inside container; hardware hotplug and unplug cleanups verified.

---

### Phase 3 — Observability Engine & Incident Bundler (Target: Q3 2027)
- **Goal:** Deliver unified multi-layer fault correlation and exportable incident capture bundles.
- **Key Deliverables:**
  - Full SQLite WAL diagnostics store with circular retention pruning.
  - Correlation engine linking kernel `dmesg`, systemd journals, and application logs.
  - Unified Incident Timeline view in Robotics Hub.
  - One-click `.quasar-incident.tar.zst` exporter.

**Exit Criteria:** Injecting simulated serial dropout correlates kernel uevent, daemon status, and process exit in a single timeline; incident bundle verified with SHA-256 hash.

---

### Phase 4 — Robotics Workspaces & Toolchains (Target: Q4 2027)
- **Goal:** Provide turnkey, versioned feature packs across major engineering domains without host contamination.
- **Key Deliverables:**
  - Modular enclave templates: `embedded-zephyr`, `controls-python`, `vision-opencv`, `robotics-ros2-jazzy`.
  - Direct kernel data plane interfaces (V4L2, IIO, SocketCAN) documented and verified inside enclaves.
  - Optional `PREEMPT_RT` soft real-time kernel profile evaluation.

**Exit Criteria:** Documented and verified end-to-end sample workflows for at least one non-ROS embedded project and one ROS 2 project.

---

### Phase 5 — Decomposed AI Security & Evidence Copilot (Target: Q1 2028)
- **Goal:** Deliver a sandboxed, evidence-grounded engineering assistant with zero physical actuation permissions.
- **Key Deliverables:**
  - 4-part AI architecture: `quasard-ai-gateway`, `quasard-ai-policy`, Bubblewrap execution sandbox (`--unshare-net`), Host Action Broker.
  - Staged dependency download worker.
  - Interactive graphical diff viewer in Robotics Hub.
  - Anti-hallucination test suite asserting strict evidence citation for diagnostics.

**Exit Criteria:** AI diagnoses a seeded hardware fault citing specific SQLite event IDs; writes code fix with diff review; runs sandboxed unit tests without host privileges or physical actuation capabilities.

---

### Phase 6 — Production Hardening, Physical Installer & Edge Edition (Target: Q2 2028)
- **Goal:** Transition from VM development to bare-metal workstation installation and Edge deployment images.
- **Key Deliverables:**
  - Live ISO generation pipeline with Calamares graphical installer.
  - Edge edition image generator with dual A/B partitions and `systemd-sysupdate` + `dm-verity`.
  - Tier 1 hardware compatibility validation across physical robotics workstations.

**Exit Criteria:** Successful bare-metal installation on test workstations; verified one-click bootloader rollback; fail-safe A/B update validation on Edge test SBCs.
