# QUASAR OS — Architectural & Technical Glossary (Phase 0.1 Hardened)

This glossary defines standard terminology across robotics, embedded systems, Linux system architecture, and AI engineering as used within the QUASAR OS project.

---

## 1. Robotics & Embedded Domain

### Actuation / Actuator
Any transducer or mechanism that converts software commands into physical motion, force, or state changes (e.g. brushless DC motors, stepper motors, hydraulic valves, relays, linear actuators). Under QUASAR policy, general AI agents are strictly prohibited from issuing actuation commands in initial releases.

### CAN / SocketCAN
**Controller Area Network (CAN):** A robust industrial vehicle bus standard.  
**SocketCAN:** The standard Linux network subsystem implementation for CAN controllers, exposing CAN buses as standard network interfaces (e.g. `can0`, `vcan0`).

### Hardware in the Loop (HIL)
A testing technique where physical microcontrollers, sensors, or motor controllers are integrated with a real-time mathematical simulation of the mechanical plant.

### Hardware Safety Boundaries
Independent physical and electrical safety interlocks (hardwired emergency stops, safety relays, mechanical limit switches, controller hardware watchdogs) that protect human operators and equipment completely independently of software or AI policies.

### MCAP
A modular container file format for heterogeneous robotics log data (point clouds, images, IMU telemetry, control states), standardized by the Foxglove Foundation and supported natively across ROS 1, ROS 2, and non-ROS robotics stacks.

### ROS 2 (Robot Operating System 2)
An open-source robotics middleware framework built on Data Distribution Service (DDS). In QUASAR OS, ROS 2 is treated as a modular workspace enclave, not the architectural foundation of the operating system.

### V4L2 (Video4Linux2)
The Linux kernel subsystem and userspace API for video capture devices (webcams, USB3 machine vision cameras, CSI camera sensors). High-rate video streams access V4L2 nodes directly, bypassing the platform broker.

---

## 2. Operating System & Systems Infrastructure

### Btrfs & Subvolumes
A copy-on-write (CoW) filesystem for Linux with built-in snapshotting, checksumming, and multi-device support. In QUASAR Workstation, dedicated subvolumes (`@`, `@home`, `@projects`, `@var_log`) guarantee that OS rollbacks never revert user personal files or git repositories.

### Bubblewrap (`bwrap`)
An unprivileged sandboxing utility for Linux that leverages unprivileged user namespaces, mount namespaces, and seccomp filters. Used by QUASAR OS to execute AI-generated scripts and untrusted build tools in a safe, ephemeral environment with network isolation (`--unshare-net`).

### Device Broker (`quasard-hardware`)
The core QUASAR OS system daemon responsible for monitoring kernel uevents, generating deterministic device URNs, managing stable symlinks, and leasing hardware nodes to unprivileged projects via Polkit. **It is strictly a discovery, metadata, lifecycle, and authorization service—NOT a universal sensor data broker.**

### Distrobox Enclave
A convenience-oriented rootless container wrapper that mounts the user's host `$HOME` wholesale and shares IPC namespaces. Used strictly as an optional developer convenience tool for unconfined interactive debugging.

### mkosi
A modern declarative image builder developed by the systemd project for building operating system images (QCOW2, UKI, raw images) from distribution packages without requiring root privileges.

### Polkit (PolicyKit)
A Linux system component for controlling system-wide privileges in Unix-like operating systems. QUASAR uses Polkit rules to delegate access to serial ports, CAN dongles, and debug probes without requiring users to run `sudo`.

### Project-Isolated Rootless Podman Enclave
The mandatory platform isolation foundation for projects. Strictly mounts only the project workspace (`/workspace`) and project cache (`/cache`), leaves host `$HOME` unmounted, and explicitly leases single device nodes.

### Snapper
A Linux utility for managing Btrfs filesystem snapshots. Integrated into QUASAR's package manager hooks to take paired pre/post snapshots during system modifications.

### `systemd-sysupdate`
A systemd component for atomic, A/B partition updates verified with `dm-verity`. Evaluated and architected for the future QUASAR Edge edition.

### Universal Resource Name (URN)
A persistent, location-independent identifier assigned to physical hardware by `quasard-hardware` (e.g., `urn:quasar:device:usb:v0483_p374b:sn066eff53`).

---

## 3. Observability & AI Engineering

### AI Action Audit Record
An immutable, structured record documenting every AI tool invocation, arguments, human approval status, exit codes, and diff previews.

### AI Execution Sandbox
An ephemeral Bubblewrap container where AI-generated code, tests, and linters run with zero network access (`--unshare-net`), read-only host mounts, and strict memory/CPU limits.

### AI Model Gateway (`quasard-ai-gateway`)
A network-enabled proxy service responsible for communicating with external cloud model providers (Gemini, Anthropic, OpenAI) or local LLMs (Ollama), stripping sensitive tokens from prompts before transmission.

### Diagnostics Engine (`quasard-diagnostics`)
The core QUASAR OS observability daemon that ingests kernel `dmesg`, `systemd-journald` streams, and application traces into an embedded SQLite (WAL mode) database.

### Empirical Performance Benchmarks
Performance metrics (RAM consumption tiers, boot durations) established as target measurements to track and validate empirically in virtual machine testing, rather than rigid marketing guarantees.

### Evidence Grounding
The principle that an AI assistant must explicitly cite immutable observable data (`event_id`, file path, line number, or command output) for any diagnosis or claim, rather than speculating or hallucinating.

### Host-Side Action Broker
A trusted host platform daemon that applies user-approved staged patches and diffs to the project directory on disk. Cannot be called directly by the execution sandbox.

### Policy and Authorization Service (`quasard-ai-policy`)
The security component that evaluates AI action requests against permission classes, blocks physical actuation commands, and commits audit records.
