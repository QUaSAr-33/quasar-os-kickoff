#!/usr/bin/env python3
"""
QUASAR OS Phase 1.1.1 Interactive Serial Boot Test Harness
Spawns QEMU with serial console routed to stdio/pipes, validates sequential boot milestones,
detects the login prompt, logs in as non-root user 'quasar', and executes guest probe commands.
"""

import os
import sys
import time
import subprocess
import select
import re

TIMEOUT_SECONDS = 150
REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "../.."))
ARTIFACTS_DIR = os.path.join(REPO_ROOT, "artifacts/phase-1.1.1")
QCOW2_IMAGE = os.path.join(ARTIFACTS_DIR, "quasar-os-0.1.1.1-x86_64.qcow2")
BOOT_LOG_PATH = os.path.join(ARTIFACTS_DIR, "boot-test.log")

OVMF_CODE = "/usr/share/OVMF/OVMF_CODE_4M.fd"
OVMF_VARS = "/usr/share/OVMF/OVMF_VARS_4M.fd"

if not os.path.exists(OVMF_CODE):
    OVMF_CODE = "/usr/share/OVMF/OVMF_CODE.fd"
    OVMF_VARS = "/usr/share/OVMF/OVMF_VARS.fd"

def log(msg):
    print(f"[TEST-HARNESS] {msg}", flush=True)

if not os.path.exists(QCOW2_IMAGE):
    log(f"ERROR: Image not found: {QCOW2_IMAGE}")
    sys.exit(1)

tmp_vars = "/tmp/OVMF_VARS.fd"
subprocess.run(["cp", OVMF_VARS, tmp_vars], check=True)

cmd = [
    "qemu-system-x86_64",
    "-name", "quasar-boot-test-hardened",
    "-machine", "q35",
    "-accel", "tcg",
    "-m", "4096",
    "-smp", "2",
    "-drive", f"if=pflash,format=raw,readonly=on,file={OVMF_CODE}",
    "-drive", f"if=pflash,format=raw,file={tmp_vars}",
    "-drive", f"file={QCOW2_IMAGE},if=virtio,format=qcow2,snapshot=on",
    "-net", "none",
    "-nographic",
    "-serial", "stdio",
    "-display", "none",
]

log(f"Launching QEMU (timeout: {TIMEOUT_SECONDS}s)...")
proc = subprocess.Popen(
    cmd,
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    bufsize=0
)

# Open log file for streaming
boot_log = open(BOOT_LOG_PATH, "wb")

milestones = [
    ("M-01 UEFI Firmware Loading", re.compile(r"(BdsDxe: loading Boot0001|systemd-boot|Linux version|EFI stub)")),
    ("M-02 Linux Kernel Initialized", re.compile(r"Linux version 7\.0")),
    ("M-03 VirtIO Block Device Discovered", re.compile(r"(virtio_blk|vda: vda1 vda2)")),
    ("M-04 Root Filesystem Mounted", re.compile(r"EXT4-fs \(vda2\): mounted filesystem")),
    ("M-05 systemd PID 1 Running", re.compile(r"systemd\[1\]: systemd [0-9.]+ running in system mode")),
    ("M-06 Basic System Target Reached", re.compile(r"Reached target (basic\.target|Basic System)")),
    ("M-07 Multi-User Target Reached", re.compile(r"Reached target (multi-user\.target|Multi-User System)")),
    ("M-08 Serial Getty Started", re.compile(r"(Started .*Serial Getty on ttyS0|Started serial-getty@ttyS0\.service)")),
]

completed_milestones = set()
start_time = time.time()
buffer = ""
stage = "BOOTING"
login_sent = False
password_sent = False
commands_sent = False
probes_passed = False

try:
    while time.time() - start_time < TIMEOUT_SECONDS:
        r, _, _ = select.select([proc.stdout], [], [], 0.5)
        if r:
            chunk = os.read(proc.stdout.fileno(), 4096)
            if not chunk:
                break
            boot_log.write(chunk)
            boot_log.flush()
            text = chunk.decode("utf-8", errors="replace")
            sys.stdout.write(text)
            sys.stdout.flush()
            buffer += text

            # Check milestones
            for name, pattern in milestones:
                if name not in completed_milestones and pattern.search(buffer):
                    completed_milestones.add(name)
                    log(f"MILESTONE ACHIEVED: {name}")

            # Check for login prompt
            if stage == "BOOTING" and re.search(r"(quasar-vm login:|login:)", buffer):
                log("DETECTED: Serial Login Prompt. Sending non-root username 'quasar'...")
                proc.stdin.write(b"quasar\n")
                proc.stdin.flush()
                stage = "AWAITING_PASSWORD"
                buffer = ""

            elif stage == "AWAITING_PASSWORD" and re.search(r"Password:", buffer):
                log("DETECTED: Password Prompt. Sending password...")
                proc.stdin.write(b"quasar\n")
                proc.stdin.flush()
                stage = "AWAITING_SHELL"
                buffer = ""

            elif stage == "AWAITING_SHELL" and re.search(r"(quasar@quasar-vm:|\$ )", buffer):
                log("AUTHENTICATED: Non-root shell session established!")
                log("Executing probe commands...")
                proc.stdin.write(b"id -u && systemctl is-active multi-user.target && uname -r && echo 'PROBES_COMPLETE'\n")
                proc.stdin.flush()
                stage = "AWAITING_PROBE_RESULTS"
                buffer = ""

            elif stage == "AWAITING_PROBE_RESULTS" and "PROBES_COMPLETE" in buffer:
                log("Probe results received in serial stream!")
                if "1000" in buffer and "active" in buffer and "7.0.0-44-generic" in buffer:
                    log("SUCCESS: Non-root identity (1000), multi-user.target (active), and kernel 7.0 verified!")
                    probes_passed = True
                    break
                else:
                    log(f"WARNING: Probe results incomplete in buffer: {buffer}")

    if proc.poll() is None:
        log("Terminating QEMU test process...")
        try:
            proc.stdin.write(b"sudo poweroff\n")
            proc.stdin.flush()
            time.sleep(2)
        except Exception:
            pass
        proc.terminate()
        proc.wait(timeout=5)

finally:
    boot_log.close()

log("==========================================================")
log("BOOT VERIFICATION SUMMARY:")
for name, _ in milestones:
    status = "PASS" if name in completed_milestones else "FAIL"
    log(f"  [{status}] {name}")

log(f"  [{'PASS' if probes_passed else 'FAIL'}] M-09 Authenticated Non-Root Login & Probe Execution")
log("==========================================================")

if len(completed_milestones) == len(milestones) and probes_passed:
    log("RESULT: ALL BOOT ASSERTIONS PASSED SUCCESSFULLY!")
    sys.exit(0)
else:
    missing = [m[0] for m in milestones if m[0] not in completed_milestones]
    log(f"RESULT: FAILED — Missing milestones: {missing}, Probes passed: {probes_passed}")
    sys.exit(1)
