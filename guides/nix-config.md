# Guide: NixOS Configuration

Follow this guide when adding, editing, or reviewing NixOS modules in `common/`, `vmpsateam09-01/`, and `vmpsateam09-02/`.

## 1. Keep Config Minimal and Obvious

- **Include only strictly necessary options.** Every option should exist either to satisfy an exercise requirement in `tasks/PSA_A0X.txt` or to keep the VM functioning reliably.
- **Rely on NixOS defaults.** Do not explicitly set options to their default values, and do not add speculative hardening, extra packages, or "nice-to-have" tuning unless required.
- **Prefer plain Nix over clever abstractions.**
  - Avoid dense helper chains (`foldlAttrs`, `intersectAttrs`) when straightforward lists, attribute sets, or simple `map` expressions are easier to read.
  - Only generate repetitive entries programmatically (e.g., routes or team subnets for teams 1–8) when it clearly reduces repetition without hurting readability.
- **Keep module boundaries clean.**
  - Shared settings go in `common/`.
  - Host-specific settings go in `vmpsateam09-01/` or `vmpsateam09-02/`, organized by service or topic (one focused `.nix` file per service).
  - Keep service-specific firewall rules, tmpfiles rules, and sops declarations in the same module as the service that needs them.

## 2. Comments

- **Keep comments in `.nix` files to a minimum.**
- Comment **only non-obvious parts**, concisely explaining _why_ something is configured that way—not _what_ an obvious option does.
  - Good: `# Clients using DHCP option 121 ignore option 3, so repeat the default route here.`
  - Good: `# Generate key on the VM so it never enters the world-readable Nix store.`
  - Good: `# Note: set Samba passwords manually via smbpasswd -a <user>.`
  - Bad: `# Enable nginx` or `# Open port 53 in firewall`.
- Detailed explanations for non-Nix readers belong in `docs/AufgabeXX.md`, not in `.nix` files.

## 3. Secrets and Stateful Data

- **Never commit plaintext secrets.** Manage credentials with `sops-nix`:
  - `secrets.yaml` for secrets shared by both VMs.
  - `<vm>/secrets.yaml` for secrets used on a single VM.
- **Never put generated private keys in `/nix/store`.** Generate or store runtime keys/certs in `/var/lib/...` or `/run/secrets/...` with tight permissions.
- Document any required out-of-band manual step (VirtualBox setup, `mdadm`, `smbpasswd`, etc.) briefly in a comment if non-obvious, and fully in the corresponding `docs/AufgabeXX.md`.

## 4. Handling Task Requirements and Deviations

Before implementing an exercise, read the relevant `tasks/PSA_A0X.txt`.

- **Flag disproportionate complexity for user review.** If a small requirement in the task description would massively complicate the NixOS config (extra daemons, fragile workarounds, intricate ACL/conntrack hacks, etc.):
  1. Do **not** silently build a complex hack.
  2. Do **not** silently omit the requirement.
  3. **Stop and flag it to the user**, explaining why it adds disproportionate complexity and proposing a simpler alternative.
- Deviations from the exercise text are often fine in PSA, **but only after the user explicitly approves them**.
- Where NixOS naturally solves something declaratively instead of imperatively (e.g., `systemd-networkd` instead of manual `ip` commands, systemd timers instead of `crontab`), prefer the clean NixOS way—unless the exercise specifically requires a concrete interface (like `/root/test_PSA_XX.sh`), and still flag ambiguous cases.

## 5. Formatting and Verification

- Run `nix fmt .` (uses `alejandra`) after editing `.nix` files.
- Verify that the modified host configuration evaluates cleanly (e.g., `nix build .#nixosConfigurations.<vm>.config.system.build.toplevel` or `nix flake check`) before finishing.
- Do not run `make deploy-*` unless the user explicitly asks to deploy.

## 6. Config Review Checklist

When reviewing existing `.nix` modules, check each option and file against:

1. **Necessity**: Is this option actually required by an exercise or for the VM to run? Can it be removed or left at NixOS default?
2. **Clarity**: Can a reader understand what this module configures in a few seconds? Is any Nix expression unnecessarily clever?
3. **Duplication & drift**: Are the same paths, networks, or tmpfiles rules declared in multiple places? Do referenced files (scripts, zones, secrets) exist?
4. **Comments**: Are trivial comments removed, and are genuinely non-obvious workarounds briefly explained?
5. **Flagged complexity**: Is any complex block only there for a minor task detail that should be brought to the user for review?
