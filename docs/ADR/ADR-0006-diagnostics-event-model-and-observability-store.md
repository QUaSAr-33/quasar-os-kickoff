# ADR-0006: Diagnostics Event Model and Observability Store

**Status:** APPROVED (Phase 0.1 Hardened)  
**Date:** November 2026 (Revised Phase 0.1)  
**Deciders:** Principal Systems Architect (Antigravity), Observability & Reliability Lead  
**Consulted:** `docs/PROJECT_CHARTER.md`, `docs/SYSTEM_ARCHITECTURE.md`, `AGENTS.md`  

---

## 1. Context and Problem Statement

Robotics systems produce two distinct categories of diagnostic data:
1. **Discrete Diagnostic Events:** Low-to-moderate rate structured logs, system state transitions, kernel `dmesg` entries, hardware hotplug/drop notifications, process crashes, and assertion failures.
2. **High-Rate Continuous Sensor Streams:** High-bandwidth telemetry (camera video frames at 30–60 fps, raw CAN bus traces at 1 Mbit/s, LiDAR point clouds at 50 MB/s, multi-kHz IMU samples).

Attempting to funnel high-rate sensor streams into a single database alongside discrete logs causes database lock contention, massive CPU overhead, and out-of-memory crashes on an 8 GB workstation. QUASAR OS requires an observability architecture that cleanly decouples discrete diagnostic indexing from continuous data streaming.

## 2. Options Considered

- **Storage Architecture:**
  - Option A: **Two-Tier Decoupled Store: Embedded SQLite (WAL mode) for Discrete Events + MCAP/Flat Files for Continuous Streams**
  - Option B: **All-in-One Database (ClickHouse / TimescaleDB / MongoDB)** (Rejected: severe resource footprint >1-2 GB RAM, operational complexity)
  - Option C: **Plain Text Files Only with Grep Indexing** (Rejected: high query latency, impossible to correlate multi-source timelines efficiently)
- **Ingestion Daemon:**
  - Option 1: **Rust Daemon (`quasard-diagnostics`) reading `sd-journal` C API + Unix Domain Socket**
  - Option 2: **Prometheus / Fluentbit / Vector stack** (Rejected: excessive RAM and configuration overhead for desktop OS)

## 3. Evaluation Criteria

- **Resource Footprint:** Memory usage ≤ 30 MB RAM; write overhead negligible during real-time operations.
- **Timeline Correlation:** Nanosecond-synchronized queries across kernel, hardware, systemd, and application events.
- **Evidence Integrity:** Immutable raw event logs preserved for post-mortem analysis and incident bundling.

## 4. Decision

**Adopt a Two-Tier Observability Architecture: `quasard-diagnostics` in Rust ingesting discrete logs into an embedded SQLite (WAL mode) database, while continuous high-rate telemetry is streamed directly to external MCAP files referenced by metadata.**

### Subsystem Architecture:

```text
+-------------------------------------------------------------------------------------------------+
|                                 DISCRETE DIAGNOSTICS TIER                                       |
|                                                                                                 |
|   [ Kernel dmesg / systemd-journald ] ---> [ sd-journal C API ]                                 |
|                                                  |                                              |
|   [ quasard-hardware Hotplug Signals ] --------->+---> [ `quasard-diagnostics` ]                |
|                                                  |     (Ingestion & Normalization)              |
|   [ Application Logs / Traces ] ---------------->+                 |                            |
|     (via Unix Domain Socket)                                        v                            |
|                                                         [ SQLite Store (WAL Mode) ]             |
|                                                         - OpenTelemetry-aligned schema          |
|                                                         - Indexes: timestamp, severity, source  |
|                                                         - Unified Incident Timeline             |
+-------------------------------------------------------------------------------------------------+
                                                              |
                                                              | (References & Metadata Links)
                                                              v
+-------------------------------------------------------------------------------------------------+
|                                 HIGH-RATE CONTINUOUS DATA TIER                                  |
|                                                                                                 |
|   - Video Streams / Point Clouds / CAN Dumps: Recorded directly to `.mcap` files                |
|   - Storage: Managed by Experiment Catalog in project directories (`/workspace/data/...`)      |
|   - Diagnostics integration: SQLite store records only file paths, checksums, and time ranges   |
+-------------------------------------------------------------------------------------------------+
```

### Detailed Subsystem Responsibilities:
1. **Discrete Event Ingestion (`quasard-diagnostics`):**
   - Ingests system logs via `sd_journal_open()` and `sd_journal_process()`.
   - Subscribes to `org.quasar.Hardware` D-Bus signals for device connect, disconnect, and error events.
   - Listens on `/run/user/<uid>/quasar/diagnostics.sock` for client library logs (JSON format).
2. **SQLite WAL Event Store:**
   - Database location: `~/.local/share/quasar/diagnostics.db`.
   - Tuned for concurrent non-blocking reads/writes: `PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL; PRAGMA mmap_size = 268435456;`.
   - Automatic circular retention policy: maximum 5 GB or 14 days of local history, pruning oldest events when disk quota is reached.
3. **Incident Bundling (`.quasar-incident.tar.zst`):**
   - Packages a time-slice of the SQLite database, associated `dmesg` tail, hardware topology, and project environment state into a compressed archive for sharing.

## 5. Consequences & Trade-offs

### Positive Consequences
- **Instant Fault Correlation:** Engineers and tools can correlate a USB disconnect, kernel error, and application exception in a single query.
- **Ultra-Lightweight:** SQLite WAL runs embedded in-process; zero database server administration required.
- **Zero Sensor Contention:** Multi-gigabyte camera or LiDAR recordings never touch SQLite.

### Negative Consequences & Mitigations
- *Clock Drift Across External Nodes:* Distributed robot companion computers may have unsynchronized clocks.  
  *Mitigation:* Record both wall-clock (`CLOCK_REALTIME`) and monotonic (`CLOCK_MONOTONIC`) timestamps on ingestion.

## 6. Proof-of-Concept Validation Plan (Phase 1)

1. **Journal Ingestion Smoke Test:** In the Phase 1 QEMU VM, write a test message to `/dev/kmsg`; verify `quasard-diagnostics` ingests and indexes the event in SQLite within 50 ms.
2. **Concurrent Write Benchmark:** Insert 10,000 discrete log events into the SQLite WAL store and verify memory usage remains < 25 MB RAM with zero database locking errors.
3. **Incident Export Verification:** Generate a test `.tar.zst` incident bundle and verify archive contents and checksums.
