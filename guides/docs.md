# Guide: Wiki Documentation (`docs/AufgabeXX.md`)

Follow this guide when writing or updating assignment documentation in `docs/`.

## 1. Audience, Language, and Tone

- **Audience**: PSA reviewers who know Linux system administration well, **but do not know Nix or NixOS**.
- **Language**: Clear, natural **German** (for the TUM PSA Wiki). Standard technical terms (_Firewall_, _Reverse Lookup_, _Primary/Secondary_, _Socket_, _Bind Mount_) can stay in their usual German sysadmin phrasing. Always try to keep an english term rather than translating them into german, which nobody understands.
- **Style**: Concise, factual, and easy to scan. Do not overcomplicate or pad explanations. Use short Markdown tables for IPs, ports, users, or mappings when they summarize information faster than prose.
- **Note on existing docs**: Existing files in `docs/` are unreviewed drafts and may be outdated or overly Nix-centric. Always verify against the current NixOS config and `tasks/PSA_A0X.txt`.

## 2. Structure

Follow the sections of the corresponding `tasks/PSA_A0X.txt`:

1. Title: `# AufgabeXX - <Thema>`
2. Main sections matching the exercise parts (`## 1. ...`, `## 2. ...`).
3. Keep cross-references brief (e.g., `[Aufgabe02](Aufgabe02.md)`) instead of repeating setup from earlier tasks.
4. Include any required **out-of-band / manual steps** not captured in NixOS config (e.g., `VBoxManage` disk creation, `mdadm --create`, `smbpasswd`, coordination with other teams).
5. Include any specific items requested by the exercise sheet (e.g., prominent access link for the web application in Aufgabe 6, list of default services in Aufgabe 1).

## 3. Citing NixOS Configuration

- **Include almost all relevant configuration** for the exercise in `docs/AufgabeXX.md` (NixOS options, zone files, nftables rules, backup scripts, etc.) so the writeup is self-contained without needing to browse the repo.
- Always name the real repository file path (e.g., `vmpsateam09-01/services/dns-server.nix`) and make sure cited snippets **match the actual current config**—no stale IPs, paths, or removed options.
- **Omit pure Nix boilerplate** when citing snippets (e.g., `{ config, lib, pkgs, ... }:` headers or unrelated imports) unless needed for context.
- **Explain what the config does in plain Linux terms**—either in a short paragraph before the code block or via slightly more detailed inline comments inside the doc's code block (it is fine for cited blocks in `docs/` to have more explanatory comments than the actual `.nix` files, which stay minimal).

## 4. Explaining NixOS to Non-Nix Readers

Do not assume any Nix knowledge. At the same time, **do not over-explain Nix internals when they are not the point**—often the general Linux/service setup is what matters most.

Apply this balance:

- **Translate NixOS mechanisms into what happens on the Linux system.**
  - Examples:
    - `networking.useNetworkd = true` → NixOS generates `/etc/systemd/network/40-enp0s8.network` for `systemd-networkd`.
    - `systemd.tmpfiles.rules` → systemd creates directories/symlinks and sets owner/permissions automatically at boot/activation.
    - `sops.secrets` / `sops.templates` → encrypted secrets are decrypted at boot and rendered into `/run/secrets/rendered/...` (never stored in plaintext in Git).
    - `lib.mkForce` → replaces NixOS's default value instead of merging with it.
    - `pkgs.writeShellApplication` → packages a script together with its required CLI tools so it runs reliably from systemd without depending on `PATH`.
- **Explain non-obvious Nix syntax briefly when it appears in a cited block.**
  - If a snippet uses `let ... in`, `map`, `lib.range`, `lib.genAttrs`, `//` (merging attribute sets), string interpolation `${...}`, or `|>`, add a one-sentence explanation of what it expands to (e.g., _"erzeugt für Teams 1–8 jeweils eine Route über `192.168.9.1`"_).
  - If a helper expression is purely mechanical Nix plumbing and obscures the actual setup, briefly describe the generated result in prose or a table alongside the snippet.
- **Prioritize the operational setup over Nix implementation trivia.**
  - Focus on _what the service does_, _how machines interact_, _which ports/permissions/credentials apply_, and _why a design choice was made_ (e.g., why `pg_basebackup` was chosen, why `RouteMetric` is set, why `notrack` is used for ports 80/443).

## 5. Deviations and Simplifications

- If the implementation differs from the Ubuntu-oriented phrasing of `tasks/PSA_A0X.txt` (e.g., declarative NixOS networking instead of imperative `ip` commands, `systemd` timer instead of `crontab`), state briefly why this equivalent approach was used.
- If a task requirement looks disproportionately complex and has not yet been discussed, **flag it to the user for review** rather than silently documenting a workaround or leaving it out.
