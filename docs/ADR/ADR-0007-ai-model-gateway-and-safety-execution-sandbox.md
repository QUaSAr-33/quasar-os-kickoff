# ADR-0007: AI Security Architecture, Gateway, Execution Sandbox, and Hardware Safety Boundaries

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), AI Safety & Systems Security Lead  
**Consulted:** `docs/SAFETY_AND_AI_POLICY.md`, `docs/PROJECT_CHARTER.md`, `AGENTS.md`  

---

## 1. Context and Problem Statement

Integrating AI engineering capabilities into a robotics operating system introduces physical and operational risks:
1. **Actuation Hazards:** A hallucinating model, buggy agent workflow, or prompt-injected input could attempt to move motors, drive outputs, or flash unverified firmware.
2. **Fallacy of Software/Cryptographic Guarantees:** Software checks, API whitelists, and cryptographic signatures **CANNOT alone guarantee that physical actuation is blocked**. Software policies can suffer from implementation bugs, misconfigurations, or privilege escalations. True physical safety demands independent, hardwired safety boundaries.
3. **Initial Release Constraint:** In initial releases of QUASAR OS, **AI agents must have NO direct physical actuation permissions whatsoever**.
4. **Network Containment:** Code execution inside the sandbox must NOT require network access. Cloud model communication must be strictly isolated to the model gateway, completely decoupled from local code execution.
5. **Safe Engineering Lifecycle:** Support isolated code generation, controlled dependency downloads, staged patches, and interactive human-approved modifications.

## 2. Options Considered

- **AI Security Architecture:**
  - Option A: **Decomposed 4-Part Architecture: AI Model Gateway + Policy & Authorization Service + AI Execution Sandbox + Host-Side Action Broker**
  - Option B: **Monolithic AI Daemon with Shell Execution** (REJECTED: fatal security risk)
- **Code Execution Sandbox:**
  - Option 1: **Bubblewrap (`bwrap`) Unprivileged Sandbox with `--unshare-net`**
  - Option 2: **gVisor (`runsc`)** (Secondary container sandbox, but heavier than bwrap for desktop)
  - Option 3: **Direct Subshell Execution (`bash -c`)** (REJECTED: catastrophic risk)

## 3. Evaluation Criteria

- **Strict Component Separation:** Clear architectural boundaries between model communication, authorization, execution, and host mutations.
- **Zero-Network Sandbox:** Code execution sandbox has no internet access; untrusted code cannot exfiltrate data or fetch unapproved payloads.
- **Physical Safety Assurance:** Multi-layered defense where physical safety is guaranteed by independent hardware interlocks, not software alone.
- **Human in the Loop:** All workspace modifications, dependency additions, and system commands require interactive diff review and human approval.

## 4. Decision

**Adopt a Decomposed 4-Part AI Security Architecture with zero-network Bubblewrap sandboxes, staged human-approved modifications, and independent hardware safety boundaries. AI agents are granted ZERO direct physical actuation permissions in initial releases.**

### Subsystem Component Breakdown:

```text
+-------------------------------------------------------------------------------------------------+
| 1. AI MODEL GATEWAY (`quasard-ai-gateway`)                                                      |
| - Communicates with external Cloud APIs (Gemini, Anthropic, OpenAI) OR Local LLM (Ollama).     |
| - HAS NETWORK ACCESS (strictly for upstream model API endpoints).                               |
| - Strips private keys, credentials, and tokens from model prompts before sending.               |
| - Dispatches proposed actions/tool calls to the Policy Service.                                 |
+-------------------------------------------------------------------------------------------------+
                                                |
                                                v
+-------------------------------------------------------------------------------------------------+
| 2. POLICY & AUTHORIZATION SERVICE (`quasard-ai-policy`)                                         |
| - Evaluates proposed actions against system security policy.                                    |
| - Enforces permission gates:                                                                    |
|   * Read-only inspection (auto-approved within project scope).                                  |
|   * Workspace writes (requires human interactive diff approval).                                |
|   * Actuation commands (HARD-BLOCKED: rejected immediately with policy violation error).        |
| - Writes immutable records to the AI Audit Log (`ai-audit-record.json`).                        |
+-------------------------------------------------------------------------------------------------+
                                                |
                        +-----------------------+-----------------------+
                        | (For Code/Test Exec)                          | (For Workspace Mutation)
                        v                                               v
+-----------------------------------------------+ +-----------------------------------------------+
| 3. AI EXECUTION SANDBOX (`bwrap`)             | | 4. HOST-SIDE ACTION BROKER                    |
| - Ephemeral unprivileged Bubblewrap container.| | - Trusted host platform daemon.               |
| - ZERO NETWORK ACCESS (`--unshare-net`).      | | - Receives approved staged patches from user. |
| - Read-only system binds (`/usr`, `/bin`).    | | - Applies verified diffs to project on disk.  |
| - Ephemeral tmpfs for build scratch space.    | | - CANNOT be bypassed by the execution sandbox.|
| - Executes compilers, linters, unit tests.    | +-----------------------------------------------+
+-----------------------------------------------+
```

### Staged Engineering Workflow:
1. **Isolated Code Execution:** AI generates candidate code or unit tests. These are written to an ephemeral `tmpfs` inside the zero-network Bubblewrap sandbox.
2. **Controlled Dependency Downloads:**
   - If the code requires an external package, the execution sandbox **cannot download it** (network is disabled).
   - The AI must submit a structured dependency request to the Policy Service.
   - If approved by the user, a dedicated, isolated download worker fetches the specific pinned package hash and caches it into the project cache.
   - The execution sandbox is then re-invoked with the cached package mounted read-only.
3. **Staged Patches & Human-Approved Modifications:**
   - AI outputs candidate modifications as a unified diff (`staged.patch`).
   - The Robotics Hub displays an interactive graphical diff viewer.
   - The user reviews the changes. Only upon explicit human click ("Approve & Land") does the **Host-side Action Broker** apply the patch to the working repository.

### Independent Hardware Safety Boundaries:
Software policies alone are insufficient to guarantee physical safety. QUASAR OS defines **mandatory independent hardware safety boundaries**:
1. **Hardwired Physical Emergency Stop (E-Stop):**
   - Physical actuators (motors, solenoids, power amplifiers) must be wired through a normally-closed physical E-stop switch cutting direct coil/logic power.
   - Software (including QUASAR OS, kernel, and AI agents) has no physical path to override a tripped E-stop.
2. **Certified Safety Relays & Limit Switches:**
   - Physical hardware limit switches and certified industrial safety relays must cut drive power at hardware mechanical limits.
3. **Hardware Watchdog Timers:**
   - Embedded controllers must run independent hardware watchdogs requiring continuous microsecond-level heartbeats from dedicated real-time control loops. If the workstation halts, crashes, or drops communication, actuators enter a safe unpowered state.
4. **Physical Operator Interlock:**
   - Actuator bus power must require an explicit physical key switch or operator interlock switch that remains OPEN (unpowered) during development workstation bring-up.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Total Network Isolation for Code Execution:** Untrusted code generated or tested by AI cannot contact command-and-control servers or exfiltrate private files.
- **Zero Accidental Actuation:** Removing all physical actuation tools from initial AI releases ensures zero probability of autonomous software-driven robot runaway.
- **Fail-Safe Physical Safety:** Hardware E-stops protect human operators regardless of any potential software bugs or model hallucinations.

### Negative Consequences & Mitigations
- *Multi-Step Workflow for Dependencies:* Requiring staged approval for new libraries adds developer steps.  
  *Mitigation:* Provide streamlined "Approve & Fetch" buttons in the Robotics Hub diff interface.

## 6. Proof-of-Concept Validation Plan (Phase 1 / Phase 2)

1. **Sandbox Network Barrier Test:** Inside the Bubblewrap execution sandbox, execute network probe commands (`curl`, `ping`); assert immediate failure with `Network unreachable`.
2. **Actuation Block Assertion:** Send an AI request attempting to call `ros2 topic pub /cmd_vel` or raw CAN write; assert that the Policy Service rejects the request before it reaches any broker.
3. **Host Mutation Isolation Test:** Verify that processes running inside the execution sandbox cannot modify files outside their ephemeral scratch directory.
