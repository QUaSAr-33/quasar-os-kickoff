#!/usr/bin/env python3
"""
Unit tests for QUASAR OS Phase 1.1.1 Dynamic Security Audit Generator.
Tests all 7 fixture scenarios covering false-positive elimination, explicit failure detection,
and full verification success.
"""

import os
import sys
import unittest
import tempfile
import shutil
from pathlib import Path

import os
import sys
import unittest
import tempfile
import shutil
import importlib.util
from pathlib import Path

# Load generate-security-audit.py dynamically (supports hyphenated filename)
AUDIT_SCRIPT_PATH = os.path.abspath(os.path.join(os.path.dirname(__file__), "../../scripts/generate-security-audit.py"))
spec = importlib.util.spec_from_file_location("generate_security_audit_mod", AUDIT_SCRIPT_PATH)
audit_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(audit_mod)
generate_security_audit = audit_mod.generate_security_audit


class TestSecurityAuditGenerator(unittest.TestCase):
    def setUp(self):
        self.test_dir = tempfile.mkdtemp(prefix="quasar-audit-test-")

    def tearDown(self):
        shutil.rmtree(self.test_dir, ignore_errors=True)

    def _write_file(self, filename, content):
        path = os.path.join(self.test_dir, filename)
        with open(path, "w", encoding="utf-8") as f:
            f.write(content)
        return path

    def _create_dummy_file(self, filename, size_bytes):
        path = os.path.join(self.test_dir, filename)
        with open(path, "wb") as f:
            f.seek(size_bytes - 1)
            f.write(b"\0")
        return path

    def test_1_build_failure_before_account_verification(self):
        """1. Build failure before account verification must yield SEC-00=FAIL, SEC-02=NOT RUN, SEC-03=NOT RUN."""
        self._write_file(
            "build.log",
            "Running native mkosi build inside disposable runner VM...\n"
            "dpkg: error processing package dosfstools: HTTP/1.1 503 Service Unavailable\n"
            "FATAL: mkosi build was not successful. Aborting pipeline.\n"
        )
        report = generate_security_audit(self.test_dir)
        results = report["results"]

        self.assertEqual(results["SEC-00"], "FAIL")
        self.assertEqual(results["SEC-01"], "PASS")
        self.assertEqual(results["SEC-02"], "NOT RUN")
        self.assertEqual(results["SEC-03"], "NOT RUN")
        self.assertEqual(report["verdict"], "FAILED / INCOMPLETE")

        with open(report["report_path"]) as f:
            text = f.read()
        self.assertIn("NOT VERIFIED / NOT RUN", text)
        self.assertNotIn("The published disk image retains locked passwords", text)

    def test_2_normal_package_logs_containing_shadow_text(self):
        """2. Normal package logs containing 'shadow'/'gshadow' must NOT cause SEC-02 false-positive FAIL."""
        self._write_file(
            "build.log",
            "Running native mkosi build inside disposable runner VM...\n"
            "Unpacking shadow (1:4.13+dfsg1-1ubuntu1) ...\n"
            "Setting up shadow (1:4.13+dfsg1-1ubuntu1) ...\n"
            "Adding group 'gshadow' (GID 42) ...\n"
            "FATAL: mkosi build was not successful. Aborting pipeline.\n"
        )
        report = generate_security_audit(self.test_dir)
        results = report["results"]

        self.assertEqual(results["SEC-02"], "NOT RUN")
        self.assertNotEqual(results["SEC-02"], "FAIL")

    def test_3_explicit_unlocked_account_verification_failure(self):
        """3. Explicit unlocked-account verification defect must result in SEC-02=FAIL."""
        self._write_file(
            "build.log",
            "Running native mkosi build inside disposable runner VM...\n"
            "[2/4] Extracting package manifest and inspecting account security state...\n"
            "[-] Verifying account security state in /etc/shadow...\n"
            "FATAL SECURITY DEFECT: Root account is NOT locked! Hash: $6$rounds=4096$xyz\n"
        )
        report = generate_security_audit(self.test_dir)
        results = report["results"]

        self.assertEqual(results["SEC-02"], "FAIL")
        with open(report["report_path"]) as f:
            text = f.read()
        self.assertIn("AUDIT FAILURE", text)

    def test_4_explicit_locked_account_verification_success(self):
        """4. Explicit locked-account verification confirmation must yield SEC-02=PASS."""
        self._write_file(
            "build.log",
            "Running native mkosi build inside disposable runner VM...\n"
            "[2/4] Extracting package manifest and inspecting account security state...\n"
            "[-] Verifying account security state in /etc/shadow...\n"
            "  [PASS] Root account is strictly locked (!)\n"
            "  [PASS] User quasar account is strictly locked on disk (!)\n"
        )
        report = generate_security_audit(self.test_dir)
        results = report["results"]

        self.assertEqual(results["SEC-02"], "PASS")

    def test_5_snapshot_verification_not_run(self):
        """5. Build terminating before stage 4 must report SEC-03=NOT RUN, not a false FAIL."""
        self._write_file(
            "build.log",
            "Running native mkosi build inside disposable runner VM...\n"
            "[-] Inspecting resolved mkosi configuration and directory paths...\n"
            "FATAL: mkosi build was not successful.\n"
        )
        report = generate_security_audit(self.test_dir)
        results = report["results"]

        self.assertEqual(results["SEC-03"], "NOT RUN")
        self.assertNotEqual(results["SEC-03"], "FAIL")

    def test_6_snapshot_signature_or_hash_verification_failure(self):
        """6. Reaching stage 4 but failing InRelease digests must yield SEC-03=FAIL."""
        self._write_file(
            "build.log",
            "Running native mkosi build inside disposable runner VM...\n"
            "[4/4] Obtaining signed InRelease digests and writing build-manifest.json...\n"
            "FATAL: Failed to obtain valid InRelease SHA256 digests for all 3 snapshot pockets!\n"
        )
        report = generate_security_audit(self.test_dir)
        results = report["results"]

        self.assertEqual(results["SEC-03"], "FAIL")
        with open(report["report_path"]) as f:
            text = f.read()
        self.assertIn("Snapshot cryptographic verification failed", text)

    def test_7_fully_successful_verification(self):
        """7. Fully verified build, boot, UKI, and snapshot evidence must yield ALL critical PASS and verdict PASSED."""
        self._create_dummy_file("quasar-os-0.1.1.1-x86_64.qcow2", 500 * 1024 * 1024)
        self._create_dummy_file("quasar-os-0.1.1.1-x86_64.efi", 60 * 1024 * 1024)

        self._write_file(
            "build.log",
            "Running native mkosi build inside disposable runner VM...\n"
            "  [PASS] mkosi build succeeded on attempt 1.\n"
            "[2/4] Extracting package manifest and inspecting account security state...\n"
            "[-] Verifying account security state in /etc/shadow...\n"
            "  [PASS] Root account is strictly locked (!)\n"
            "  [PASS] User quasar account is strictly locked on disk (!)\n"
            "[4/4] Obtaining signed InRelease digests and writing build-manifest.json...\n"
            "  [PASS] Verified InRelease digests for all 3 pockets on snapshot 20261125T000000Z:\n"
            "Phase 1.1.1 Build Complete!\n"
            "InRelease SHA256: 45f95ce276cdba3e41870516a130e03c58b8b7a79e9546b0efe9e526d255740c\n"
        )

        self._write_file(
            "build-manifest.json",
            '{\n  "version": "0.1.1.1",\n  "package_source": {\n    "snapshot_id": "20261125T000000Z",\n    "inrelease_sha256": "45f95ce276cdba3e41870516a130e03c58b8b7a79e9546b0efe9e526d255740c"\n  }\n}'
        )

        self._write_file(
            "boot-test.log",
            "=== QUASAR OS Phase 1.1.1 Interactive Serial Boot & Probe Test ===\n"
            "MILESTONE ACHIEVED: M-07 Multi-User Target Reached\n"
            "AUTHENTICATED: Non-root shell session established successfully!\n"
            "[PASS] Non-root user identity confirmed (UID == 1000)\n"
            "Master image immutability confirmed: Checksum unchanged.\n"
        )

        report = generate_security_audit(self.test_dir)
        results = report["results"]

        for cid in ["SEC-00", "SEC-01", "SEC-02", "SEC-03", "SEC-04", "SEC-05", "SEC-06", "SEC-07"]:
            self.assertEqual(results[cid], "PASS", f"Check {cid} expected PASS, got {results[cid]}")

        self.assertEqual(results["SEC-08"], "NOT VERIFIED")
        self.assertEqual(report["verdict"], "PASSED")

        with open(report["report_path"]) as f:
            text = f.read()
        self.assertIn("OVERALL AUDIT STATUS: PASSED", text)
        self.assertIn("Static passwords (`quasar:quasar` and `root:quasar`) were permanently expunged.", text)
        self.assertIn("`multi-user.target` was explicitly asserted and verified active.", text)


if __name__ == "__main__":
    unittest.main()
