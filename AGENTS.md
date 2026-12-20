# PSA Team 09 — Agent Guidelines

NixOS flake repository for TUM _Praktikum Systemadministration_ (PSA), Team 09.

## Environment Overview

- **Domain**: `psa-team9.cit.tum.de`
- **Team subnet**: `192.168.9.0/24` (transit subnets to teams 1–8: `192.168.91.0/24`–`192.168.98.0/24`)
- **VMs**:
  - `vmpsateam09-01` (`192.168.9.1`): router, BIND DNS, dnsmasq DHCP, DB client
  - `vmpsateam09-02` (`192.168.9.2`, secondary `192.168.9.3`): Nginx webserver, PostgreSQL + backup, Vaultwarden, RAID5 + NFS/Samba fileserver

## Repository Layout

- `flake.nix` — NixOS system definitions (`vmpsateam09-01`, `vmpsateam09-02`), dev shell, `alejandra` formatter
- `common/` — modules shared by both VMs (networking, firewall, users, SSH, sops, autofs, test scripts)
- `vmpsateam09-01/`, `vmpsateam09-02/` — VM-specific configs, services, zone files, scripts, secrets
- `tasks/` — exercise sheets (`PSA_A01.txt`–`PSA_A07.txt` and PDFs)
- `docs/` — German Wiki writeups (`AufgabeXX.md`)
- `guides/` — task-specific guidelines for agents
- `Makefile` — deployment targets (`make deploy-01`, `make deploy-02`, `make deploy-all`)

## Core Principles

1. **Simplicity and understandability first.** Favor straightforward, readable solutions across NixOS config, test scripts, and documentation—especially in config and test scripts.
2. **Only include what is necessary.** Do not add speculative options, extra abstractions, or defensive boilerplate that the exercise and VM do not actually need.
3. **Flag disproportionately complex task requirements.** Many minor details in `tasks/PSA_A0X.txt` are not strictly enforced. If a small requirement would massively complicate the config, script, or setup, **stop and flag it to the user** with the trade-off and a simpler alternative. Never silently drop a requirement and never implement an over-engineered workaround without user review.
4. **Languages.**
   - **English**: NixOS config, code comments, test scripts, and agent guides.
   - **German**: Wiki documentation in `docs/AufgabeXX.md`.
5. **Do not treat existing files as gold standard.** Existing configs and `docs/Aufgabe*.md` files have not all been reviewed or minimized. Follow the guides below rather than blindly copying existing patterns.

## Task Guides

Read the relevant guide before working in that area:

- **NixOS configuration (writing or reviewing)**: [`guides/nix-config.md`](guides/nix-config.md)
- **Wiki documentation (`docs/AufgabeXX.md`)**: [`guides/docs.md`](guides/docs.md)
- **Test scripts (`test_PSA_XX.sh`)**: [`guides/test-scripts.md`](guides/test-scripts.md)

## Commands

- Format Nix files: `nix fmt .`
- Evaluate/check flake without deploying: `nix flake check` (or build a single VM with `nix build .#nixosConfigurations.vmpsateam09-01.config.system.build.toplevel`)
- Deploy to VMs (only when explicitly asked by the user): `make deploy-01`, `make deploy-02`, `make deploy-all`
