#!/usr/bin/env python3
"""
QUASAR OS Phase 1.1.1 Interactive Serial Boot Test Harness
Spawns QEMU with serial console routed to stdio/pipes, validates sequential boot milestones,
injects an ephemeral high-entropy test credential via SMBIOS Type 11 external file,
performs authenticated non-root PAM login, and executes strict guest probe commands.
"""

import os
import sys
import time
import subprocess
import select
import re
import secrets
import tempfile

TIMEOUT_SECONDS = 180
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

# Generate an ephemeral, high-entropy test password (not stored in image)
EPHEMERAL_PASS = secrets.token_hex(16)

# Create a temporary, permission-restricted credential file for QEMU SMBIOS Type 11
cred_tmp = tempfile.NamedTemporaryFile(mode="w", prefix="qemu-smbios-cred-", suffix=".txt", delete=False)
cred_path = cred_tmp.name
os.chmod(cred_path, 0o600)
cred_tmp.write(f"io.systemd.credential:passwd.plaintext-password.quasar={EPHEMERAL_PASS}\n")
cred_tmp.flush()
cred_tmp.close()

tmp_vars = "/tmp/OVMF_VARS.fd"
subprocess.run(["cp", OVMF_VARS, tmp_vars], check=True)

# Build QEMU command line with SMBIOS type=11,path=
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
    "-smbios", f"type=11,path={cred_path}",
    "-net", "none",
    "-nographic",
    "-serial", "stdio",
    "-display", "none",
]

log(f"Launching QEMU TCG boot test (timeout: {TIMEOUT_SECONDS}s)...")
proc = subprocess.Popen(
    cmd,
    stdin=subprocess.PIPE,
    stdout=subprocess.PIPE,
    stderr=subprocess.STDOUT,
    bufsize=0
)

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
probes_passed = False
probe_errors = []

def send_and_collect(proc, command, marker, timeout=15):
    """Executes a command inside the guest with distinct start/end markers."""
    cmd_str = f"echo __{marker}_START__; {command}; echo __{marker}_END__\n"
    proc.stdin.write(cmd_str.encode())
    proc.stdin.flush()
    
    start = time.time()
    collected = ""
    start_tag = f"__{marker}_START__"
    end_tag = f"__{marker}_END__"
    
    while time.time() - start < timeout:
        r, _, _ = select.select([proc.stdout], [], [], 0.5)
        if r:
            chunk = os.read(proc.stdout.fileno(), 4096)
            if chunk:
                boot_log.write(chunk)
                boot_log.flush()
                text = chunk.decode("utf-8", errors="replace")
                sys.stdout.write(text)
                sys.stdout.flush()
                collected += text
                if start_tag in collected and end_tag in collected:
                    pattern = re.escape(start_tag) + r"\r?\n(.*?)\r?\n" + re.escape(end_tag)
                    match = re.search(pattern, collected, re.DOTALL)
                    if match:
                        return match.group(1).strip()
    return None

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

            # Check sequential milestones
            for name, pattern in milestones:
                if name not in completed_milestones and pattern.search(buffer):
                    completed_milestones.add(name)
                    log(f"MILESTONE ACHIEVED: {name}")

            # Check for serial login prompt
            if stage == "BOOTING" and re.search(r"(quasar-vm login:|login:)", buffer):
                log("DETECTED: Serial Login Prompt. Initiating authenticated login...")
                proc.stdin.write(b"quasar\n")
                proc.stdin.flush()
                stage = "AWAITING_PASSWORD"
                buffer = ""

            elif stage == "AWAITING_PASSWORD" and re.search(r"Password:", buffer):
                log("DETECTED: Password Prompt. Supplying ephemeral test credential...")
                proc.stdin.write(f"{EPHEMERAL_PASS}\n".encode())
                proc.stdin.flush()
                stage = "AWAITING_SHELL"
                buffer = ""

            elif stage == "AWAITING_SHELL" and re.search(r"(quasar@quasar-vm:|\$ )", buffer):
                log("AUTHENTICATED: Non-root shell session established successfully!")
                stage = "EXECUTING_PROBES"
                
                # Execute Probe 1: id -u
                log("Probe 1: Querying user UID (id -u)...")
                uid_res = send_and_collect(proc, "id -u", "PROBE_UID")
                log(f"Probe 1 Output: '{uid_res}'")
                if uid_res == "1000":
                    log("  [PASS] Non-root user identity confirmed (UID == 1000)")
                else:
                    probe_errors.append(f"Probe 1 failed: expected '1000', got '{uid_res}'")

                # Execute Probe 2: systemctl is-active multi-user.target
                log("Probe 2: Querying multi-user.target state...")
                mut_res = send_and_collect(proc, "systemctl is-active multi-user.target", "PROBE_MUT")
                log(f"Probe 2 Output: '{mut_res}'")
                if mut_res == "active":
                    log("  [PASS] multi-user.target is active")
                else:
                    probe_errors.append(f"Probe 2 failed: expected 'active', got '{mut_res}'")

                # Execute Probe 3: systemctl is-active serial-getty@ttyS0.service
                log("Probe 3: Querying serial-getty@ttyS0.service state...")
                sgt_res = send_and_collect(proc, "systemctl is-active serial-getty@ttyS0.service", "PROBE_SGT")
                log(f"Probe 3 Output: '{sgt_res}'")
                if sgt_res == "active":
                    log("  [PASS] serial-getty@ttyS0.service is active")
                else:
                    probe_errors.append(f"Probe 3 failed: expected 'active', got '{sgt_res}'")

                # Execute Probe 4: uname -r
                log("Probe 4: Querying kernel release (uname -r)...")
                kernel_res = send_and_collect(proc, "uname -r", "PROBE_KERNEL")
                log(f"Probe 4 Output: '{kernel_res}'")
                if kernel_res and kernel_res.startswith("7.0."):
                    log(f"  [PASS] Linux kernel release verified ({kernel_res})")
                else:
                    probe_errors.append(f"Probe 4 failed: expected 7.0.x, got '{kernel_res}'")

                if not probe_errors:
                    probes_passed = True
                break

    if proc.poll() is None:
        log("Shutting down QEMU test process...")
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
    # Securely overwrite and delete temporary SMBIOS credential file on all execution paths
    if os.path.exists(cred_path):
        try:
            with open(cred_path, "wb") as f:
                f.write(b"\x00" * 256)
            os.remove(cred_path)
            log("Securely destroyed temporary SMBIOS credential file.")
        except Exception as e:
            log(f"Warning: Failed to securely wipe credential file: {e}")

log("==========================================================")
log("BOOT VERIFICATION REPORT:")
all_milestones_passed = True
for name, _ in milestones:
    if name in completed_milestones:
        log(f"  [PASS] {name}")
    else:
        log(f"  [FAIL] {name}")
        all_milestones_passed = False

if probes_passed:
    log("  [PASS] M-09 Authenticated Non-Root Login & Strict Command Probes")
else:
    log(f"  [FAIL] M-09 Authenticated Non-Root Login & Probes ({probe_errors})")

log("==========================================================")

if all_milestones_passed and probes_passed:
    log("RESULT: ALL HARDENED BOOT AND AUTHENTICATION TESTS PASSED!")
    sys.exit(0)
else:
    log("RESULT: HARDENED BOOT VERIFICATION FAILED!")
    sys.exit(1)
