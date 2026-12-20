# Guide: Test Scripts (`test_PSA_XX.sh`)

Follow this guide when designing the shared test helper library and writing exercise test scripts (`test_PSA_02.sh`–`test_PSA_07.sh`).

## 1. Core Goal: Maximum Simplicity and Readability

Each exercise sheet asks for `/root/test_PSA_XX.sh` on the relevant VM(s) to **test and/or display** (*"testet bzw. anzeigt"*) the essential settings and behavior of that exercise.

Reviewers run these scripts as `root` and may also read them directly. Therefore:

- **Read like a top-to-bottom checklist.** A reader should understand every step at a glance without tracing indirection.
- **Prefer plain CLI commands over clever Bash.** Use standard tools directly (`ip`, `ping`, `dig`, `curl`, `nft`, `ss`, `systemctl`, `psql`, `df`, `mdadm`, `smbclient`, etc.).
- **Do not over-engineer checks.** If verifying a detail requires 20 lines of fragile `awk`/counter parsing or custom Bash gymnastics, simplify the check—or just `show` the command output so a human reviewer can read it directly.
- **Keep scripts safe and non-destructive.** Never permanently alter service state, config, or user data. If a write test is needed (e.g., creating a temp file or DB row), clean it up immediately (e.g., via `trap`).
- **Keep output clean and scannable.** Print the command being run, its output (or concise result), and a clear `PASS` / `FAIL` summary at the end.

## 2. Shared Helper Library

Use a **small, shared Bash library** (e.g., `common/scripts/lib.sh`, linked onto the VM at a clear path such as `/root/psa_test_lib.sh` so reviewers reading `/root/test_PSA_XX.sh` can inspect it easily) to avoid repeating boilerplate across scripts.

Keep the library tiny (~30–60 lines of plain Bash, no external dependencies) with only the essentials:

| Helper | Purpose |
| --- | --- |
| `require_root` | Exit early with a clear hint if `EUID != 0`. |
| `section "Title"` | Print a readable header matching the exercise structure. |
| `show "Label" cmd [args...]` | Display configuration or state: print label + command and run it. |
| `check "Label" cmd [args...]` | Run a test: print label + command, run it, record `PASS` (exit 0) or `FAIL` (non-zero). |
| `check_fail "Label" cmd [args...]` | Optional negative test (e.g., blocked port, rejected DB login): `PASS` on non-zero exit, `FAIL` on exit 0. |
| `summary` | Print total `passed` / `failed` counts and exit non-zero if any check failed. |

Guidelines for the library:
- Do **not** turn the library into a framework. No complex DSL, color/terminal hacks, or domain-specific wrappers that hide what command actually runs.
- Use `set -uo pipefail` (not `set -e`, so one failed `check` does not abort the rest of the script before `summary`).
- Always print the executed command cleanly so the reviewer sees *how* each aspect is verified.

### Target Style Example

A typical `test_PSA_XX.sh` should look roughly like this:

```bash
#!/usr/bin/env bash
source /root/psa_test_lib.sh
require_root

section "1. Network addresses and routes"
show "Interfaces" ip -brief address
show "IPv4 routes" ip -4 route show
check "Ping team peer" ping -c 1 -W 2 192.168.9.2

section "2. Firewall rules"
show "Incoming rules" nft list chain inet nixos-fw input-allow
show "Outgoing rules" nft list chain inet assignment output
check "HTTP through proxy" curl -fsS -o /dev/null https://example.org/
check_fail "Direct HTTPS to 1.1.1.1 is blocked" curl -fsS --noproxy '*' --connect-timeout 3 https://1.1.1.1/

summary
```

## 3. What to Test vs. What to Show

Match the exercise sheet's *"testet bzw. anzeigt"* wording naturally:

- Use **`show`** for configuration and status that is clearest by inspection (routing tables, `nft` chains, `systemctl status` / timers, `mdadm --detail`, `df -h`, `exportfs -v`, `logrotate` config).
- Use **`check`** / **`check_fail`** for concrete, reliable pass/fail behaviors (connectivity, DNS forward/reverse lookups, HTTP/HTTPS responses, allowed vs. rejected DB logins, autofs mount access, backup execution or verification).
- **Avoid flaky external dependencies** where possible. When checking other teams' VMs/services (ping, DNS forwarding, remote NFS homes), remember another team's VM might be temporarily down—either test a representative set or use `show` / a clear note rather than making the whole script brittle.

## 4. VM Placement and Packaging

- **Location on VM**: `/root/test_PSA_XX.sh` (executable), matching the task statements.
- **Which VMs**:
  - Put shared/cross-VM scripts in `common/` (use a simple `case "$(hostname -s)" in ...` only if VM 01 and VM 02 need slightly different peer IPs or checks).
  - Put VM-specific service test scripts on the VM running the service (or make them host-aware if meaningful checks also run from the sibling VM, e.g., testing VM 02's DB or webserver from VM 01).
- **Runtime dependencies**: Make sure any CLI tools invoked by a test script are available on that VM (`environment.systemPackages` or explicit runtime path), and keep scripts working in a non-interactive root shell (`sudo -i /root/test_PSA_XX.sh`).

## 5. Flagging Overly Complex Tests

If testing a minor requirement from `tasks/PSA_A0X.txt` reliably via script would require ugly workarounds, brittle timing, or extra test infrastructure:

- **Flag it to the user for review** instead of writing a complicated script block.
- Propose either displaying the relevant config/status with `show` or noting a manual verification step in `docs/AufgabeXX.md`.
