# ADR-0005: Project and Environment Isolation Strategy

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), Toolchain & Developer Infrastructure Lead  
**Consulted:** `docs/PROJECT_CHARTER.md`, `docs/SYSTEM_ARCHITECTURE.md`, `AGENTS.md`  

---

## 1. Context and Problem Statement

Robotics development involves conflicting toolchains, competing ROS distributions (ROS 1 Noetic, ROS 2 Humble/Jazzy), diverse CUDA versions, and embedded SDKs (Zephyr, ESP-IDF).
Architectural requirements:
1. **Clear Distinction between Isolation Models:** Distinguish strictly between **Project-Isolated Rootless Podman Enclaves** and **Convenience-Oriented Distrobox Environments**.
   - Distrobox is a convenient interactive shell wrapper, but by default it mounts the entire host `$HOME`, shares IPC namespaces, and provides loose filesystem boundaries.
   - Project engineering environments require hermetic boundaries, explicit project mounts, least-privilege device leasing, and pinned dependencies.
2. **Reproducibility:** Projects must declare their environment via version-controlled manifests and lockfiles.
3. **Host Safety:** The host operating system packages and configurations must remain untouched.

## 2. Options Considered

- **Option 1: Two-Tier Isolation: Project-Isolated Rootless Podman Enclaves (Primary) + Optional Distrobox (Interactive Shell Convenience Only)**
- **Option 2: Distrobox Only for All Workflows** (Rejected: mounts host `$HOME` entirely, exposing dotfiles, credentials, and unrelated projects)
- **Option 3: Pure Nix / Guix System Enclaves** (Rejected: high friction with proprietary binary drivers, CUDA, and vendor SDKs)
- **Option 4: Bare Host Directory Trees with Virtualenvs** (Rejected: cannot isolate C++ libraries, ROS distributions, or system packages)

## 3. Evaluation Criteria

- **Filesystem & Secret Containment:** Prevents access to other projects, private keys, or host dotfiles.
- **Hardware Integration:** Enables GPU acceleration (`/dev/dri`) and explicit single-device passthrough.
- **Hermetic Reproducibility:** Pinning of base image digests, system packages, and toolchains.
- **Resource Footprint:** Negligible idle CPU/memory overhead on an 8 GB workstation.

## 4. Decision

**Adopt Project-Isolated Rootless Podman Enclaves as the mandatory platform isolation foundation, while retaining Distrobox strictly as an optional developer convenience tool for unconfined interactive exploration.**

### Isolation Model Comparison:

| Dimension | Project-Isolated Rootless Podman (Standard) | Distrobox (Interactive Convenience Only) |
|---|---|---|
| **Filesystem Scope** | **Strictly Scoped:** Mounts only `/workspace` (`~/projects/<id>`) and project cache (`~/.cache/quasar/projects/<id>`). User `$HOME` is unmounted. | **Unconfined:** Mounts full host `$HOME` wholesale, exposing all user dotfiles, SSH keys, and other projects. |
| **Device Permissions** | **Explicit Leases:** Specific device nodes (e.g. `/dev/quasar/by-project/<id>/uart0`) passed via `--device`. | **Broad Access:** Shares all host `/dev` nodes broadly. |
| **Dependency Pinning** | **Strict:** Pinned OCI image digests (`image@sha256:...`) and declarative lockfile (`quasar-lock.yaml`). | **Mutable:** Ad-hoc package installations inside container mutable layer. |
| **Network Policy** | **Configurable:** Project manifest can disable network for build/test execution. | **Unrestricted:** Inherits host network bridge directly. |
| **Use Case** | **Production Workspaces, CI Builds, Test Execution, AI Sandbox.** | **Ad-hoc terminal debugging and experimental tool exploration.** |

### Detailed Project-Isolated Rootless Podman Architecture:
1. **Explicit Filesystem Mounts:**
   ```bash
   podman run --rm -it \
     --userns=keep-id \
     --security-opt no-new-privileges \
     --volume "$PROJECT_DIR":/workspace:rw \
     --volume "$PROJECT_CACHE":/cache:rw \
     --volume /tmp/.X11-unix:/tmp/.X11-unix:ro \
     --volume "$XDG_RUNTIME_DIR/wayland-0":/tmp/wayland-0:ro \
     --device /dev/dri:/dev/dri \
     --device "$LEASED_DEVICE_NODE":"$CONTAINER_DEVICE_NODE" \
     "$PINNED_IMAGE_DIGEST"
   ```
2. **Device Permission Management:**
   - The enclave receives ONLY device nodes explicitly claimed through `quasard-hardware`.
   - Raw disk devices, host network interfaces, and unrelated serial/CAN ports are inaccessible.
3. **Reproducible Manifest & Dependency Pinning:**
   - Every project declares a `quasar-project.yaml` manifest.
   - The environment is locked via `quasar-lock.yaml`, recording:
     - Exact OCI base image digest (`sha256:...`).
     - Toolchain package versions (CMake, GCC/Clang, Python wheels pinned via `uv.lock`, Conda/Pixi packages via `pixi.lock`).
     - Environment variables and task execution definitions.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Total Workspace Containment:** Malicious or broken scripts inside a project cannot read SSH keys, access other project repos, or corrupt host desktop configurations.
- **Portability:** Any team member can clone the repository and run `quasar project up` to reproduce the exact containerized toolchain.
- **Zero Host Contamination:** Host rootfs remains completely clean of conflicting ROS packages or CUDA libraries.

### Negative Consequences & Mitigations
- *Storage Overhead for Container Images:* Each distinct stack consumes 2 to 4 GB disk space.  
  *Mitigation:* Share base layers across templates (e.g. standard `quasar-base-enclave`) and implement automated prune commands in `quasard-project`.

## 6. Proof-of-Concept Validation Plan (Phase 1)

1. **Filesystem Confinement Test:** Run an isolated Podman enclave and verify that attempts to access `~/.ssh` or `/home/<user>` outside `/workspace` fail with `Permission denied` / `No such file or directory`.
2. **Explicit Device Lease Test:** Pass a simulated USB serial node (`/dev/quasar/by-project/...`) into the Podman container; verify it can be opened while unleased devices remain hidden.
3. **GPU Passthrough Smoke Test:** Run `glxinfo` inside the rootless Podman enclave to verify hardware-accelerated 3D rendering through host DRI nodes.
