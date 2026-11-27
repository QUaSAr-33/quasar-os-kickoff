# ADR-0004: Device Broker Daemon and Hardware Interface Architecture

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), Embedded Systems Architect  
**Consulted:** `docs/PROJECT_CHARTER.md`, `docs/SYSTEM_ARCHITECTURE.md`, `AGENTS.md`  

---

## 1. Context and Problem Statement

Robotics hardware development involves a diverse array of physical devices: serial adapters, microcontrollers, CAN interfaces, cameras, sensors, and debug probes.
Critical architectural boundaries:
1. `quasard-hardware` must serve strictly as a **Discovery, Metadata, Lifecycle, and Authorization Service**.
2. **`quasard-hardware` is NOT a universal sensor data broker.** It must never attempt to stream, buffer, or serialize high-bandwidth sensor payloads (such as 4K video frames, point clouds, or high-frequency CAN messages), which would cause CPU saturation and severe latency spikes.
3. High-bandwidth data streams must utilize maintained native Linux kernel interfaces (V4L2, IIO, SocketCAN, serial, USB).
4. Devices must have stable identities, resilient hotplug handling, least-privilege permission management without root shell commands (`sudo chmod 777`), and robust disconnect/error recovery.

## 2. Options Considered

- **Broker Scope:**
  - Option A: **Discovery, Metadata, Lifecycle & Authorization Service (Metadata Plane Only)**
  - Option B: **Universal Sensor Data Broker (Publishing all raw sensor feeds through IPC)** (REJECTED: fatal performance bottleneck)
- **Implementation & IPC:**
  - Option 1: **Rust Daemon (`quasard-hardware`) + System D-Bus (`org.quasar.Hardware`) + Polkit**
  - Option 2: **Python daemon (`pyudev`)** (Rejected: memory and concurrency limitations)
  - Option 3: **ROS 2 Topic Daemon** (Rejected: violates platform independence from ROS)

## 3. Evaluation Criteria

- **Separation of Planes:** Strict decoupling of low-rate control/metadata plane from high-rate data plane.
- **Deterministic Identity:** Uniquely identify devices across power cycles and physical port re-plugs.
- **Least Privilege:** Non-root device access delegation using standard Linux access control lists (POSIX ACLs).
- **Error Recovery:** Clean handling of unexpected disconnects, USB resets, and lease cleanups.

## 4. Decision

**Implement `quasard-hardware` in Rust as a Discovery, Metadata, Lifecycle, and Authorization service communicating via D-Bus and Polkit. High-bandwidth sensor data strictly bypasses the broker and flows through native Linux kernel interfaces.**

### Subsystem Architecture:

```text
+-------------------------------------------------------------------------------------------------+
|                                 CONTROL & METADATA PLANE                                        |
|                                                                                                 |
|   [ Physical Device ] ---> [ Linux Kernel ] ---> [ udev / Netlink ]                             |
|                                                          |                                      |
|                                                          v                                      |
|                                               [ `quasard-hardware` ]                            |
|                                               - Discovery & URN Synthesis                       |
|                                               - Lifecycle Events (D-Bus)                        |
|                                               - Polkit Authorization                            |
|                                               - Dynamic ACLs & Symlinks                         |
|                                                          |                                      |
|                                                          v                                      |
|                                          [ Desktop Hub & Project Enclaves ]                     |
+-------------------------------------------------------------------------------------------------+
                                                |
                                                | (Direct Unprivileged Node Access)
                                                v
+-------------------------------------------------------------------------------------------------+
|                                     DATA PLANE (DIRECT ACCESS)                                  |
|                                                                                                 |
|   - Video Streams:      Direct V4L2 (`/dev/video*`) via libcamera, OpenCV, GStreamer            |
|   - IMU / Sensors:      Direct Linux IIO (`/dev/iio:device*`) via sysfs / libiio                |
|   - CAN Bus Messages:   Direct SocketCAN (`can0`, `vcan0`) via standard network sockets         |
|   - Serial / Modbus:    Direct POSIX tty (`/dev/quasar/by-id/...`) via termios / pyserial       |
|   - Debug / Flashing:   Direct USB probes via OpenOCD, esptool, dfu-util, pyocd                 |
+-------------------------------------------------------------------------------------------------+
```

### Detailed Subsystem Responsibilities:
1. **Device Identity & URN Synthesis:**
   - Constructs deterministic, persistent identifiers: `urn:quasar:device:<bus>:<vendor_id>_<product_id>:<serial_number>`.
   - Fallback when serial number is missing: incorporate physical hub topology (`bus_topology` e.g. `1-2.4:1.0`) with clear metadata flagging that the device identity is topology-dependent.
   - Creates stable symlinks under `/dev/quasar/by-id/<stable-name>` and `/dev/quasar/by-project/<project-id>/<alias>`.
2. **Hotplug & Debounce Handling:**
   - Ingests netlink uevents with a configurable debounce window (50 ms) to suppress spurious connect/disconnect cycles during mechanical plug insertion.
   - Emits structured D-Bus signals: `DeviceAdded`, `DeviceRemoved`, `DeviceStateChanged`.
3. **Permission Management via Polkit & ACLs:**
   - Active desktop users in project enclaves request device leases via D-Bus method `ClaimDevice()`.
   - Authorization is verified by Polkit policy (`org.quasar.hardware.claim`).
   - Upon grant, `quasard-hardware` applies POSIX ACLs (`setfacl -m u:<uid>:rw`) to the primary device node and passes the node to the project enclave. No root shell access or global `chmod 666` is ever required.
4. **Error Recovery & Lease Cleanup:**
   - If a leased device is physically disconnected or undergoes a bus reset, `quasard-hardware` revokes the lease, cleans up symlinks under `/dev/quasar/by-project/`, notifies the project enclave via D-Bus, and records a diagnostic warning.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Zero Sensor Bottlenecks:** Video frames, point clouds, and CAN streams achieve maximum possible throughput and minimum latency using direct Linux kernel drivers.
- **Robust Security:** Least-privilege ACLs prevent arbitrary unprivileged processes from hijacking hardware.
- **Developer Ergonomics:** Projects bind devices by stable logical aliases rather than brittle `/dev/ttyUSB0` paths.

### Negative Consequences & Mitigations
- *Lack of Hardware Serial Numbers:* Cheap USB-to-UART clones lack unique internal serial numbers.  
  *Mitigation:* Fall back to topological path binding and prompt the user in the Robotics Hub to assign an optional persistent nickname.

## 6. Proof-of-Concept Validation Plan (Phase 1)

1. **Virtual Hotplug Simulation:** In the Phase 1 QEMU VM, inject simulated USB serial devices via QMP (`device_add usb-serial`). Verify `quasard-hardware` detects insertion within 10 ms and emits `DeviceAdded`.
2. **Polkit ACL Delegation Test:** Assert that an unprivileged test user can open `/dev/quasar/by-id/...` after calling `ClaimDevice()`, without requiring `sudo`.
3. **Unexpected Disconnect Recovery:** Remove the simulated device via QMP; verify `quasard-hardware` immediately cleans up symlinks and emits `DeviceRemoved`.
