# QUASAR OS — Project Charter

## 1. Mission

Create a robotics-first engineering operating system that unifies the tools, services and workflows needed to design, build, debug, simulate, test and deploy intelligent machines.

QUASAR is not “Ubuntu with ROS preinstalled”. It is a cohesive platform with shared hardware inventory, project environments, diagnostics, experiment data and AI capabilities. ROS is supported as one robotics middleware among several.

## 2. Users and use cases

Primary users:
- Robotics, controls, mechatronics and embedded-systems engineers
- Students and researchers working with real hardware and simulation
- Teams developing autonomous, mobile, manipulator, aerial and experimental robots

Representative workflows:
- Connect a microcontroller, identify it and flash firmware
- Inspect UART, USB, I2C, SPI, CAN and camera interfaces
- Create a reproducible C/C++/Python/embedded workspace
- Develop a robot with or without ROS
- Inspect sensor streams, timing, noise, dropped frames and communication faults
- Correlate application logs, kernel events, network traces and hardware telemetry
- Simulate a mechanism or robot and compare simulated data with physical experiments
- Ask an AI assistant to explain evidence, prepare a change, run tests and report what remains unverified

## 3. Product principles

1. **Robotics-first, not ROS-only.** Support standalone embedded firmware, custom control loops, machine vision, industrial communications and non-ROS robotics.
2. **Integrated, not reinvented.** Reuse mature Linux interfaces and engineering tools. Build the orchestration, metadata, diagnostics and experience that connect them.
3. **Evidence before diagnosis.** Debugging and AI conclusions must cite observable logs, traces, measurements or test results.
4. **Reproducible by default.** Projects declare toolchains, dependencies, device configuration and build/test procedures.
5. **Safe by default.** A development workstation must not silently actuate physical hardware or make irreversible system changes.
6. **Offline-capable.** Core development and diagnostics must work without cloud AI or an internet connection once packages/models are available.
7. **Resource-aware.** Optional heavyweight tools and AI models must not be forced onto low-memory systems.
8. **Recoverable.** Updates, configuration changes and AI-generated modifications need a clear rollback path.
9. **Open and inspectable.** Prefer open standards, transparent configuration and replaceable components.

## 4. Product scope

### Core platform
- Linux-based bootable and installable workstation image
- System configuration, update, recovery and diagnostics
- Unified Robotics Hub desktop shell/application
- Device discovery, inventory and permissions broker
- Project and development-environment manager
- Unified logging, tracing and diagnostic evidence store
- Provider-neutral AI integration with explicit action permissions

### Engineering domains
- Embedded firmware and microcontrollers
- Electronics design and test integrations
- Mechanical CAD and robot description
- Controls, dynamics, estimation and data analysis
- Computer vision, cameras, point clouds and perception
- Simulation and digital-twin workflows
- Robotics middleware, including ROS 2
- Networking, industrial protocols and deployment

### Not in the first milestone
- A new kernel written from scratch
- A new ROS implementation
- A custom CAD, PCB, IDE, simulator or compiler suite
- Automatic control of a physical robot by an AI agent
- Universal support for every board, sensor or motor driver
- A production-ready installer or public ISO before VM validation

## 5. First milestone (Phase 0)

Deliver an architecture package—not an ISO yet—with:
- System architecture and subsystem boundaries
- Initial technology decision records with alternatives and trade-offs
- Hardware/device data model
- AI permissions and action-risk model
- Package/profile strategy
- Test strategy and measurable acceptance criteria
- A small prototype plan that does not modify the host OS

## 6. Initial build target

- Workstation edition
- x86-64 / amd64
- Ubuntu 26.04.1 LTS is the leading base candidate; confirm package and graphics compatibility before adoption
- ROS 2 Lyrical Luth is the leading default ROS candidate on this base, but ROS must remain modular
- VM-first development using QEMU/KVM
- Existing Pop!_OS host remains untouched

The exact image builder, desktop shell and service implementation technologies are architecture decisions, not assumptions. Evaluate options before selecting them.

## 7. Success criteria

The first usable prototype should demonstrate a bootable VM image, a coherent first-run experience, reliable project isolation, working serial-device discovery, reproducible tool installation, useful system diagnostics and an AI assistant that can explain observed state without making unapproved changes.

Longer-term success means a robotics engineer can go from a fresh install to a reproducible project, hardware bring-up, simulation, debugging and deployment without manually assembling a fragile pile of unrelated tools.
