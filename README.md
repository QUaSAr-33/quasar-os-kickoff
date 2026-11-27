# QUASAR OS

**Working codename:** QUASAR  
**Product concept:** An integrated robotics engineering operating system—not a ROS wrapper.

QUASAR OS aims to make a Linux workstation understand and support the full robotics engineering workflow: hardware discovery, embedded development, electronics, mechanical design, controls, perception, simulation, debugging, deployment, experiments, and AI-assisted engineering.

> Status: concept / architecture phase. No installer, ISO, kernel fork, or production system exists yet.

## Core principle

Build one coherent engineering platform on a reliable Linux foundation. Integrate proven tools where appropriate, and build the shared system services that make those tools work together.

## First target

- **Initial edition:** Workstation
- **Initial architecture:** x86-64 (amd64)
- **Build/test environment:** disposable QEMU/KVM virtual machine
- **Host safety:** never replace or modify the developer's existing Pop!_OS installation during the prototype phase
- **Base candidate:** Ubuntu 26.04.1 LTS, subject to a small compatibility proof before committing
- **ROS position:** optional first-class subsystem, never the defining identity of the OS

## Product editions (later)

- **Workstation:** full robotics engineering environment
- **Edge:** minimal, deployment-oriented image for robot computers and SBCs
- **Simulation:** workstation profile optimized for simulation, perception and digital twins

## Repository map

- `docs/` — product requirements, architecture, roadmap, safety and decision records
- `architecture/` — subsystem diagrams and interface contracts
- `profiles/` — future install profiles and feature bundles
- `services/` — future OS-level services
- `packages/` — package manifests and integration metadata
- `ui/` — Robotics Hub desktop interface
- `ai/` — model gateway, agents, context and policy design
- `hardware/` — device schemas and hardware support definitions
- `images/` — image build definitions (not yet implemented)
- `scripts/` — safe developer tooling
- `tests/` — architecture, build and integration tests

## Start here

1. Read `docs/PROJECT_CHARTER.md`.
2. Read `docs/SYSTEM_ARCHITECTURE.md`.
3. Read `docs/SAFETY_AND_AI_POLICY.md`.
4. Give `ANTIGRAVITY_KICKOFF.md` to Antigravity with this repository opened as its workspace.

## Naming note

QUASAR is a working codename, not a trademark-cleared public brand. CERN already uses the name `quasar` for an OPC UA server-generation framework. Revisit the public name before publishing a release or registering domains.
