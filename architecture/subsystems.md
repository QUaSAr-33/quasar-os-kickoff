# QUASAR OS Subsystem Topology & Interactions (Phase 0.1 Hardened)

This document details the subsystem boundaries, data flow rules, AI security decomposition, and physical safety interlocks of QUASAR OS.

---

## 1. Subsystem Interaction Topology

```text
[ Physical Robotics Hardware: USB / CAN / Cameras / Probes ]
                       |
                       +---------------------------------------+
                       | (Data Plane: Direct Kernel Drivers)   | (Physical Power Circuit)
                       v                                       v
            [ Linux Kernel Drivers ]              [ Independent Hardware Interlocks ]
     (cdc-acm / ftdi / uvcvideo / socketcan / iio)    - Hardwired Physical E-Stop
                       |                              - Hardware Safety Relays
                       v                              - Controller Hardware Watchdogs
             [ udev / Netlink Event ]                 - Keyed Actuator Power Switch
                       |
                       +---------------------------------------+
                       |                                       |
                       v                                       v
            [ `quasard-hardware` ]                  [ `systemd-journald` ]
         (Discovery, Metadata, Auth)                 (Captures raw dmesg)
                       |                                       |
        +--------------+--------------+                        v
        | (D-Bus Lifecycle Signal)    |              [ `quasard-diagnostics` ]
        v                             v              (Ingests journal & socket)
 [ `quasar-hub` Desktop ]   [ `quasard-project` ]              |
 (Live Port Visualizer)     (Binds Leased Node)                v
                                      |              [ SQLite WAL Store ]
                                      v              (Unified Incident Timeline)
                     [ Rootless Podman Enclave ]               |
                     - /workspace & /cache ONLY                v
                     - Host $HOME unmounted          [ 4-Part AI Subsystem ]
                     - Leased device passthrough     1. Gateway (Cloud/Local)
                                                     2. Policy & Auth Service
                                                     3. bwrap Sandbox (NO Net)
                                                     4. Host Action Broker (Diffs)
```

---

## 2. Core Operational State Machines

### 2.1 Hardware Discovery, Leasing & Recovery State Machine

```text
+-------------------+
|   DISCONNECTED    |
+-------------------+
          |
          | (Physical USB / CAN insertion detected via netlink)
          v
+-------------------+
|    DEBOUNCING     | ---> Wait 50 ms debounce window to suppress mechanical contact bounce
+-------------------+
          |
          | (Debounce complete; query sysfs)
          v
+-------------------+
|     AVAILABLE     | <------------------------------------+
|  (URN Synthesized)|                                      |
+-------------------+                                      |
          |                                                |
          | (Project claims device via Polkit)             | (Project releases lease
          v                                                |  or container exits)
+-------------------+                                      |
|  CLAIMED / LEASED | -------------------------------------+
| (ACLs applied;    |
|  symlink created) |
+-------------------+
          |
          | (Hardware unplugged or bus reset while active)
          v
+-------------------+
|  DROPPED / ERROR  | ---> Revoke ACLs, remove symlinks, emit DiagnosticEvent(Severity: WARN)
+-------------------+
          |
          | (Notify active Podman container over D-Bus)
          v
+-------------------+
|   DISCONNECTED    |
+-------------------+
```

### 2.2 Hardened 4-Part AI Action Lifecycle

```text
+------------------------------------+
| AI Model Generates Proposed Action |
+------------------------------------+
                  |
                  v
+------------------------------------+
| Policy & Authorization Service     |
+------------------------------------+
                  |
                  +-------------------------------------------------------------+
                  |                                                             |
         [ Actuation Command ]                                        [ Safe Inspection Tool ]
                  |                                                             |
                  v                                                             v
       +-----------------------+                                     +-----------------------+
       | HARD REJECTED (403)   |                                     | In-Process Read-Only  |
       | Policy Violation Log  |                                     | (Query logs/metadata) |
       +-----------------------+                                     +-----------------------+
                  |                                                             |
                  +-------------------------------------------------------------+
                  |
         [ Code / Test Execution ]
                  |
                  v
       +---------------------------------------------+
       | Ephemeral Bubblewrap Sandbox (`bwrap`)      |
       | - Network Disabled (`--unshare-net`)        |
       | - Read-only host tool binds                 |
       | - Ephemeral tmpfs for build/test scratch    |
       +---------------------------------------------+
                  |
                  | (Generates unified diff / patch)
                  v
       +---------------------------------------------+
       | Interactive Diff Review in Robotics Hub     |
       +---------------------------------------------+
                  |
                  +------------------------------+
                  |                              |
            [ User Rejects ]               [ User Approves ]
                  |                              |
                  v                              v
       +-----------------------+      +-----------------------------------------+
       | Discard Staged Patch  |      | Host Action Broker Applies Diff to Disk |
       | Audit Log Updated     |      | Immutable Audit Record Committed        |
       +-----------------------+      +-----------------------------------------+
```
