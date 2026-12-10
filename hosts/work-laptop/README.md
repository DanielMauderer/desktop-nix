# work-laptop

Work laptop — heavy development, policy-bound. Install guide:
[INSTALL.md](INSTALL.md).

- **Role:** heavy dev
- **GPU:** Intel iGPU (verify exact model at install) — VAAPI hardware decode
- **Kernel:** default nixpkgs
- **Modules:** `base` + `desktop` + `net` (home-server VPN client on `wg0`,
  peer `10.100.0.5` — `ssh home-server` + the NFS share, mounted over the VPN).
  No gaming, no waydroid. Work VPN on `wg1` + sops secrets, see INSTALL.md.
- **Disk:** disko **LUKS2 + ext4 root + ESP**, zram swap.
- **Monitors:** kanshi profiles `work-laptop-docked-dual` (both M27Qs matched by
  EDID, since the dock renumbers DP-n; internal off) and
  `work-laptop-docked-hdmi` (eDP-1 + HDMI-A-1); undocked falls back to
  `laptop-internal`. With two externals, a Hyprland Lua hook pins workspaces 1-5
  to the left one and 6-10 to the right one.
- **Work apps:** `teams-for-linux`, `glab` (GitLab CLI), `git-spice` (stacked MRs;
  also linked as `git-spice`, since nixpkgs only ships `gs`) — host-only, via
  home-manager.
- **Claude skills:** `claude-skills/` holds personal GitLab-workflow skills
  (`fix-pipeline`, `fix-mr-comments`, `ticket`) plus `lis-*` reference skills
  that agents load for repeated LIS chores (stack, conflicts, checks, MR status,
  handbook, scratch worktree, boot check, guard-safe commands), linked into
  `~/.claude/skills/` so they work in every work repo. Each defers to a
  same-named repo skill in `.claude/skills/` for repo-specific details.

## How this host differs (hardening)

This is the one machine with a corporate security policy, so it tightens the
shared baseline:

- **Idle policy:** 5-min screen lock (shared) but auto-suspend lengthened to
  **30 min** so an unattended build or a long docked meeting isn't force-suspended.
- **WireGuard VPN:** the work VPN client (`wg-quick` + sops-nix private key) —
  see [INSTALL.md](INSTALL.md) §VPN. Encrypted full-disk (LUKS), key-only SSH
  inherited from `core`, firewall on, no Android runtime.
- **Corporate CAs:** add any work-issued CAs to `security.pki.certificates` in
  `default.nix` if internal services need them.

`hardware.nix` carries the Intel enablement; `hardware/` holds the generated
`hardware-configuration.nix` (added at install).
