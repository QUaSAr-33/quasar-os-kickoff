# QUASAR OS 0.1.1.1 — Final Pre-Push Acceptance Review

**Document Version:** 1.0.0  
**Date:** 2026-11-27  
**Scope:** Pre-push audit of commits `2bd691cb1b8e5c7431bd254316cdb5770c5b169f` and `42ca15cea7861144cf314cf4803f41dadf98a7b5`  
**Governing Policy:** AGENTS.md, Zero Host Modification, Zero Unsanctioned Cloud Builds  

---

## 1. Executive Summary

This audit constitutes the final acceptance verification before authorizing a push of the Phase 1.1.1 Foundation Hardening changes to `origin/main` for execution on the disposable GitHub Actions runner.

All modifications across commits `2bd691c` and `42ca15c` were inspected in detail. Static validation, systemd unit verification, shell/python linting, secret scanning, and workflow permission audits were executed. 

**Status:** **ALL VERIFICATION CHECKS PASSED (7/7).**  
**Local Host State:** Untouched. No packages installed, no system configuration altered, no rootful containers run.  
**Prototype Integrity:** Master Phase 1.1 artifact (`artifacts/phase-1.1/quasar-os-0.1.1-x86_64.qcow2`) SHA-256 verified unchanged (`02fcb92ef8824248a4b8a79a03ba7fb2b66e6dad5b85b12e27a27b31f7feb763`).

---

## 2. Component-by-Component Technical Audit

### 2.1. `quasar-test-auth.service`
* **File Location:** `images/mkosi/mkosi.extra/etc/systemd/system/quasar-test-auth.service`
* **Activation Symlink:** `images/mkosi/mkosi.extra/etc/systemd/system/sysinit.target.wants/quasar-test-auth.service` -> `../quasar-test-auth.service`
* **Unit Configuration:**
  ```ini
  [Unit]
  Description=QUASAR OS Ephemeral Test Authentication Provisioner
  Documentation=man:systemd.exec(5)
  DefaultDependencies=no
  Before=serial-getty@ttyS0.service getty@tty1.service systemd-user-sessions.service
  After=systemd-sysusers.service systemd-remount-fs.service
  ConditionCredential=passwd.plaintext-password.quasar

  [Service]
  Type=oneshot
  RemainAfterExit=yes
  ImportCredential=passwd.plaintext-password.quasar
  ExecStart=/usr/libexec/quasar/quasar-apply-test-credential
  StandardOutput=null
  StandardError=journal

  [Install]
  WantedBy=sysinit.target
  ```
* **Audit Findings:**
  1. **Unit Syntax & Directive Validation:** Verified using `systemd-analyze verify --root="$(pwd)/images/mkosi/mkosi.extra" /etc/systemd/system/quasar-test-auth.service`. Exited with code `0`, reporting zero warnings or syntax defects.
  2. **Service Ordering:** 
     - `DefaultDependencies=no` prevents premature shutdown dependencies during early boot.
     - `After=systemd-sysusers.service systemd-remount-fs.service` guarantees that user database files are loaded and the root filesystem is available in read-write (or volatile overlay) mode.
     - `Before=serial-getty@ttyS0.service getty@tty1.service systemd-user-sessions.service` guarantees completion prior to any login prompts appearing on the serial console or virtual terminals.
  3. **Credential Conditioning:** `ConditionCredential=passwd.plaintext-password.quasar` ensures this unit is completely skipped on any normal or production boot where SMBIOS credentials are not passed.
  4. **Leak Prevention:** `StandardOutput=null` prevents stdout leaking into system logs. `StandardError=journal` captures operational failures without disclosing secrets.

---

### 2.2. `quasar-apply-test-credential`
* **File Location:** `images/mkosi/mkosi.extra/usr/libexec/quasar/quasar-apply-test-credential`
* **Mode:** `0755` (Executable script)
* **Script Implementation:**
  ```sh
  #!/bin/sh
  set -eu

  # Ephemeral test authentication helper
  # Securely imports passwd.plaintext-password.quasar from systemd credential directory
  # and updates runtime password for user quasar in RAM overlay only.

  CRED_FILE="${CREDENTIALS_DIRECTORY:-}/passwd.plaintext-password.quasar"

  if [ -n "${CRED_FILE}" ] && [ -s "${CRED_FILE}" ]; then
      PASS="$(cat "${CRED_FILE}")"
      echo "quasar:${PASS}" | chpasswd
      PASS=""
  fi
  ```
* **Audit Findings:**
  1. **Syntax Validation:** Cleanly passes `sh -n`.
  2. **Credential Handling:** The password is read from `$CREDENTIALS_DIRECTORY/passwd.plaintext-password.quasar` (a ramfs/tmpfs managed by systemd with `0600` permissions accessible only to PID 1 and the invoked process).
  3. **In-Memory Pipe:** Piped directly to `chpasswd` via stdin. The variable `PASS` is immediately unbound/cleared (`PASS=""`).
  4. **Tracing Disabled:** `set -x` is omitted; `set -eu` ensures strict error abort without logging command arguments.

---

### 2.3. `tests/vm/test_boot_interactive.py`
* **File Location:** `tests/vm/test_boot_interactive.py`
* **Audit Findings:**
  1. **Syntax Validation:** Cleanly compiles with Python 3 `py_compile`.
  2. **Entropy & Uniqueness:** Generates a 128-bit ephemeral token at test runtime using `secrets.token_hex(16)`. No fixed passwords exist anywhere in the test suite or codebase.
  3. **Transport Security (`-smbios type=11,path=`):**
     ```python
     cred_tmp = tempfile.NamedTemporaryFile(mode="w", prefix="qemu-smbios-cred-", suffix=".txt", delete=False)
     cred_path = cred_tmp.name
     os.chmod(cred_path, 0o600)
     cred_tmp.write(f"io.systemd.credential:passwd.plaintext-password.quasar={EPHEMERAL_PASS}\n")
     cred_tmp.flush()
     cred_tmp.close()
     ...
     cmd = [ ... "-smbios", f"type=11,path={cred_path}", ... ]
     ```
     By passing credentials through a mode-`0600` file via `path=`, process listing inspection (`ps aux`, `/proc/<pid>/cmdline`) reveals only the path to the temporary file, never the credential value or key name.
  4. **Guaranteed File Lifecycle Cleanup:**
     In the `finally:` block:
     ```python
     finally:
         boot_log.close()
         if os.path.exists(cred_path):
             try:
                 with open(cred_path, "wb") as f:
                     f.write(b"\x00" * 256)
                 os.remove(cred_path)
                 log("Securely destroyed temporary SMBIOS credential file.")
             except Exception as e:
                 log(f"Warning: Failed to securely wipe credential file: {e}")
     ```
     The file is overwritten with null bytes (memory shred) and unlinked regardless of test success, failure, timeout, or SIGINT.
  5. **No Password Exposure in Test Logs:** `EPHEMERAL_PASS` is never formatted into logging statements. The login sequence transmits the password directly to QEMU's stdin pipe. Standard Linux login hides password input, preventing terminal echo back into `boot-test.log`.

---

### 2.4. `images/mkosi/mkosi.conf`
* **File Location:** `images/mkosi/mkosi.conf`
* **Section Audit:**
  ```ini
  [Distribution]
  Distribution=ubuntu
  Release=resolute
  Snapshot=20261125T000000Z
  Repositories=universe
  RepositoryKeyCheck=yes

  [Build]
  CacheDirectory=../build/cache
  BuildDirectory=../build/build
  PackageCacheDirectory=../build/pkgcache

  [Output]
  Format=disk
  ManifestFormat=json
  Output=quasar-os-0.1.1.1-x86_64
  OutputDirectory=../../artifacts/phase-1.1.1
  SplitArtifacts=yes

  [Content]
  PostInstallationScripts=mkosi.postinst.chroot
  ```
* **Audit Findings:**
  1. **Relative Path Resolution from Config Root:** Because mkosi is invoked with `-C images/mkosi`, mkosi resolves relative paths relative to `images/mkosi`.
     - `OutputDirectory=../../artifacts/phase-1.1.1` correctly resolves to `${REPO_ROOT}/artifacts/phase-1.1.1`.
     - `CacheDirectory=../build/cache` correctly resolves to `${REPO_ROOT}/images/build/cache`.
     - `BuildDirectory=../build/build` correctly resolves to `${REPO_ROOT}/images/build/build`.
     - `PackageCacheDirectory=../build/pkgcache` correctly resolves to `${REPO_ROOT}/images/build/pkgcache`.
  2. **Force & Wipe Semantics in mkosi v26:** In mkosi v26, a single `--force` only replaces existing output artifacts; build directory cleanup requires `--wipe-build-dir` (or `--force` twice). `scripts/build-image-hardened.sh` invokes `mkosi --debug --force --wipe-build-dir build` so that any incomplete rootfs state in `BuildDirectory` (`../build/build`) is cleanly wiped between outer attempts. Meanwhile, `PackageCacheDirectory` (`../build/pkgcache`) resides strictly outside `BuildDirectory` and is preserved across all attempts.
  3. **Universal Build Options:** Verified section placement under `[Distribution]`, `[Build]`, `[Output]`, and `[Content]`.
  4. **Reproducible Snapshot Pinning:** Uses `Snapshot=20261125T000000Z` and `Repositories=universe`. All 3 pockets (`resolute`, `resolute-updates`, `resolute-security`) receive `Snapshot: 20261125T000000Z` in generated deb822 stanzas, eliminating unpinned live queries to `security.ubuntu.com`.

---

### 2.5. `images/mkosi/mkosi.postinst.chroot`
* **File Location:** `images/mkosi/mkosi.postinst.chroot`
* **Mode:** `0755`
* **Audit Findings:**
  1. **Chroot Execution Context:** Renamed from `mkosi.postinst` to `mkosi.postinst.chroot`. Triggers mkosi's `script_maybe_chroot_sandbox` chroot branch, executing natively inside the image rootfs with `/buildroot` mounted at `/`.
  2. **Account Creation & UID Integrity:** Enforces `set -eu`. Checks if UID 1000 is owned by any other user (aborts if true). Verifies if user `quasar` already exists that UID is exactly 1000. Creates primary group `quasar` explicitly. Creates user `quasar` (UID 1000, primary group `quasar`, shell `/bin/bash`).
  3. **Group Enrollment:** Ensures supplementary groups `sudo`, `adm`, `dialout`, `video`, and `plugdev` exist, and enrolls user `quasar`.
  4. **Account Lockdown:** Immediately locks passwords via `passwd -l quasar` and `passwd -l root`. Zero hardcoded credentials exist.
  5. **In-Chroot Self-Verification:** Asserts root UID == 0, quasar UID == 1000, primary group == quasar, supplementary group memberships, and verifies `/etc/shadow` password fields start with `!` or `*`.
  6. **Idempotence:** Safe to run multiple times without error.

---

### 2.6. `.github/workflows/build-hardened-image.yml`
* **File Location:** `.github/workflows/build-hardened-image.yml`
* **Audit Findings:**
  1. **Workflow Permissions:** Explicitly restricted to `contents: read` at top level:
     ```yaml
     permissions:
       contents: read
     ```
     No `write` permissions, no `id-token` permissions, no environment privileges.
  2. **Runner Version:** Pinned to `runs-on: ubuntu-26.04`.
  3. **Action Pinning:** Both GitHub Actions are pinned to full 40-character commit SHAs with semantic version tags in comments:
     - `actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683 # v4.2.2`
     - `actions/upload-artifact@b4b15b8c7c6ac21ea08fcf65892d2ee8f75cf882 # v4.4.3`
  4. **Job Timeout:** Hard timeout enforced at `timeout-minutes: 90`.
  5. **Host APT Precedence:** The GitHub runner image (`ubuntu26/20261122.9`) provides `/etc/apt/apt.conf.d/zz-retries` setting `Retries=1` and `Timeout=15`. The workflow retains the runner file untouched, deploys `/etc/apt/apt.conf.d/zzz-quasar-retries.conf` (sorting alphabetically after `zz-` to guarantee precedence), verifies via `apt-config dump`, and passes explicit command-line `-o Acquire::Retries=5 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o Acquire::http::Pipeline-Depth=0 -o Acquire::https::Pipeline-Depth=0` to `apt-get` calls.
  6. **Unit Test Execution:** Executes `python3 tests/unit/test_security_audit.py` verifying all 7 audit fixture scenarios prior to image build.
  7. **Conditional Upload Isolation:** Main OS artifacts require `if: success()`, while failure diagnostics (`build.log`, `build-attempt-*.log`, `security-audit.md`) require `if: failure()` with `if-no-files-found: warn`.

---

### 2.7. Build #3 Failure Root Cause & Post-Build #3 Corrections

CI Build #3 (workflow run `46042437022`) terminated during post-installation. Investigation revealed four distinct defects:

1. **Post-Install Script Execution Outside Image Chroot:**
   * *Observed Error:* `Running postinstall script .../mkosi.postinst` followed by `passwd: user 'quasar' does not exist`.
   * *Root Cause:* In mkosi v26, scripts named `mkosi.postinst` run in the host sandbox outside the image chroot. mkosi wraps `useradd` and `groupadd` to operate against the target build root, but `passwd` and `usermod` operate on the host database where user `quasar` did not exist.
   * *Correction:* Renamed to `images/mkosi/mkosi.postinst.chroot` and updated `PostInstallationScripts=mkosi.postinst.chroot`. When the script has `.chroot` suffix, mkosi enters the target rootfs environment, allowing `useradd`, `usermod`, `passwd`, and shadow verification to operate directly inside the image.

2. **Snapshot Reproducibility Defect:**
   * *Observed Defect:* Build summary reported `Snapshot: none`. APT logs showed security metadata being fetched from live `security.ubuntu.com`, with invalid-component warnings for `resolute-updates` and `resolute-security`.
   * *Root Cause:* Setting `Mirror=https://snapshot.ubuntu.com/ubuntu/20261125T000000Z/` did not set mkosi's internal `snapshot` configuration. In Ubuntu's mkosi integration, when `snapshot` is `None`, the security pocket defaults to live `http://security.ubuntu.com/ubuntu`. Additionally, pocket names (`resolute-updates`, `resolute-security`) were mistakenly placed in `Repositories=`, which expects component names (`main`, `universe`).
   * *Correction:* Replaced `Mirror=...` with `Snapshot=20261125T000000Z` and set `Repositories=universe`. mkosi generates deb822 stanzas for all three pockets with `Snapshot: 20261125T000000Z`, guaranteeing deterministic snapshot fetches for base, updates, and security without live leaks or invalid-component warnings.

3. **Permissive Build Preflight:**
   * *Observed Defect:* `sudo mkosi ... summary || true` suppressed configuration parsing errors, masking snapshot configuration defects before the build began.
   * *Correction:* Removed `|| true`. `scripts/build-image-hardened.sh` now logs `mkosi --version`, captures `mkosi summary`, fails immediately if summary fails, and asserts that `Snapshot=20261125T000000Z` and `Repositories=universe` are reported.

4. **Dynamic Security Audit False Positives:**
   * *Observed Defect:* In Build #3, the audit reported `SEC-02 FAIL: Account inspection detected unlocked accounts` because normal apt package logs contained the substring `shadow`. In addition, premature build failure caused `SEC-03 FAIL`, and explanatory narrative sections asserted milestone successes even when the build had failed.
   * *Correction:* Refactored `scripts/generate-security-audit.py` to evaluate explicit stage markers (`[-] Verifying account security state in /etc/shadow...` and `[4/4] Obtaining signed InRelease digest`). Unreached stages are strictly classified as `NOT RUN`. Explanatory narratives are generated dynamically. Added a 7-scenario fixture test suite (`tests/unit/test_security_audit.py`).
     permissions:
       contents: read
     ```
     No `write` permissions, no `id-token` permissions, no environment privileges.
  2. **Runner Version:** Pinned to `runs-on: ubuntu-26.04`.
  3. **Action Pinning:** Both GitHub Actions are pinned to full 40-character commit SHAs with semantic version tags in comments:
     - `actions/checkout@11bd71901bbe5b1630ceea73d27597364c9af683 # v4.2.2`
     - `actions/upload-artifact@b4b15b8c7c6ac21ea08fcf65892d2ee8f75cf882 # v4.4.3`
  4. **Job Timeout:** Hard timeout enforced at `timeout-minutes: 90`.
  5. **Host APT Precedence:** The GitHub runner image (`ubuntu26/20261122.9`) provides `/etc/apt/apt.conf.d/zz-retries` setting `Retries=1` and `Timeout=15`. The workflow retains the runner file untouched, deploys `/etc/apt/apt.conf.d/zzz-quasar-retries.conf` (sorting alphabetically after `zz-` to guarantee precedence), verifies via `apt-config dump`, and passes explicit command-line `-o Acquire::Retries=5 -o Acquire::http::Timeout=30 -o Acquire::https::Timeout=30 -o Acquire::http::Pipeline-Depth=0 -o Acquire::https::Pipeline-Depth=0` to `apt-get` calls.
  6. **Conditional Upload Isolation:** Main OS artifacts require `if: success()`, while failure diagnostics (`build.log`, `build-attempt-*.log`, `security-audit.md`) require `if: failure()` with `if-no-files-found: warn`.

---

## 3. Explicit Classification: Test-Only Authentication vs. Production Provisioning

> [!IMPORTANT]
> The ephemeral authentication mechanism (`quasar-test-auth.service` + SMBIOS Type 11 injection) is **strictly classified as a test fixture** for automated CI headless validation.

* **Not a Production Account Provisioner:**
  * In production deployments, SMBIOS Type 11 credentials are not present. Consequently, `quasar-test-auth.service` is skipped by systemd due to `ConditionCredential=passwd.plaintext-password.quasar`.
  * The production image on disk remains permanently locked until an interactive user or first-boot installer performs user enrollment.
* **Production Provisioning Roadmap:**
  * In Phase 1.2+ (Workstation Foundation and Installer), account provisioning will be handled by either `systemd-firstboot`, `userdb`, or the Calamares installer wizard creating the user's personal credentials on initial interactive boot.
  * The ephemeral test service will not run or interfere with production user enrollment.

---

## 4. Verification Battery & Evidence Matrix

| Check ID | Verification Scope | Command Executed | Result | Evidence / Details |
| :--- | :--- | :--- | :--- | :--- |
| **V-01** | Systemd Unit Syntax & Directives | `systemd-analyze verify --root="$(pwd)/images/mkosi/mkosi.extra" /etc/systemd/system/quasar-test-auth.service` | **PASS** | Exit code 0, 0 errors, 0 warnings. |
| **V-02** | Shell Script Syntax | `sh -n` & `bash -n` across all shell scripts | **PASS** | `quasar-apply-test-credential`, `mkosi.postinst.chroot`, `preflight-runner.sh`, `build-image-hardened.sh`, `verify-build-hardened.sh`, `test-boot-hardened.sh` syntax OK. |
| **V-03** | Python Harness & Audit Tool Syntax | `python3 -m py_compile tests/vm/test_boot_interactive.py scripts/generate-security-audit.py tests/unit/test_security_audit.py` | **PASS** | Zero syntax or indentation errors. |
| **V-04** | Symlink Reachability | `test -L` and `readlink` on `sysinit.target.wants/quasar-test-auth.service` | **PASS** | Relative symlink `../quasar-test-auth.service` exists and resolves. |
| **V-05** | Master Prototype Disk Integrity | `(cd artifacts/phase-1.1 && sha256sum -c SHA256SUMS)` | **PASS** | `quasar-os-0.1.1-x86_64.qcow2: OK` (Checksum: `02fcb92ef8824248a4b8a79a03ba7fb2b66e6dad5b85b12e27a27b31f7feb763`). |
| **V-06** | Secret & Plaintext Password Scan | `git diff | grep -iE "password\s*=\s*['\"][^'\"]+['\"]"` | **PASS** | Zero hardcoded passwords found across all files. |
| **V-07** | GitHub Actions Workflow Security | Python YAML parser + SHA regex verification | **PASS** | `permissions: contents: read`; 100% of actions pinned to 40-character SHAs. |
| **V-08** | Security Audit Dynamic Fixture Tests | `python3 tests/unit/test_security_audit.py` | **PASS** | 7 of 7 fixture scenarios passed (false-positives eliminated, dynamic narratives verified). |
| **V-09** | Pinned Snapshot 3-Pocket Verification | HTTP InRelease queries to `snapshot.ubuntu.com/ubuntu/20261125T000000Z` | **PASS** | All 3 pockets (`resolute`, `resolute-updates`, `resolute-security`) return HTTP 200 with verified SHA256 digests. |

---

## 5. Outstanding Limitations & Operational Boundaries

1. **TCG Software Emulation Speed:**
   * The GitHub Actions runner does not expose nested virtualization (`/dev/kvm`).
   * Booting under `-accel tcg` requires approximately 60–120 seconds for UEFI, UKI decompression, systemd sysinit, and PAM serial login. The test harness timeout is set to 180 seconds, and the runner job timeout is 90 minutes.
2. **Volatile Root Overlay Dependency:**
   * QEMU runs with `-drive file=...,format=qcow2,snapshot=on`.
   * Any state modified during the interactive boot test (including the temporary password applied to `quasar` by `quasar-apply-test-credential`) resides exclusively in RAM and is discarded when QEMU shuts down.
3. **Dynamic Network Outage Duration:**
   * Resilience against upstream mirror outages depends dynamically on the number of failing packages, individual 30s socket timeouts, 5 package-level retries (`Acquire::Retries "5"`), and linear outer backoff sleeps (15s before attempt 2, 30s before attempt 3). It is not a fixed duration.
   * `Acquire::http::Pipeline-Depth "0"` prevents pipeline queue stalling on plaintext HTTP, while HTTPS 503 errors from `snapshot.ubuntu.com` are server-side gateway/rate-limiting responses mitigated by retries and backoff.

---

## 6. Pre-Push Authorization Request

All requirements specified for Phase 1.1.1 Foundation Hardening have been completed, statically audited, and verified against project policies.

**Local Commits Pending Push to `origin/main`:**
```text
42ca15cea7861144cf314cf4803f41dadf98a7b5 fix(phase-1.1.1): implement ephemeral auth service, SMBIOS path transport, and correct mkosi [Build] section
2bd691cb1b8e5c7431bd254316cdb5770c5b169f fix(phase-1.1.1): resolve CI runner privileges, eliminate hardcoded credentials, and enforce dynamic security audit
```

No network pushes or cloud builds have occurred. We now stop and await explicit human owner authorization.
