# ADR-0002: Reproducible Image Builder and Installer Architecture

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), Infrastructure Lead  
**Consulted:** `docs/PROJECT_CHARTER.md`, `AGENTS.md`, `ANTIGRAVITY_KICKOFF.md`  

---

## 1. Context and Problem Statement

QUASAR OS requires an automated image generation pipeline to produce bootable operating system artifacts.
Constraints:
1. `AGENTS.md` mandates zero host modification: all OS build and test experiments must happen in disposable virtual machines or unprivileged container environments.
2. The initial development milestone (Phase 1) must be reduced to the smallest independently testable workstation prototype (a reproducible x86_64 QCOW2 image for QEMU/KVM).
3. Complex graphical installers (e.g., Calamares) and bare-metal ISO generation introduce heavy packaging overhead and must be decoupled from the initial core OS validation.

## 2. Options Considered

- **Image Builders:**
  - Option A: **`mkosi` (systemd declarative OS builder)**
  - Option B: **`live-build` (Debian Live suite)**
  - Option C: **Packer (HashiCorp)**
  - Option D: **Custom shell scripts calling `debootstrap` and `qemu-img`**
- **Installers:**
  - Option 1: **Calamares (Qt/C++ independent live installer)** — *Deferred to Phase 6*
  - Option 2: **Direct Disk Image Deployment (dd / raw write)**
  - Option 3: **Subiquity / Curtin (Ubuntu Server installer)**

## 3. Evaluation Criteria

- **Reproducibility & Declarative Configuration:** Version-controlled config files defining packages, repositories, and subvolumes.
- **Unprivileged Host Execution:** Capable of running inside unprivileged containers or rootless user namespaces without host `sudo`.
- **Target Staging:** Immediate support for virtual disk targets (QCOW2/RAW) for QEMU testing.

## 4. Decision

**Adopt `mkosi` as the proposed image generation framework, subject to a successful first VM build proof-of-concept in Phase 1. Defer the complete graphical installer (Calamares) and live ISO generation to Phase 6.**

### Technical Architecture & Staged Implementation:
1. **Phase 1 Image Builder (`mkosi`):**
   - Declarative configuration (`mkosi.conf` / `mkosi.images/`) targeting Ubuntu 26.04 LTS.
   - Generates an unprivileged x86_64 **QCOW2 disk image** (`quasar-workstation-mvp.qcow2`) configured with UEFI bootloader and Btrfs subvolumes.
   - Runs cleanly inside a rootless container or unprivileged user namespace (`bwrap`), ensuring 100% host isolation.
   - **Validation Gate:** If `mkosi` encounters insurmountable upstream packaging bugs during the initial Phase 1 build, the fallback is a containerized `debootstrap` + `virt-make-fs` script.
2. **Deferred Workstation Installer (Calamares):**
   - Development and packaging of the live ISO and Calamares installer are explicitly removed from Phase 1 and deferred to **Phase 6 (Production Hardening & Physical Installer)**.
   - Workstation testing during Phases 1–5 remains strictly virtualized via QCOW2 images running in QEMU/KVM.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Radically Reduced Phase 1 Complexity:** Eliminates hundreds of hours of live-boot, squashfs, and installer customization overhead during early architectural bring-up.
- **Zero Host Contamination:** Image generation is hermetic, fast, and easily integrated into automated CI pipelines.
- **Direct VM Validation:** Developers and CI runners test the exact same QCOW2 image artifact.

### Negative Consequences & Mitigations
- *No Bare-Metal USB Installer in Early Phases:* Physical machines cannot be installed via GUI wizard until Phase 6.  
  *Mitigation:* Physical test machines (when authorized in later phases) can boot raw disk images or use VM passthrough.

## 6. Proof-of-Concept Validation Plan (Phase 1)

1. **Initial Unprivileged Build Gate:** Run `mkosi` inside a rootless container to produce a minimal bootable QCOW2 image. Confirm zero host privilege escalation.
2. **QEMU QMP Smoke Boot:** Boot the resulting QCOW2 image in QEMU headless mode and verify it reaches `multi-user.target` successfully.

## 7. Amendment: Phase 1.1.1 Hardening (November 2026)

**Status:** PROPOSED (Awaiting Human Approval)

Following the Phase 1.1 acceptance audit and security review:
1. **Rejection of Rootful Docker:** Rootful Docker daemon execution (even with custom seccomp profiles or dropped capabilities) is formally rejected as non-equivalent to rootless isolation and must not be used for future builds under existing authorization.
2. **Builder Isolation Requirements:** Builds must execute in a genuinely isolated, non-rootful environment:
   - *Option A (External Disposable Environment):* An external disposable builder VM or hosted ephemeral CI runner (e.g. GitHub Actions) with zero host package modifications.
   - *Option B (Rootless Daemon):* A properly configured rootless Docker or Podman daemon executing within unprivileged user namespaces, subject to explicit human authorization for host prerequisites (`uidmap` or `podman`).
3. **End-to-End Boot Milestone Verification:** Headless test execution must verify true `multi-user.target` activation, authenticated non-root login (`quasar`), and interactive in-guest command probes, rejecting premature intermediate targets (`paths.target`).


