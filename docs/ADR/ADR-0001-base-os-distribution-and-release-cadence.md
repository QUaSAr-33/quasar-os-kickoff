# ADR-0001: Base Operating System Distribution, Base Image Source, and Release Cadence

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), Core Robotics Architecture Team  
**Consulted:** `docs/PROJECT_CHARTER.md`, `docs/SYSTEM_ARCHITECTURE.md`, `AGENTS.md`  

---

## 1. Context and Problem Statement

QUASAR OS requires a stable, high-performance, and widely supported 64-bit Linux distribution foundation for its initial Workstation edition (x86_64).
Key engineering realities:
1. Upstream robotics software (ROS 2 LTS releases, OpenCV, Gazebo, vendor SDKs for RealSense, Ouster, micro-ROS) heavily targets Ubuntu LTS releases as their primary Tier 1 binary distribution.
2. The workstation must operate efficiently on baseline hardware (8 GB RAM / 4 GB VRAM) without unnecessary background resource drains.
3. System components cannot be removed recklessly without thorough dependency analysis, as removing core packages like `snapd` arbitrarily can cascade into broken desktop meta-packages or missing utility dependencies.
4. Base image generation and package versions must be pinned to ensure hermetic and reproducible builds.

## 2. Options Considered

- **Option 1: Ubuntu 26.04 LTS Base with Measured Component Pruning & Pinned Repositories**
- **Option 2: Debian 13 (Trixie) Stable**
- **Option 3: Fedora Linux (Workstation Base)**
- **Option 4: Arch Linux (Rolling Base)**

## 3. Evaluation Criteria

- **Ecosystem Compatibility:** Availability of official `.deb` binaries for robotics stacks and hardware drivers (NVIDIA CUDA, Vulkan, OpenCL).
- **ROS 2 Upstream Alignment:** Tier 1 target for the 2026 ROS 2 LTS release ("L-release").
- **Dependency Stability & Predictability:** Minimal risk of breakage from uncontrolled upstream distribution changes.
- **Maintainability:** Feasibility for a small platform team to maintain without recompiling thousands of foundational Linux packages.

## 4. Decision

**Adopt Ubuntu 26.04 LTS as the base distribution source, using a pinned debootstrap/mkosi package tree with measured, dependency-analyzed component pruning.**

### Detailed Implementation Specifications:
1. **Base Image Source & Pinned Tree:**
   - Image builds fetch packages directly from pinned Ubuntu 26.04 repositories using exact snapshot timestamps (`snapshot.ubuntu.com` or local reprepro cache).
   - Package version locking is enforced via APT pin files (`/etc/apt/preferences.d/quasar-pinning.pref`).
2. **Measured Component & Snapd Policy:**
   - `snapd` is **NOT** blindly purged with naive `rm` or reckless package removal scripts.
   - In Phase 1 VM builds, a formal dependency graph analysis (`apt-cache rdepends`) will determine whether any required desktop or system tools depend on snap packages.
   - If snapd is removed, replacement native `.deb` packages must be validated in CI to prevent broken desktop dependencies. Background daemons that interfere with real-time operations (such as uncontrolled `unattended-upgrades`) will be disabled via systemd masks rather than destructive package purges.
3. **KDE Plasma & Qt Packaging Analysis:**
   - Workstation Desktop target: KDE Plasma (evaluating Plasma 6.6 LTS branch) and Qt (evaluating Qt 6.10 LTS branch).
   - Packaging source: Evaluate upstream Ubuntu 26.04 archive packages versus official Kubuntu / KDE backports PPA.
   - Maintenance risk assessment: If upstream Ubuntu 26.04 freezes on an earlier minor version (e.g. Plasma 6.4/6.5), QUASAR will adopt the frozen upstream version rather than introducing unstable third-party PPAs, prioritizing system stability over bleeding-edge desktop minor releases.
4. **Kernel Strategy:**
   - Primary: Ubuntu distribution kernel (`linux-generic` 6.x LTS).
   - Optional profile: `linux-image-rt` (deferred to Phase 4) for soft real-time experimentation.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Maximum Robotics Compatibility:** Direct access to pre-compiled robotics binaries, NVIDIA proprietary drivers, and standard development tools without recompilation.
- **Deterministic Builds:** Pinned repository snapshots guarantee reproducible VM disk image creation across builds.
- **Safety Against Regressions:** Refusing to blindly rip out system components ensures desktop meta-packages remain intact and stable.

### Negative Consequences & Mitigations
- *Upstream Packaging Lag:* Ubuntu LTS packages freeze at release.  
  *Mitigation:* Rapidly evolving robotics libraries and developer tools are isolated inside rootless project enclaves (OCI/Podman), leaving the base OS rock-solid.

## 6. Proof-of-Concept Validation Plan (Phase 1)

1. **Dependency Analysis Matrix:** In the first Phase 1 QEMU VM build, run automated dependency analysis on `snapd` and desktop packages to document the exact dependency graph.
2. **Snapshot Pinning Verification:** Build the minimal base twice from the pinned repository snapshot and verify identical package package hashes.
3. **Driver & Kernel Smoke Test:** Confirm `linux-generic` boots cleanly in QEMU with virtio-gpu and passes standard kernel self-tests.

## 7. Amendment: Phase 1.1.1 Hardening (November 2026)

**Status:** PROPOSED (Awaiting Human Approval)

Following the Phase 1.1 acceptance audit:
1. **Official Snapshot Service:** All image builds must strictly target Canonical's `https://snapshot.ubuntu.com/ubuntu/` using immutable UTC snapshot IDs (e.g., `20261125T000000Z`). Live rolling mirrors (`archive.ubuntu.com`) are prohibited for release artifacts.
2. **Pocket & Key Configuration:** The snapshot source must explicitly configure `resolute`, `resolute-updates`, and `resolute-security` pockets with `RepositoryKeyCheck=yes` validated against `/usr/share/keyrings/ubuntu-archive-keyring.gpg`.
3. **Build Manifest:** The build manifest must record the immutable snapshot ID and GPG `InRelease` digest, guaranteeing package source reproducibility across builds.

