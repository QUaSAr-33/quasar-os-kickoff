# QUASAR OS — System Architecture (Initial Proposal)

This is a proposal to validate, not a final implementation specification.

## 1. Layered architecture

```text
+--------------------------------------------------------------+
| Robotics Hub / Desktop Experience                            |
| Projects | Devices | Diagnostics | Experiments | AI Copilot  |
+--------------------------------------------------------------+
| Engineering Workspaces                                       |
| Embedded | Controls | Vision | CAD/PCB | Simulation | ROS     |
+--------------------------------------------------------------+
| Shared Platform Services                                     |
| Project Manager | Device Broker | Diagnostics | Data Catalog  |
| Environment Manager | Deployment Manager | Policy/Permissions |
+--------------------------------------------------------------+
| Linux Hardware & Runtime Interfaces                          |
| udev | sysfs | IIO | V4L2 | SocketCAN | USB | netlink | cgroups|
| journald | perf/ftrace | LTTng | namespaces | systemd         |
+--------------------------------------------------------------+
| Linux distribution base, kernel, boot, storage, networking   |
+--------------------------------------------------------------+
```

## 2. Linux foundation

Initial candidate: Ubuntu 26.04.1 LTS amd64. Use the distribution kernel and supported driver stack initially. Do not fork or patch the kernel unless a measured requirement cannot be met through supported configuration or upstream interfaces.

Keep a standard kernel as the default. Evaluate a separate real-time kernel/profile for workloads that need improved scheduling latency. Never claim hard real-time guarantees solely because a PREEMPT_RT kernel is present.

Evaluate image builders and installers with criteria including reproducibility, signed artifacts, secure boot, installer maintenance, update model, rollback and support for later ARM64/Edge images.

## 3. Shared platform services

### 3.1 Device Broker

Responsibilities:
- Observe device add/remove events and query supported kernel interfaces
- Assign stable device identities where possible (serial number, vendor/product ID, interface path)
- Publish normalized device descriptors and capabilities
- Track project ownership/association and connection state
- Provide least-privilege access through standard Linux permissions and scoped helpers
- Maintain a plugin/adapter boundary for device classes

Use existing interfaces such as udev, sysfs, libusb, V4L2, IIO, SocketCAN and standard networking APIs. Do not write replacement kernel drivers as a first resort.

Initial device classes: USB/serial adapters, microcontrollers, cameras, common sensors, CAN adapters and debug probes.

### 3.2 Project and Environment Manager

Responsibilities:
- Create, inspect, build, test and archive engineering projects
- Store toolchain versions, dependencies, environment variables and build instructions
- Support native environments and isolated OCI/container environments
- Allow multiple ROS distributions and incompatible toolchains without contaminating the host
- Link projects to devices, firmware, datasets, experiments and diagnostic sessions

A project should be reproducible from a declared manifest as far as upstream tool availability allows.

### 3.3 Diagnostics and Observability Engine

Responsibilities:
- Collect journal/system logs, application logs, traces, test output and selected hardware telemetry
- Normalize timestamps and preserve source/provenance metadata
- Support incident timelines across processes, devices and network interfaces
- Provide capture bundles that can be exported and reviewed
- Store raw evidence separately from summaries and AI-generated hypotheses

Use existing tools and data sources first: journald, GDB/LLDB, sanitizers, perf, ftrace, LTTng/ROS 2 tracing, Wireshark/tshark, can-utils, serial tools and V4L2 diagnostics, as appropriate.

### 3.4 Experiment and Data Catalog

Responsibilities:
- Register datasets, rosbag files, camera recordings, telemetry and calibration files
- Attach project/device/firmware/configuration metadata
- Support synchronized plots, event markers and comparison of runs
- Preserve original data and record transformations

### 3.5 Deployment Manager

Later service for image/package delivery, remote device inventory, configuration backups, signed releases and rollback. Must distinguish a development PC from a deployed robot computer.

## 4. Robotics Engineering Workspaces

Provide optional, versioned feature bundles rather than one huge mandatory install:
- Embedded: ESP-IDF, PlatformIO, Arduino CLI, cross-compilers, CMake, Ninja, OpenOCD and supported probe tools
- Controls: Python scientific stack, plotting, system identification and control-analysis integrations
- Vision: OpenCV, GStreamer, V4L2, camera calibration, PCL/Open3D as optional components
- Simulation: candidate simulators selected by hardware and project needs
- Mechanical: FreeCAD and robot-description/model integrations
- Electronics: KiCad, schematic/PCB workflows, BOM and test integrations
- Robotics middleware: ROS 2, ros2_control, Nav2, MoveIt and micro-ROS where appropriate
- Industrial communications: CAN/CAN-FD, Modbus, OPC UA and EtherCAT integrations where hardware/licensing support permits

Each bundle needs a compatibility matrix, footprint estimate, licensing review and automated smoke tests. Avoid implying that all protocols or devices work without supported adapters.

## 5. Robotics Hub

The Hub is the coherent user-facing control plane, not a replacement for every engineering application. It should expose common tasks and deep-link into specialist tools.

Primary workspaces:
- Home / system overview
- Projects
- Devices and hardware inventory
- Build and firmware
- Diagnostics and incident timeline
- Simulation and digital twin
- Experiments and datasets
- AI Copilot
- System settings, updates and recovery

The Hub should be usable with keyboard and mouse, accessible, responsive, and usable without AI.

## 6. AI architecture

Use a provider-neutral model gateway with replaceable local and cloud backends.

Components:
- Model gateway: model selection, capability discovery, streaming, structured output and cost/resource policy
- Context service: project manifests, selected files, device metadata, diagnostic evidence and user-approved engineering notes
- Tool registry: read-only inspection tools, sandboxed build/test tools and privileged operations with explicit gates
- Agent runtime: specialist workflows for hardware bring-up, code review, debugging, data analysis and environment setup
- Audit log: record model/backend, inputs/context references, proposed operations, approvals, outcomes and errors
- Evaluation suite: test tool correctness, unsafe requests, hallucinated diagnostics and reproducibility

AI must distinguish observed facts, inferences and unknowns. It must never fabricate live device state. All diagnostics must link to evidence.

## 7. Security and safety boundaries

Define actions by capability and risk:
- Observe: read status, logs, metadata and metrics
- Sandbox: edit files inside a project workspace, compile and run tests in isolation
- Privileged: install packages, modify system settings, load modules, flash devices or alter networking; explicit approval required
- Physical actuation: commands capable of moving a robot, energizing a motor, changing actuator setpoints or affecting a physical process; disabled for general AI agents by default and require a separate deliberate operator workflow
- Destructive: disk formatting, partitioning, key deletion, bootloader changes or irreversible firmware operations; explicit confirmation and clear target identification required

Do not expose arbitrary root shell access as the default AI tool. Prefer narrow, typed service APIs with validation, least privilege and audit records.

## 8. Performance model

Core services must remain lightweight. Heavy simulators, GPU frameworks, local LLMs and large datasets are opt-in. AI must be able to use cloud backends or be disabled entirely. Provide a low-resource profile and measure idle RAM/CPU usage.

## 9. Open architecture questions

- Image build and installer technology
- Desktop shell: adapt an existing shell or build a dedicated shell layer
- Device Broker implementation language and IPC
- Local database/event store format
- Project manifest and environment isolation strategy
- Diagnostics storage, retention and export format
- Model gateway and agent runtime
- Package distribution, signed updates and rollback strategy
- Real-time kernel and Edge image strategy

Record each decision in an ADR with the problem, options, evaluation criteria, decision, consequences and validation plan.
