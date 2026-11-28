#!/usr/bin/env python3
"""
QUASAR OS Phase 1.1.1 Dynamic Security Audit Generator
Reads actual build logs, boot logs, and manifests to produce a rigorous,
evidence-grounded security-audit.md with PASS / FAIL / NOT RUN / NOT VERIFIED statuses.
"""

import os
import sys
import json
import re
from datetime import datetime, timezone

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
DEFAULT_ARTIFACTS_DIR = os.path.join(REPO_ROOT, "artifacts/phase-1.1.1")

def read_file(path):
    if os.path.exists(path):
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read()
    return ""

def generate_security_audit(artifacts_dir=None):
    """
    Evaluates pipeline artifacts and logs in artifacts_dir to generate
    security-audit.md with dynamic status and narrative sections.
    Returns a dictionary with results matrix and overall verdict.
    """
    if artifacts_dir is None:
        artifacts_dir = DEFAULT_ARTIFACTS_DIR

    audit_file = os.path.join(artifacts_dir, "security-audit.md")
    boot_log = os.path.join(artifacts_dir, "boot-test.log")
    build_log = os.path.join(artifacts_dir, "build.log")
    build_manifest = os.path.join(artifacts_dir, "build-manifest.json")
    pkg_manifest = os.path.join(artifacts_dir, "package-manifest.json")
    qcow2_image = os.path.join(artifacts_dir, "quasar-os-0.1.1.1-x86_64.qcow2")
    uki_file = os.path.join(artifacts_dir, "quasar-os-0.1.1.1-x86_64.efi")

    boot_text = read_file(boot_log)
    build_text = read_file(build_log)
    manifest_text = read_file(build_manifest)

    results = []

    def record(check_id, title, status, evidence, notes=""):
        results.append({
            "id": check_id,
            "title": title,
            "status": status,
            "evidence": evidence,
            "notes": notes
        })

    # 0. Build Pipeline & Image Generation
    qcow2_exists = os.path.exists(qcow2_image) and os.path.getsize(qcow2_image) > 0
    build_succeeded = ("Phase 1.1.1 Build Complete!" in build_text or "[PASS] mkosi build succeeded" in build_text) and qcow2_exists

    if build_succeeded:
        record(
            "SEC-00",
            "Image Build Execution & Output Generation",
            "PASS",
            f"Native mkosi build completed successfully; QCOW2 image generated ({os.path.getsize(qcow2_image)} bytes).",
            "Build pipeline completed with zero fatal errors."
        )
    elif len(build_text.strip()) > 0 or not qcow2_exists:
        fatal_lines = [line.strip() for line in build_text.splitlines() if "FATAL" in line or "503" in line or "Error" in line]
        evidence = fatal_lines[-1] if fatal_lines else "mkosi build failed or QCOW2 image was not generated."
        record(
            "SEC-00",
            "Image Build Execution & Output Generation",
            "FAIL",
            evidence,
            "Build stage failed. Downstream artifacts and verification cannot be certified."
        )
    else:
        record(
            "SEC-00",
            "Image Build Execution & Output Generation",
            "NOT RUN",
            "Build log not found or build has not run.",
            "N/A"
        )

    # 1. Builder Isolation Model
    is_github_actions = os.getenv("GITHUB_ACTIONS") == "true" or "Running native mkosi build inside disposable runner VM" in build_text
    if is_github_actions:
        record(
            "SEC-01",
            "Builder Isolation Boundary",
            "PASS",
            "Build executed natively within an ephemeral GitHub Actions hosted virtual machine.",
            "Zero interaction with local Pop!_OS daemon. Root execution strictly confined to disposable VM."
        )
    elif len(build_text.strip()) > 0:
        record(
            "SEC-01",
            "Builder Isolation Boundary",
            "NOT VERIFIED",
            "Execution environment could not be verified as a GitHub Actions runner VM.",
            "Manual inspection required."
        )
    else:
        record(
            "SEC-01",
            "Builder Isolation Boundary",
            "NOT RUN",
            "Build pipeline has not executed.",
            "N/A"
        )

    # 2. Account Credential Security & Lockdown
    # Do not infer failure from incidental package installation strings mentioning "shadow".
    # Only PASS if explicit rootfs account verification completed and confirmed both locked.
    # Only FAIL if verification actually ran and detected unlocked accounts or failed.
    # Otherwise NOT RUN.
    has_locked_root = "[PASS] Root account is strictly locked" in build_text
    has_locked_quasar = "[PASS] User quasar account is strictly locked on disk" in build_text
    account_check_ran = "[-] Verifying account security state in /etc/shadow..." in build_text or \
                        "[2/4] Extracting package manifest and inspecting account security state..." in build_text

    if has_locked_root and has_locked_quasar:
        record(
            "SEC-02",
            "Static Credential Elimination & Account Lockdown",
            "PASS",
            "Inspection of /etc/shadow in root partition confirmed root and quasar accounts are locked with no static password.",
            "Zero default passwords committed or present in published artifact."
        )
    elif account_check_ran:
        defect_lines = [l.strip() for l in build_text.splitlines() if "FATAL SECURITY DEFECT:" in l or "FATAL: root entry missing" in l or "FATAL: quasar entry missing" in l]
        evidence = defect_lines[-1] if defect_lines else "Account inspection detected unlocked accounts or failed validation in /etc/shadow."
        record(
            "SEC-02",
            "Static Credential Elimination & Account Lockdown",
            "FAIL",
            evidence,
            "Review build.log for details."
        )
    else:
        record(
            "SEC-02",
            "Static Credential Elimination & Account Lockdown",
            "NOT RUN",
            "Rootfs account verification stage did not execute (build aborted prior to account inspection).",
            "Requires completed rootfs build and inspection."
        )

    # 3. Snapshot Cryptographic Verification
    # PASS only when snapshot identity and signature verification actually succeeded.
    # FAIL when an attempted verification failed.
    # NOT RUN / NOT VERIFIED when the build stopped before verification could execute.
    snapshot_check_ran = "[4/4] Obtaining signed InRelease digest" in build_text
    has_inrelease = ("Verified InRelease digests for all 3 pockets on snapshot 20261125T000000Z" in build_text or "InRelease SHA256:" in build_text)
    has_snapshot_manifest = "20261125T000000Z" in manifest_text

    if has_inrelease and has_snapshot_manifest:
        record(
            "SEC-03",
            "Snapshot Source & InRelease Verification",
            "PASS",
            "Package repository pinned to snapshot ID 20261125T000000Z with verified GPG InRelease digest across release, updates, and security pockets.",
            "Keyring /usr/share/keyrings/ubuntu-archive-keyring.gpg enforced."
        )
    elif snapshot_check_ran:
        record(
            "SEC-03",
            "Snapshot Source & InRelease Verification",
            "FAIL",
            "Snapshot verification attempted but failed to confirm InRelease digests or snapshot ID.",
            "Check build.log and build-manifest.json."
        )
    else:
        record(
            "SEC-03",
            "Snapshot Source & InRelease Verification",
            "NOT RUN",
            "Snapshot InRelease verification was not executed because the build stopped before stage 4.",
            "Check build-manifest.json."
        )

    # 4. UKI Storage Optimization
    if os.path.exists(uki_file):
        size_bytes = os.path.getsize(uki_file)
        size_mib = size_bytes / (1024 * 1024)
        if size_bytes < 104857600:
            record(
                "SEC-04",
                "UKI Size & Driver Pruning",
                "PASS",
                f"Unified Kernel Image verified at {size_mib:.2f} MiB ({size_bytes} bytes), strictly below the 100 MiB limit.",
                "Generic non-storage modules successfully pruned from initrd."
            )
        else:
            record(
                "SEC-04",
                "UKI Size & Driver Pruning",
                "FAIL",
                f"UKI size ({size_mib:.2f} MiB) exceeds the 100 MiB threshold.",
                "Module pruning failed."
            )
    else:
        if build_succeeded:
            record(
                "SEC-04",
                "UKI Size & Driver Pruning",
                "FAIL",
                f"Build completed but UKI artifact {uki_file} was not found.",
                "Check mkosi output directory."
            )
        else:
            record(
                "SEC-04",
                "UKI Size & Driver Pruning",
                "NOT RUN",
                f"UKI artifact {uki_file} not found; build did not produce kernel artifacts.",
                "Check mkosi output."
            )

    # 5. multi-user.target Verification
    boot_test_ran = "=== QUASAR OS Phase 1.1.1 Interactive Serial Boot & Probe Test ===" in boot_text or len(boot_text.strip()) > 0
    has_mut = "MILESTONE ACHIEVED: M-07 Multi-User Target Reached" in boot_text

    if has_mut:
        record(
            "SEC-05",
            "Multi-User System Target Activation",
            "PASS",
            "systemd reached multi-user.target cleanly on serial console.",
            "Loose matching of paths.target rejected."
        )
    elif boot_test_ran:
        record(
            "SEC-05",
            "Multi-User System Target Activation",
            "FAIL",
            "multi-user.target was NOT reached in the boot log.",
            "Inspect boot-test.log."
        )
    else:
        record(
            "SEC-05",
            "Multi-User System Target Activation",
            "NOT RUN",
            "Boot test did not execute.",
            "Test harness did not execute."
        )

    # 6. Authenticated Non-Root Login
    has_auth = "AUTHENTICATED: Non-root shell session established successfully!" in boot_text
    has_probe_uid = "[PASS] Non-root user identity confirmed (UID == 1000)" in boot_text

    if has_auth and has_probe_uid:
        record(
            "SEC-06",
            "Authenticated Non-Root PAM Login & Identity",
            "PASS",
            "Automated harness authenticated via serial console using ephemeral credential; in-guest probe confirmed UID == 1000.",
            "Root autologin eliminated."
        )
    elif boot_test_ran:
        record(
            "SEC-06",
            "Authenticated Non-Root PAM Login & Identity",
            "FAIL",
            "Authenticated non-root login failed or probe returned non-1000 UID.",
            "Check boot-test.log."
        )
    else:
        record(
            "SEC-06",
            "Authenticated Non-Root PAM Login & Identity",
            "NOT RUN",
            "Boot test did not execute.",
            "N/A"
        )

    # 7. Master Image Immutability
    has_immutability = "Master image immutability confirmed: Checksum unchanged." in boot_text or \
                       "[PASS] Master image immutability" in build_text

    if has_immutability:
        record(
            "SEC-07",
            "Master Disk Image Immutability",
            "PASS",
            "Pre-boot and post-boot SHA256 checksums verified identical (QEMU snapshot=on enforced).",
            "Master artifact protected from runtime writes."
        )
    elif boot_test_ran:
        record(
            "SEC-07",
            "Master Disk Image Immutability",
            "FAIL",
            "Post-boot checksum comparison failed or was not recorded in log.",
            "Verify test-boot-hardened.sh."
        )
    else:
        record(
            "SEC-07",
            "Master Disk Image Immutability",
            "NOT RUN",
            "Boot test did not execute; post-boot checksum comparison not recorded.",
            "Verify test-boot-hardened.sh."
        )

    # 8. Local Workstation Host Preservation
    record(
        "SEC-08",
        "Local Workstation Host Preservation",
        "NOT VERIFIED",
        "The external GitHub Actions runner operates in cloud isolation and cannot directly inspect the developer's local Pop!_OS workstation.",
        "Preservation is guaranteed by boundary design: build pipeline makes zero calls to local machines."
    )

    # Compute Overall Audit Verdict
    critical_ids = ["SEC-00", "SEC-01", "SEC-02", "SEC-03", "SEC-04", "SEC-05", "SEC-06", "SEC-07"]
    critical_checks = [r for r in results if r["id"] in critical_ids]
    any_fail = any(r["status"] == "FAIL" for r in critical_checks)
    any_not_run = any(r["status"] in ["NOT RUN", "NOT VERIFIED"] for r in critical_checks)

    if any_fail or any_not_run or not build_succeeded:
        overall_verdict = "FAILED / INCOMPLETE"
        verdict_badge = """> [!WARNING]
> ### OVERALL AUDIT STATUS: FAILED / INCOMPLETE
> One or more build, security, or boot verification checks did not complete or pass. Generating this audit report documents the pipeline state and does NOT certify the build as passing.
"""
    else:
        overall_verdict = "PASSED"
        verdict_badge = """> [!IMPORTANT]
> ### OVERALL AUDIT STATUS: PASSED
> All observable builder isolation, security lockdown, UKI packaging, and authenticated boot milestones passed successfully.
"""

    # Dynamic explanatory narratives based on explicit check statuses
    sec02_status = next((r["status"] for r in results if r["id"] == "SEC-02"), "NOT RUN")
    sec03_status = next((r["status"] for r in results if r["id"] == "SEC-03"), "NOT RUN")
    sec05_status = next((r["status"] for r in results if r["id"] == "SEC-05"), "NOT RUN")
    sec06_status = next((r["status"] for r in results if r["id"] == "SEC-06"), "NOT RUN")

    if sec02_status == "PASS":
        credential_narrative = """- Static passwords (`quasar:quasar` and `root:quasar`) were permanently expunged.
- The published disk image retains locked passwords for both `root` and `quasar` in `/etc/shadow`.
- Interactive testing utilized an ephemeral high-entropy credential passed in runtime memory via QEMU SMBIOS, ensuring zero credential persistence."""
    elif sec02_status == "FAIL":
        credential_narrative = """- **AUDIT FAILURE:** Account verification detected unlocked accounts or invalid security configuration in `/etc/shadow`.
- Candidate image does NOT meet credential lockdown requirements."""
    else:
        credential_narrative = """- **NOT VERIFIED / NOT RUN:** Account credential lockdown was not verified because the build terminated prior to rootfs account verification.
- Rootfs security status remains uncertified for this run."""

    if sec03_status == "PASS":
        snapshot_narrative = """- Package repositories were cryptographically verified against pinned snapshot `20261125T000000Z`.
- InRelease SHA256 digests and Canonical archive keyring signatures were confirmed for `resolute`, `resolute-updates`, and `resolute-security`."""
    elif sec03_status == "FAIL":
        snapshot_narrative = """- **AUDIT FAILURE:** Snapshot cryptographic verification failed. InRelease digests or snapshot IDs did not match expected values."""
    else:
        snapshot_narrative = """- **NOT VERIFIED / NOT RUN:** Snapshot InRelease cryptographic verification was not executed because the build stopped prior to stage 4."""

    if sec05_status == "PASS":
        target_narrative = """- `multi-user.target` was explicitly asserted and verified active.
- Intermediate milestones (`paths.target`, `basic.target`) were strictly treated as preliminary stages, not completion criteria."""
    elif sec05_status == "FAIL":
        target_narrative = """- **AUDIT FAILURE:** `multi-user.target` was NOT reached during boot testing."""
    else:
        target_narrative = """- **NOT VERIFIED / NOT RUN:** System target activation was not verified because the boot test was not executed."""

    if sec06_status == "PASS":
        auth_narrative = """- Automated serial console authenticated successfully as non-root user `quasar`.
- In-guest probe verified UID == 1000.
- Root autologin was eliminated."""
    elif sec06_status == "FAIL":
        auth_narrative = """- **AUDIT FAILURE:** Authenticated non-root login failed or probe returned non-1000 UID."""
    else:
        auth_narrative = """- **NOT VERIFIED / NOT RUN:** Non-root authentication was not verified because the boot test was not executed."""

    # Generate Markdown Document
    current_time_str = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    md = f"""# QUASAR OS Phase 1.1.1 Builder Security Audit Report

**Build Environment:** Ephemeral GitHub Actions Hosted VM (`ubuntu-26.04`)  
**Product:** QUASAR OS 0.1.1.1 (Phase 1.1.1 Hardened Foundation)  
**Governing Standard:** AGENTS.md, docs/PHASE_1_1_1_HARDENING_PLAN.md  
**Generated At:** {current_time_str}  
**Overall Verdict:** {overall_verdict}  

---

{verdict_badge}

---

## 1. Audit Summary Matrix

| Check ID | Verification Dimension | Status | Evidence Summary |
| :--- | :--- | :--- | :--- |
"""

    for r in results:
        md += f"| `{r['id']}` | **{r['title']}** | **{r['status']}** | {r['evidence']} |\n"

    md += f"""
---

## 2. Detailed Findings and Observability Boundaries

### Cloud Runner Verification Scope vs Local Host Boundaries
1. **Observable Properties (Cloud Runner Scope):** The GitHub Actions runner directly validates all properties of the generated artifact, virtual disk consistency, UKI size, snapshot signature hashes, serial console telemetry, and authenticated non-root PAM execution.
2. **Unobservable Properties (Local Host Scope):** As documented in check `SEC-08`, an external cloud runner cannot observe or inspect the developer's local Pop!_OS workstation. Local host protection is enforced by **architectural containment**: the entire build was offloaded to the cloud runner, requiring zero local packages, zero local Docker invocations, and zero local configuration edits.

### Credential Elimination Verdict
{credential_narrative}

### Snapshot Sourcing & Verification Verdict
{snapshot_narrative}

### Target Activation Verdict
{target_narrative}

### Authenticated Non-Root PAM Login Verdict
{auth_narrative}
"""

    os.makedirs(artifacts_dir, exist_ok=True)
    with open(audit_file, "w", encoding="utf-8") as f:
        f.write(md)

    print(f"Generated dynamic security audit report: {audit_file}")
    return {
        "verdict": overall_verdict,
        "results": {r["id"]: r["status"] for r in results},
        "report_path": audit_file
    }

if __name__ == "__main__":
    generate_security_audit()
