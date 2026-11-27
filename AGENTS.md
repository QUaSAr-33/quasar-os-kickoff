# Repository-wide agent instructions

- Treat QUASAR OS as a robotics engineering platform, not a ROS wrapper.
- Preserve the host system; all OS build and installation experiments must happen in disposable VMs until explicitly approved.
- Never run privileged commands or change host configuration without explicit human approval.
- Never flash a device or actuate a robot as part of automated testing unless a separate approved test procedure explicitly permits it.
- Prefer maintained Linux interfaces and existing engineering tools over custom replacements.
- Do not claim compatibility, test results or hardware behavior without evidence.
- Keep heavyweight packages optional and document resource footprints.
- Record significant technical decisions as ADRs.
- Keep docs, schemas, package manifests and tests synchronized.
- Show diffs and explain consequential changes. Do not perform destructive operations.
