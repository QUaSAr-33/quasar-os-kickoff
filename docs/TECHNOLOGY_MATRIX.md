# QUASAR OS — Technology Evaluation Matrix (Phase 0.1 Hardened)

This matrix documents the systematic evaluation of candidate technologies for each core subsystem of QUASAR OS, updated and hardened for Phase 0.1.

Evaluation criteria:
- **Suitability:** Meets robotics engineering and system architecture requirements.
- **Maintenance & Health:** Active upstream, long-term support, broad community adoption.
- **Resource Footprint:** Benchmark targets established against an 8 GB RAM / 4 GB VRAM workstation baseline.
- **Host Safety & Isolation:** Complies with disposable VM prototyping and non-destructive host rules (`AGENTS.md`).
- **Simplicity & Maintainability:** Prefers maintained Linux interfaces over custom replacements.

---

## 1. Base OS Distribution & Foundation

| Option | Pros | Cons | Memory Footprint (Benchmark Target) | Verdict |
|---|---|---|---|---|
| **Ubuntu 26.04 LTS (Minimal Base + Pinned Package Overlay)** | Universal robotics hardware & binary compatibility; primary Tier 1 platform for ROS 2; 5+ years LTS support; broad GPU (NVIDIA/AMD) driver availability. | Canonical telemetry and background daemons must be analyzed; snapd must not be purged without formal dependency analysis. | ~350 MB (minimal headless base) | **SELECTED (ADR-0001)**: Use pinned snapshot tree. Perform formal dependency analysis before disabling snapd; prioritize desktop stability. |
| **Debian 13 (Trixie)** | Ultimate stability, 100% open source, clean packaging system, no proprietary canonical bloatware. | Slower driver updates for bleeding-edge robotics hardware; ROS 2 packages have delayed or secondary support compared to Ubuntu. | ~280 MB | **REJECTED**: Secondary support in commercial robotics ecosystems increases maintenance burden. |
| **Fedora Linux / Rocky Linux** | Modern kernel, bleeding-edge Wayland, systemd integration. | Poor native robotics ecosystem support; majority of precompiled robotics SDKs (RealSense, CUDA, MoveIt, micro-ROS) target Debian/Ubuntu `.deb`. | ~600 MB | **REJECTED**: Friction with existing robotics software packages. |
| **Arch Linux** | Always up-to-date, rolling release, minimal base. | High risk of upstream updates breaking mission-critical workstation environments; non-deterministic builds without pinned archives. | ~300 MB | **REJECTED**: Unacceptable stability risk for production engineering workstations. |

---

## 2. Image Builder & System Installer

| Option | Pros | Cons | Automation / CI | Verdict |
|---|---|---|---|---|
| **mkosi (systemd OS builder)** | Declarative configuration; native support for Debian/Ubuntu; builds direct QCOW2 and raw images without root privileges; excellent for automated CI. | Subject to first VM build proof-of-concept in Phase 1. | Excellent (pure CLI, fast, reproducible) | **SELECTED FOR VM/PHASE 1 (ADR-0002)**: Proposed image builder for QCOW2 virtual machine artifacts. |
| **Calamares Installer** | Lightweight Qt6/C++ graphical installer; supports Btrfs subvolumes, LUKS2, and offline installation. | High packaging and branding maintenance overhead for early stage. | Moderate (manual GUI testing required) | **DEFERRED TO PHASE 6 (ADR-0002)**: Installer is deferred until core OS and VM prototype are fully validated. |
| **live-build (Debian/Ubuntu Live)** | Traditional tooling for Ubuntu Live ISOs. | Fragile shell scripts, poor caching, slow build times, hard to test incrementally. | Moderate | **REJECTED**: Outdated compared to modern systemd tooling. |
| **Packer (HashiCorp)** | Great multi-cloud/VM builder. | Heavyweight, requires external hypervisor orchestration, non-declarative OS package definition. | High operational overhead | **REJECTED**: Overkill for local reproducible OS generation. |

---

## 3. Desktop Shell & Robotics Hub Architecture

| Option | Pros | Cons | Idle RAM (Benchmark Target) | Verdict |
|---|---|---|---|---|
| **KDE Plasma 6 (Wayland) + Native Hub App (Qt6/QML + Rust)** | Native Wayland; very low memory footprint; excellent multi-monitor, high-DPI fractional scaling, and HDR support; battle-tested window management; Robotics Hub runs as dedicated control plane. | Upstream distribution package version (tracking Plasma 6.x / Qt 6.x) must be evaluated against archive availability. | ~520 MB (desktop idle) | **SELECTED (ADR-0003)**: Proven desktop environment + focused native engineering hub. Performance values treated as empirical benchmarks. |
| **Custom Wayland Compositor (wlroots / Smithay)** | 100% bespoke control over desktop UI and workflows. | Massive multi-year undertaking; lacks mature accessibility, audio/bluetooth settings, display management, and screensharing portals. | ~200 MB | **REJECTED**: Violates AGENTS.md rule: "Prefer maintained Linux interfaces over custom replacements." |
| **GNOME 4x / Mutter** | Polished, standard Ubuntu desktop. | High idle RAM consumption (1.4–1.8 GB); JavaScript extension ecosystem breaks across minor versions; rigid workflow. | ~1,500 MB | **REJECTED**: Blows past the memory budget on 8 GB systems. |
| **Electron-based Desktop Shell** | Rapid web-based UI iteration. | High RAM consumption (500+ MB per window), sluggish rendering of high-rate telemetry, poor integration with system IPC. | ~900 MB | **REJECTED**: Unacceptable resource waste on constrained hardware. |

---

## 4. Device Broker & Hardware Data Plane

| Option | Pros | Cons | Latency & Security | Verdict |
|---|---|---|---|---|
| **quasard-hardware (Rust) + D-Bus/Polkit (Metadata Plane Only) + Direct Linux Data Plane** | Direct udev netlink event integration; memory-safe, low CPU footprint; Polkit provides fine-grained unprivileged device access; sensor streams bypass broker via native V4L2/IIO/SocketCAN. | Requires clear separation: broker handles strictly metadata/control, never sensor data payloads. | <1 ms metadata latency; zero-copy kernel data streams | **SELECTED (ADR-0004)**: Discovery, metadata, lifecycle, and authorization service. Universal sensor streaming strictly rejected. |
| **Universal Sensor Data Broker (Publishing all raw sensor feeds through IPC)** | Centralized bus for all sensor data. | Extreme CPU saturation, memory thrashing, high latency on high-rate video/CAN/point clouds. | Severe latency spikes & packet drops | **REJECTED (ADR-0004)**: High-bandwidth sensor streams must flow directly via native Linux kernel interfaces. |
| **Varlink IPC daemon** | Simpler than D-Bus, UNIX-socket based, structured JSON messages. | Lacks native Polkit integration and desktop broadcast notification hooks; smaller ecosystem. | <1 ms; custom access control required | **REJECTED**: Reinventing authorization when Polkit already solves it. |
| **ROS 2 Topic Daemon** | Natively understands ROS messages. | Violates fundamental architectural rule: QUASAR OS core must NOT depend on ROS. | High overhead, DDS discovery issues | **REJECTED**: Hard constraint violation. |

---

## 5. Project & Environment Isolation

| Option | Pros | Cons | Filesystem Scope & Pinning | Verdict |
|---|---|---|---|---|
| **Project-Isolated Rootless Podman Enclaves** | True hermetic isolation; strictly mounts project workspace (`/workspace`) and cache (`/cache`); host `$HOME` unmounted; explicit single-device passthrough; pinned OCI digests and lockfiles. | Requires container image pre-fetching. | Strictly scoped; OCI digest pinned | **SELECTED AS PRIMARY (ADR-0005)**: Mandatory platform isolation foundation for projects, CI, and AI workflows. |
| **Distrobox Enclaves** | Zero-friction interactive terminal shell; seamless integration. | Mounts host `$HOME` wholesale, exposing dotfiles, credentials, SSH keys, and other projects; broad `/dev` access; lacks strict dependency pinning. | Unconfined host `$HOME` access | **RETAINED AS SECONDARY (ADR-0005)**: Strictly an optional developer convenience tool for unconfined interactive exploration. |
| **Nix / Guix** | Pure declarative reproducibility, byte-for-byte exact toolchains. | Steep learning curve; breaks compatibility with proprietary binary blobs (CUDA, NVIDIA drivers, RealSense SDK); high maintenance. | Scoped store | **REJECTED**: High friction with hardware-specific binary drivers. |
| **Bare Host Directory Trees** | No container layer, simplest initial setup. | Inevitable dependency hell: installing ROS 2 Jazzy breaks ROS 1 or system CMake; uninstallation leaves dirty system. | Unconfined | **REJECTED**: Violates platform reproducibility principle. |

---

## 6. Diagnostics Engine & Event Store

| Option | Pros | Cons | Disk & CPU Footprint | Verdict |
|---|---|---|---|---|
| **Embedded SQLite (WAL Mode) + OpenTelemetry JSON + Direct MCAP Streaming** | Embedded, zero-configuration, ACID compliant; fast SQL indexing across millions of discrete events; high-rate sensor streams flow to external MCAP files referenced by path. | Requires retention pruning policies for database. | <25 MB RAM, negligible CPU | **SELECTED (ADR-0006)**: Two-tier observability architecture separating discrete diagnostics from continuous streaming data. |
| **All-in-One Database (ClickHouse / TimescaleDB / MongoDB)** | Industrial-scale time-series indexing. | Giant resource hogs (1-3 GB RAM minimum); requires background daemons and continuous maintenance. | Severe resource hog | **REJECTED**: Incompatible with 8 GB workstation budget. |
| **Plain Text Log Files Only (grep/dmesg)** | Simple, universal. | No structured correlation across processes; cannot cross-query timestamps, device IDs, and severity in real time. | Zero RAM, high search latency | **REJECTED AS CORE**: Raw logs preserved, but metadata must be structured. |

---

## 7. AI Security Architecture & Sandbox Runtime

| Option | Pros | Cons | Safety Boundaries | Verdict |
|---|---|---|---|---|
| **Decomposed 4-Part Architecture (Gateway + Policy + bwrap Sandbox + Action Broker)** | Cloud model traffic isolated to Gateway; Execution Sandbox has ZERO network access (`--unshare-net`); Action Broker gates all filesystem writes behind human diff approval; zero direct physical actuation; independent hardware E-stops. | Multi-step staged workflow for adding external dependencies. | Independent hardware safety interlocks + kernel-enforced sandboxing | **SELECTED (ADR-0007)**: Rigorous containment; removes unverified cryptographic actuation claims; human in the loop. |
| **Monolithic AI Daemon with Direct Shell Execution** | Simplest to implement. | Catastrophic safety risk: LLM can execute `rm -rf`, overwrite system configs, or publish motor commands during prompt injection. | Zero safety containment | **REJECTED**: Violates Safety & AI Policy and AGENTS.md. |
| **gVisor (runsc)** | Application kernel virtualization. | Heavyweight setup; complex to run unprivileged inside standard developer desktop. | Kernel virtualization | **REJECTED**: Bubblewrap is standard in Linux desktops (used by Flatpak). |

---

## 8. Update, Signing & Rollback Model

| Option | Pros | Cons | Edition Suitability | Verdict |
|---|---|---|---|---|
| **Workstation: Btrfs Subvolumes (`@`, `@home`, `@projects`, `@var_log`) + Snapper** | Instant CoW snapshots before every apt operation; snapshots bootable directly from UEFI bootloader; user files and projects preserved; standard developer package flexibility. | Requires Btrfs filesystem; rollback time depends on hardware reboot cycle (benchmark to establish, not a 30s guarantee). | Workstation Edition | **SELECTED FOR WORKSTATION (ADR-0008)**: High developer ergonomics + bootloader snapshot recovery. |
| **Edge: Atomic A/B Image Updates via `systemd-sysupdate` + `dm-verity`** | Fail-safe, read-only immutable rootfs; atomic partition slot swap; power-fail resilient; hardware watchdog fallback. | Inflexible for ad-hoc developer package compilation; requires dedicated partition layout. | Edge Edition | **SELECTED FOR EDGE (ADR-0008)**: Evaluated and architected for Phase 6 Edge deployment edition. |
| **Traditional un-snapshotted apt** | Standard Ubuntu behavior. | Broken package installs or corrupted NVIDIA drivers render machine unbootable; painful manual recovery. | Neither | **REJECTED**: Violates Project Charter Principle 8 (Recoverable). |
