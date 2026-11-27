# QUASAR OS — Subsystem Architecture & Interface Contracts (Phase 0.1 Hardened)

**Version:** 1.1.0 (Phase 0.1 Hardened Baseline)  
**Status:** APPROVED FOR ARCHITECTURAL BASELINE  
**Author:** Antigravity (Principal Systems Architect)  

---

## 1. Subsystem Architecture Overview

QUASAR OS separates platform services into focused daemons, distinguishes low-rate metadata control from high-rate data streams, enforces rootless project isolation, and confines AI workflows within a 4-part security perimeter:

```text
+---------------------------------------------------------------------------------------------------------+
|                                        QUASAR DESKTOP PLANE                                             |
|                                                                                                         |
|   +------------------------------------+    +-------------------------------------------------------+   |
|   |   KDE Plasma 6 (Wayland Compositor)|    |              Robotics Hub (`quasar-hub`)              |   |
|   |   KWin / Audio / Network / Displays|    | Projects | Devices | Diagnostics | Datasets | Copilot |   |
|   +------------------------------------+    +-------------------------------------------------------+   |
|                      |                                                  |                               |
|                      +-----------------------+--------------------------+                               |
|                                              | (D-Bus / Unix Domain Sockets)                            |
+----------------------------------------------|----------------------------------------------------------+
                                               v
+---------------------------------------------------------------------------------------------------------+
|                                    QUASAR CORE PLATFORM SERVICES                                        |
|                                                                                                         |
|   +--------------------------+  +-------------------------------+  +--------------------------------+   |
|   |  `quasard-hardware`      |  |  `quasard-diagnostics`        |  |  4-Part AI Security Subsystem  |   |
|   |  - Discovery & URNs      |  |  - sd-journal Ingestion       |  |  * `quasard-ai-gateway` (Net)  |   |
|   |  - Metadata & Lifecycle  |  |  - Structured SQLite (WAL)    |  |  * `quasard-ai-policy` (Gate)  |   |
|   |  - Polkit Device Leasing |  |  - Unified Incident Timeline  |  |  * `bwrap` Sandbox (NO Net)    |   |
|   |  - Symlink Management    |  |  - Incident Bundler (.zst)    |  |  * Host Action Broker (Diffs)  |   |
|   |  (NO Sensor Data Broker) |  |  (References External MCAP)   |  |  (NO Physical Actuation Perm)  |   |
|   +--------------------------+  +-------------------------------+  +--------------------------------+   |
|                 |                              |                                   |                    |
+-----------------|------------------------------|-----------------------------------|--------------------+
                  v                              v                                   v
+---------------------------------------------------------------------------------------------------------+
|                                  PROJECT ISOLATION RUNTIME                                              |
|                                                                                                         |
|   +-------------------------------------------------------------------------------------------------+   |
|   |  Primary: Project-Isolated Rootless Podman Enclave                                              |   |
|   |  - Explicit Volume Mounts: `/workspace` (project dir) and `/cache` (project cache).             |   |
|   |  - Host `$HOME` UNMOUNTED; no access to other projects, dotfiles, or credentials.               |   |
|   |  - Host GPU passthrough (`/dev/dri`) | PipeWire Socket | Wayland Display Socket                 |   |
|   |  - Explicit Device Passthrough: ONLY leased nodes (`/dev/quasar/by-project/<id>/...`) passed.   |   |
|   |  - Pinned OCI image digest (`image@sha256:...`) and lockfiles (`quasar-lock.yaml`).             |   |
|   +-------------------------------------------------------------------------------------------------+   |
|   |  Secondary (Optional): Distrobox (Interactive unconfined developer shell for quick debugging)   |   |
|   +-------------------------------------------------------------------------------------------------+   |
+---------------------------------------------------------------------------------------------------------+
                                               |
                                               v
+---------------------------------------------------------------------------------------------------------+
|                                    LINUX HARDWARE & DATA PLANE                                          |
|                                                                                                         |
|  [ Direct V4L2: /dev/video* ]   [ Direct SocketCAN: can0 ]   [ Direct IIO: /dev/iio:device* ]           |
|  [ Direct Serial: /dev/ttyACM*] [ Linux 6.x LTS Kernel ]     [ Btrfs Subvolumes + Snapper Recovery ]    |
|  [ udev / Netlink Event Bus ]   [ systemd-logind / Polkit ]  [ Independent Hardware E-Stops & Relays ]  |
+---------------------------------------------------------------------------------------------------------+
```

---

## 2. Interface Contracts

### 2.1 Hardware Discovery & Leasing Service (`quasard-hardware`)

`quasard-hardware` is strictly a **Discovery, Metadata, Lifecycle, and Authorization Service**. It does NOT transport, serialize, or buffer sensor data streams.

#### D-Bus Interface: `org.quasar.Hardware`
- **Bus:** System Bus (`/org/quasar/Hardware`)
- **Polkit Action:** `org.quasar.hardware.claim`

#### Methods:
```text
ListDevices() -> Array<DeviceDescriptor>
    Returns metadata for all detected devices adhering to device-descriptor.schema.json.

GetDeviceByUrn(urn: String) -> DeviceDescriptor
    Retrieves topology, capabilities, driver binding, and stable paths for a specific URN.

ClaimDevice(urn: String, project_id: String, lease_mode: String) -> (success: Boolean, assigned_path: String)
    Verifies Polkit authorization; applies POSIX ACLs (`setfacl -m u:<uid>:rw`) to device node;
    creates symlink `/dev/quasar/by-project/<project_id>/<alias>`; passes node to Podman enclave.

ReleaseDevice(urn: String, project_id: String) -> Boolean
    Revokes ACLs, unlinks project symlinks, and returns device to available pool.
```

#### Signals:
```text
DeviceAdded(descriptor: DeviceDescriptor)
    Emitted after netlink debounce window (50 ms) on device insertion.

DeviceRemoved(device_urn: String)
    Emitted immediately on device disconnect; notifies active project leases.

DeviceStateChanged(device_urn: String, old_state: String, new_state: String)
    Emitted on lease change, driver error, or bus reset.
```

---

### 2.2 Native Linux Data Plane Interfaces (Direct Access)

High-throughput sensor payloads completely bypass the broker and use standard Linux kernel primitives:

| Subsystem | Linux Kernel Interface | Access Mechanism | Client Libraries |
|---|---|---|---|
| **Video / Cameras** | `/dev/video*`, `/dev/media*` | Direct V4L2 ioctl / MMAP buffers | `libcamera`, `OpenCV`, `GStreamer` |
| **Sensors & IMUs** | `/dev/iio:device*`, sysfs | Direct Linux Industrial I/O ring buffers | `libiio`, sysfs trigger polling |
| **CAN Bus** | `socket(PF_CAN, SOCK_RAW, CAN_RAW)` | Standard Linux SocketCAN network stack | `can-utils`, `socketcan` (C/Python) |
| **Serial / Microcontrollers** | `/dev/quasar/by-id/...` | Standard POSIX termios serial interface | `termios`, `pyserial`, `cobs` |
| **Flashing & Debug Probes** | `/dev/bus/usb/...` | Direct USB communication via libusb | `OpenOCD`, `esptool`, `dfu-util` |

---

### 2.3 Decomposed 4-Part AI Security Subsystem

The AI security architecture decomposes into four strictly isolated components:

```text
[ External Cloud Models (Gemini/Anthropic) ] <--- Network ---> [ 1. AI Model Gateway ]
                                                                      |
                                                               (Tool Request)
                                                                      v
                                                       [ 2. Policy & Auth Service ]
                                                       - Validates permission class
                                                       - Audits action to JSONL
                                                       - BLOCKS physical actuation
                                                                      |
                         +--------------------------------------------+-----------------------------+
                         | (For Code/Test Execution)                                                | (For Workspace Mutation)
                         v                                                                          v
       [ 3. AI Execution Sandbox (bwrap) ]                                          [ 4. Host Action Broker ]
       - ZERO NETWORK ACCESS (`--unshare-net`)                                      - Trusted host platform daemon
       - Read-only system binds (`/usr`, `/bin`)                                    - Receives approved staged patches
       - Ephemeral tmpfs for build/test scratch                                     - Applies verified diffs to disk
       - Cannot write to host project directly                                      - Cannot be called without human click
```

#### Policy Enforcement Rules:
1. **Physical Actuation:** Hard-blocked. In initial releases, AI agents have **ZERO direct physical actuation permissions**. Requests targeting motor setpoints, raw CAN frames, or GPIO actuation are rejected immediately.
2. **Code Execution:** Dispatches to Bubblewrap with `--unshare-net`, `--tmpfs /tmp`, `--ro-bind /usr /usr`. Untrusted code cannot access external networks or exfiltrate private tokens.
3. **Controlled Dependency Downloads:** When code requires an external package:
   - Sandbox cannot fetch it directly (network disabled).
   - Agent submits a `RequestDependency(package, version, checksum)` event.
   - Dedicated isolated downloader fetches and verifies package hash into project cache.
   - Sandbox re-executes with the cached package mounted read-only.
4. **Workspace Mutations:** Staged as a unified diff (`staged.patch`). The Robotics Hub presents an interactive diff review. Only upon user approval does the **Host Action Broker** write the changes to the project directory.

---

### 2.4 Independent Hardware Safety Boundaries

Software-level policies are never solely relied upon for physical safety. All physical hardware setups must include independent hardware safety mechanisms:
1. **Hardwired Physical Emergency Stop (E-Stop):** A physical switch breaking actuator/motor power independently of the operating system or kernel.
2. **Certified Safety Relays & Limit Switches:** Hardware interlocks cutting drive power at physical mechanical boundaries.
3. **Hardware Watchdog Timers:** Embedded microcontrollers run hardware watchdogs requiring microsecond heartbeats from dedicated real-time control loops; loss of host communication drops actuators into a fail-safe unpowered state.
4. **Operator Power Interlock:** Actuator power requires a physical key switch or operator interlock switch that remains open during workstation bring-up.

---

### 2.5 Project Enclave Manifest (`quasar-project.yaml`) & Lockfile Contract

Every project workspace defines an explicit, hermetic environment manifest:

```yaml
schema_version: "1.1.0"
project:
  id: "mars-rover-chassis"
  name: "Mars Rover Chassis Control"
  version: "0.2.0"
  domain: "controls"

isolation:
  engine: "rootless_podman" # Mandatory for production projects
  image: "docker.io/quasar/enclave-controls:26.04"
  image_digest: "sha256:d8b746c827364b918f0a2e7c9b83a7c6f5d4e3b2a1c0d9e8f7a6b5c4d3e2f1a0"
  
filesystem_mounts:
  workspace:
    host_path: "."
    container_path: "/workspace"
    mode: "rw"
  cache:
    host_path: "~/.cache/quasar/projects/mars-rover-chassis"
    container_path: "/cache"
    mode: "rw"
  host_home_mounted: false # Hard boundary: User home is unmounted

device_leases:
  - alias: "motor_can"
    device_match:
      vendor_id: "1d50"
      product_id: "606f" # Candlelight USB-to-CAN
    permissions: "read_write"
    container_path: "/dev/quasar/by-project/mars-rover-chassis/motor_can"

lockfile: "quasar-lock.yaml"
```
