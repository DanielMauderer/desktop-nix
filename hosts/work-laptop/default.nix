{
  config,
  lib,
  pkgs,
  inputs,
  ...
}:
let
  # Flip after the host age key is enrolled and `sops updatekeys` has run on
  # secrets/work-laptop/*.yaml (INSTALL.md §2) — until then this box can't
  # decrypt them, and secret activation would fail.
  enrolled = true;
  yaam = inputs.yaam.packages.${pkgs.stdenv.hostPlatform.system}.default;
in
{
  imports = [
    ../../modules/nixos/base
    ../../modules/nixos/desktop
    ../../modules/nixos/net
    ./hardware.nix
    ./hardware/hardware-configuration.nix
  ];

  networking.hostName = "work-laptop";
  system.stateVersion = "25.05";

  # home-server VPN client (wg0, split-tunnel 10.100.0.0/24): `ssh home-server` +
  # the NFS share. Roams, so nfsHost stays at the VPN IP (the default).
  services.homeServerClient = {
    enable = true;
    address = "10.100.0.5/32";
  };

  # Work VPN (wg1) and personal secrets. Everything company-specific lives
  # inside the sops files, not in this repo's plaintext:
  # - secrets/work-laptop/vpn.yaml  `vpn-wg-conf`: the full wg-quick config
  #   (key, address, peer, MTU, keepalive) from the old NetworkManager `wg0`.
  # - secrets/work-laptop/user.yaml `ssh-id-ed25519` (passphrase-protected) and
  #   `npmrc` (the whole ~/.npmrc, registry tokens included).
  # - secrets/work-laptop/nix.yaml  `nix-access-tokens`: the nix.conf line
  #   `access-tokens = github.com=<PAT>` (fine-grained, yaam Contents: read) so
  #   root (autoUpgrade, update-local) can fetch the private yaam input.
  sops = lib.mkIf enrolled {
    secrets = {
      nix-access-tokens = {
        sopsFile = ../../secrets/work-laptop/nix.yaml;
        # Readable by the user too, so unprivileged `nix flake update` works.
        owner = "maudi";
      };
      vpn-wg-conf.sopsFile = ../../secrets/work-laptop/vpn.yaml;
      ssh-id-ed25519 = {
        sopsFile = ../../secrets/work-laptop/user.yaml;
        owner = "maudi";
        path = "/home/maudi/.ssh/id_ed25519";
      };
      npmrc = {
        sopsFile = ../../secrets/work-laptop/user.yaml;
        owner = "maudi";
        path = "/home/maudi/.npmrc";
      };
    };
  };
  # `!include`: a missing file (before the first activation) is not an error.
  nix.extraOptions = lib.mkIf enrolled "!include ${config.sops.secrets.nix-access-tokens.path}";
  # Full IPv4 tunnel, on demand: `systemctl start wg-quick-wg1`. wg0 stays
  # reserved for the home-server client.
  networking.wg-quick.interfaces.wg1 = lib.mkIf enrolled {
    configFile = config.sops.secrets.vpn-wg-conf.path;
    autostart = false;
  };
  # sops-nix would otherwise create ~/.ssh root-owned for the key symlink.
  systemd.tmpfiles.rules = lib.mkIf enrolled [ "d /home/maudi/.ssh 0700 maudi users -" ];

  home-manager.users.maudi = {
    # Teams, work-only: Electron wrapper around the web client (Microsoft's
    # native Linux client is discontinued).
    # glab: GitLab CLI for the work GitLab.
    # git-spice: stacked MRs. nixpkgs ships it only as `gs`,
    # which collides with Ghostscript, so add an unambiguous `git-spice` name.
    home.packages = [
      pkgs.teams-for-linux
      pkgs.glab
      (pkgs.symlinkJoin {
        name = "git-spice";
        paths = [ pkgs.git-spice ];
        postBuild = "ln -s gs $out/bin/git-spice";
      })
      yaam
    ];

    # yaam: dashboard of the LIS tickets in flight (worktree, Claude session,
    # MR stack) and their lifecycle: `yaam`, or `yaam <KEY>` to start a ticket.
    # Commands are argv arrays; {key}, {branch}, … are yaam's placeholders.
    xdg.configFile."yaam/config.toml".source = (pkgs.formats.toml { }).generate "yaam-config.toml" {
      attach_escape = "ctrl-\\";
      next_waiting = "alt-n";
      refresh_seconds = 30;
      repo = [
        {
          name = "lis";
          path = "~/git/laboratory-information-system";
          worktree_dir = ".claude/worktrees";
          key_pattern = "^[A-Z][A-Z0-9]+-[0-9]+";
          forge = "gitlab";
          plan_file = "~/tickets/{key}-plan.md";
          env.CLAUDE_CODE_SUBAGENT_MODEL = "opus";
          start = [
            "claude"
            "-w"
            "{branch}"
            "--bg"
            "--model"
            "fable"
            "--effort"
            "max"
            "/ticket {key}"
          ];
          start_adhoc = [
            "claude"
            "-w"
            "{branch}"
            "--bg"
            "--model"
            "fable"
            "--effort"
            "max"
            "{prompt}"
          ];
          # No --model/--effort: the session keeps its own, flags start a copy.
          resume = [
            "claude"
            "--resume"
            "{session}"
            "--bg"
          ];
          start_here = [
            "claude"
            "--bg"
            "--model"
            "fable"
            "--effort"
            "max"
            "{prompt}"
          ];
          # The repo's wt hook also drops the worktree's databases.
          remove_worktree = [
            "direnv"
            "exec"
            "."
            "wt"
            "rm"
            "{slug}"
          ];
          # `w`: an MR of a stack in its own worktree (wt new <branch> <name>).
          add_worktree = [
            "direnv"
            "exec"
            "."
            "wt"
            "new"
            "{branch}"
            "{slug}"
          ];
          restack = [
            [
              "gs"
              "repo"
              "sync"
              "--no-prompt"
            ]
            [
              "gs"
              "branch"
              "restack"
              "--no-prompt"
            ]
          ];
          retarget = [
            [
              "gs"
              "repo"
              "sync"
              "--no-prompt"
            ]
            [
              "gs"
              "branch"
              "onto"
              "{target}"
              "--no-prompt"
            ]
            [
              "glab"
              "mr"
              "update"
              "{branch}"
              "--target-branch"
              "{target}"
            ]
          ];
          restack_prompt = "The restack of {branch} onto {target} stopped on conflicts. Resolve them as the lis-resolve-merge-conflict skill says and continue the rebase with `gs rebase continue`.";
          # `w` with an empty prompt: the new MR session learns its role and waits.
          own_worktree_prompt = "This worktree is the own worktree of the MR of {branch} in the stack of {key}. Load the yaam and lis-mr-status skills, read this MR's review threads and pipeline, report what is open, and wait for instructions.";
          # `c`: what I typed most into ended sessions, by name.
          prompts = {
            fix = "/fix-mr-comments";
            # Pre-approves commit + push. To also pre-decide a comment, type the prompt
            # instead: "/fix-mr-comments: F2 with the DB constraint, commit and push when green".
            fixpush = "/fix-mr-comments for this MR only. Commit and push once the lis-checks review-fix budget is green, without asking me again.";
            ci = "/fix-pipeline";
            stack = "Go through every MR of the stack of {key}: fix or answer all review comments (fix-mr-comments), carry the fixes up the stack (lis-mr-stack) and push. Ask me about anything that needs a decision.";
            conflicts = "Resolve the conflicts in this worktree as the lis-resolve-merge-conflict skill says and finish the merge or rebase.";
            main = "Bring {branch} up to date with main the way lis-mr-stack says for open MRs (merges only, no force-push), verify and push.";
          };
          restack_resume = [
            "claude"
            "--resume"
            "{session}"
            "--bg"
            "{prompt}"
          ];
        }
        # yaam itself: no tickets, so ad-hoc sessions only.
        {
          name = "yaam";
          path = "~/git/yaam";
          worktree_dir = ".claude/worktrees";
          forge = "github";
          start_adhoc = [
            "claude"
            "-w"
            "{branch}"
            "--bg"
            "{prompt}"
          ];
          resume = [
            "claude"
            "--resume"
            "{session}"
            "--bg"
          ];
          start_here = [
            "claude"
            "--bg"
            "{prompt}"
          ];
          # `c` on an ended session.
          restack_resume = [
            "claude"
            "--resume"
            "{session}"
            "--bg"
            "{prompt}"
          ];
        }
      ];
    };

    # LIS dev containers (`just up`'s set: postgres 9854, gateway postgres 9855,
    # rabbitmq 4949, redis 6136, rustfs, pgAdmin), up from login so that agents
    # in ticket worktrees never find them down. Always composed from the main
    # checkout: only it has docker-compose.override.yml (host ports). Stopped
    # cleanly at logout/shutdown — "Exited 292 years ago" was a killed
    # container, and the gateway DB's lost checkpoint came from such a stop.
    systemd.user.services.lis-services = {
      Unit = {
        Description = "LIS dev containers (docker compose of laboratory-information-system)";
        Wants = [ "podman.socket" ];
        After = [ "podman.socket" ];
      };
      Service = {
        Type = "oneshot";
        RemainAfterExit = true;
        WorkingDirectory = "%h/git/laboratory-information-system";
        # podman compose shells out to podman-compose, which calls podman.
        Environment = "PATH=/run/wrappers/bin:/run/current-system/sw/bin";
        ExecStart = "/run/current-system/sw/bin/podman compose up -d postgres postgres-gateway rabbitmq redis lis-rustfs pgAdmin";
        ExecStop = "/run/current-system/sw/bin/podman compose stop";
        TimeoutStartSec = 600;
        TimeoutStopSec = 120;
      };
      Install.WantedBy = [ "default.target" ];
    };

    # Personal GitLab-workflow Claude skills. fix-* work in any work repo;
    # ticket and the lis-* reference skills (loaded by agents, not typed) are
    # for LIS. Linked file by file (recursive) so ~/.claude/skills
    # (claude.ai-synced skills) stays writable. Plus yaam's own skill (how to
    # work in a yaam worktree), from the installed package so that it always
    # matches the binary; ticket and the lis-* skills build on it.
    home.file = {
      ".claude/skills/yaam" = {
        source = "${yaam}/share/yaam/skills/yaam";
        recursive = true;
      };
    }
    //
      lib.genAttrs'
        [
          "fix-pipeline"
          "fix-mr-comments"
          "ticket"
          "lis-guard-safe-commands"
          "lis-handbook"
          "lis-checks"
          "lis-mr-status"
          "lis-mr-stack"
          "lis-resolve-merge-conflict"
          "lis-scratch-worktree"
          "lis-boot-check"
        ]
        (
          name:
          lib.nameValuePair ".claude/skills/${name}" {
            source = ./claude-skills/${name};
            recursive = true;
          }
        );

    # Every commit on this machine, personal repos included, uses the work address.
    local.git.email = "daniel.mauderer@medicalvalues.de";

    # Keep the 5-min lock but lengthen Noctalia's auto-suspend to 30 min here.
    local.idleSuspendSeconds = 1800;

    # Docked: pin workspaces 1-5 to the left external and 6-10 to the right.
    # Static workspace rules (as on the desktop host) can't work here: the dock
    # renumbers DP-n on every replug and both M27Qs share one EDID serial. So the
    # rules are (re)written at runtime from the left-to-right order kanshi
    # arranged, on every layout change. hl.workspace_rule replaces a rule with
    # the same workspace selector, so re-running is idempotent. Fewer than two
    # externals: rules are left alone, and Hyprland puts workspaces on the
    # remaining outputs.
    wayland.windowManager.hyprland.extraConfig = lib.mkAfter ''
      -- Dual-external workspace pinning (hosts/work-laptop/default.nix)
      local function pin_docked_workspaces()
        local ext = {}
        for _, m in ipairs(hl.get_monitors()) do
          if m.enabled and not m.name:match("^eDP") then ext[#ext + 1] = m end
        end
        if #ext < 2 then return end
        table.sort(ext, function(a, b) return a.x < b.x end)
        for n = 1, 10 do
          local mon = (n <= 5 and ext[1] or ext[2]).name
          hl.workspace_rule({ workspace = tostring(n), monitor = mon, default = (n == 1 or n == 6) })
          local ws = hl.get_workspace(n)
          if ws and ws.monitor and ws.monitor.name ~= mon then
            hl.dispatch(hl.dsp.workspace.move({ workspace = tostring(n), monitor = mon }))
          end
        end
      end
      hl.on("monitor.layout_changed", pin_docked_workspaces)
      pin_docked_workspaces()
    '';

    # Docked-at-desk (dual external) or docked-at-home (internal + HDMI); mkBefore
    # so a docked profile matches before the generic laptop-internal fallback.
    services.kanshi.settings = lib.mkBefore [
      {
        profile = {
          name = "work-laptop-docked-dual";
          outputs = [
            {
              criteria = "eDP-1";
              status = "disable";
            }
            # Match by EDID, not connector: the dock renumbers DP-n on replug.
            # Both M27Qs report the same bogus serial, so left/right follows
            # kanshi's head order (first entry takes the first matching head);
            # the positions below were picked to match the physical desk layout.
            # The globs must differ: kanshi rejects the whole config on a
            # duplicate criteria string within a profile.
            {
              criteria = "GIGA-BYTE TECHNOLOGY CO., LTD. M27Q *";
              position = "2560,0";
            }
            {
              criteria = "GIGA-BYTE TECHNOLOGY CO., LTD. M27Q 0x*";
              position = "0,0";
            }
          ];
        };
      }
      {
        profile = {
          name = "work-laptop-docked-hdmi";
          outputs = [
            {
              criteria = "eDP-1";
              position = "0,0";
            }
            {
              criteria = "HDMI-A-1";
              position = "1920,0";
            }
          ];
        };
      }
    ];
  };
}
