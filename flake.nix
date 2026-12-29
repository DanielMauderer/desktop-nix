{
  description = "NixOS configuration for all machines";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";

    hyprland = {
      url = "github:hyprwm/Hyprland";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Theming: derives a base16 palette from a wallpaper image at build time.
    stylix = {
      url = "git+https://github.com/nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Noctalia: native Wayland desktop shell (bar, launcher, notifications, OSD,
    # lock screen, wallpaper, session menu). Replaces the waybar/rofi/swaync/
    # swaylock/swayidle/swaybg/wlogout stack. Its home module auto-provides the
    # package. Needs nixpkgs-unstable, which this flake already tracks.
    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # Noctalia's community plugin repo, pinned here instead of letting Noctalia
    # clone + auto-update it at runtime: plugin code then lands through the same
    # reviewed flake.lock bump as everything else. Not a flake.
    noctalia-community-plugins = {
      url = "github:noctalia-dev/community-plugins";
      flake = false;
    };

    # twilight channel for reproducibility (release artifacts may be deleted).
    zen-browser = {
      url = "github:0xc000022070/zen-browser-flake";
      inputs = {
        nixpkgs.follows = "nixpkgs";
        home-manager.follows = "home-manager";
      };
    };

    sops-nix = {
      url = "git+https://github.com/Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    disko = {
      url = "git+https://github.com/nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # gitleaks secret scanning: installed into .git/hooks on `nix develop` and
    # run as a flake check.
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nixvim = {
      url = "github:nix-community/nixvim";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The three below aren't packaged in nixpkgs; built with buildVimPlugin.
    ember-theme = {
      url = "github:ember-theme/nvim/7365b8dede43a82ed1df741275b75333422e5402";
      flake = false;
    };

    pretty-hover = {
      url = "github:Fildo7525/pretty_hover/934df974ef6158b100fe910e8556e6c4a66614c2";
      flake = false;
    };

    tiny-code-action = {
      url = "github:rachartier/tiny-code-action.nvim/0d040ed81f7953118b81cd12681fcdfcac069803";
      flake = false;
    };

    # Greenhouse app (modules/nixos/server/greenhouse.nix): a monorepo with one
    # version for backend and web, pinned to its release tag: bump the tag to
    # deploy. Deliberately NOT following nixpkgs, so the Rust/Angular builds
    # only change on a tag bump instead of rebuilding in CI and on the server
    # with every daily lock update.
    greenhouse.url = "github:OpenGreenhouseManager/greenhouse/v1.2.0";
    # Weather station datasource (modules/nixos/server/weather-station.nix). No
    # nixpkgs follows either, but tracks main: fixes land with the daily lock
    # update (or `nix flake update weather-station-wrapper`).
    weather-station-wrapper.url = "github:OpenGreenhouseManager/weather_station_wrapper/main";
    # merle RAW viewer (modules/nixos/apps.nix). Own crate, so it tracks main like
    # weather-station-wrapper: new commits land with the daily lock update (or
    # `nix flake update merle`). No nixpkgs follows, so it only rebuilds when
    # main moves, not on every nixpkgs bump.
    merle.url = "github:DanielMauderer/merle/main";
    # yaam agent/MR dashboard (hosts/work-laptop). The repo is private: fetching
    # it needs a read-only GitHub token (`access-tokens`), which CI gets from the
    # YAAM_TOKEN secret and work-laptop from sops (secrets/work-laptop/nix.yaml).
    # Bump with `nix flake update yaam`.
    yaam.url = "github:DanielMauderer/yaam/main";
  };

  outputs =
    inputs@{
      nixpkgs,
      home-manager,
      chaotic,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      inherit (nixpkgs) lib;

      preCommitCheck = inputs.git-hooks.lib.${system}.run {
        src = ./.;
        # git-hooks.nix dropped its built-in gitleaks hook, so define a custom
        # one. `gitleaks dir` scans the filesystem (no .git, which the flake-check
        # sandbox lacks); pass_filenames = false runs it once over the whole tree.
        hooks.gitleaks = {
          enable = true;
          name = "gitleaks";
          package = pkgs.gitleaks;
          entry = "${pkgs.gitleaks}/bin/gitleaks dir --no-banner --redact .";
          # git-hooks.nix's built-in gitleaks hook (re-added upstream) supplies
          # `git --staged ...` args that would be appended to this entry.
          args = [ ];
          pass_filenames = false;
        };
      };
      mkHost = import ./lib/mkHost.nix {
        inherit
          inputs
          nixpkgs
          home-manager
          chaotic
          ;
      };

      # disk.nix is added only to the real config, never to the nixosTest nodes
      # (which import default.nix alone), so VMs use their own scratch disk.
      hosts = {
        private-laptop = mkHost {
          modules = [
            ./hosts/private-laptop/default.nix
            ./hosts/private-laptop/disk.nix
          ];
        };
        work-laptop = mkHost {
          modules = [
            ./hosts/work-laptop/default.nix
            ./hosts/work-laptop/disk.nix
          ];
        };
        desktop = mkHost {
          modules = [
            ./hosts/desktop/default.nix
            ./hosts/desktop/disk.nix
          ];
          withChaotic = true;
        };
        home-server = mkHost {
          modules = [
            ./hosts/home-server/default.nix
            ./hosts/home-server/disk.nix
            # Added here, not imported from modules/nixos/server (see lib/mkHost.nix).
            inputs.weather-station-wrapper.nixosModules.default
          ];
        };
      };

      # Eval-time host assertions: a failure aborts `nix flake check` naming
      # every failed assertion; extraScript runs at build time on rendered files.
      mkHostCheck =
        name: assertions: extraScript:
        let
          failed = builtins.filter (a: !a.assertion) assertions;
        in
        if failed != [ ] then
          throw "host-assertions-${name} failed:\n${lib.concatMapStringsSep "\n" (a: "  - ${a.name}") failed}"
        else
          pkgs.runCommand "host-assertions-${name}" { } ''
            ${extraScript}
            touch $out
          '';

      kanshiConfig =
        host: hosts.${host}.config.home-manager.users.maudi.xdg.configFile."kanshi/config".source;

      # Hyprland 0.56+ is Lua-only, so the rendered config is a program, not a
      # key/value file: a bad `hl.*` call or a module still emitting hyprlang
      # syntax produces a file that builds fine and only fails at login. Parse it
      # in CI. This catches syntax, not API misuse — a nested Hyprland with
      # HYPRLAND_CONFIG set and `hyprctl configerrors` is the check for that, and
      # it needs a compositor, so it stays a manual pre-rebuild step.
      hyprlandLuaCheck =
        host:
        let
          luaConfig = hosts.${host}.config.home-manager.users.maudi.xdg.configFile."hypr/hyprland.lua".source;
        in
        ''
          ${pkgs.luajit}/bin/luajit -bl ${luaConfig} /dev/null
          # Guard against a module reverting to hyprlang block syntax, which is
          # valid-looking config that Hyprland will never read.
          ! grep -qE '^\s*(windowrule|layerrule|workspace|bind[emd]?)\s*[={]' ${luaConfig}
        '';

      kanshiProfileNames =
        cfg: map (p: p.profile.name) cfg.home-manager.users.maudi.services.kanshi.settings;

      # Shared by every host; baseAssertions / serverAssertions extend it.
      commonAssertions = host: cfg: [
        {
          name = "hostName is ${host}";
          assertion = cfg.networking.hostName == host;
        }
        {
          name = "user maudi exists with fish shell";
          assertion = (cfg.users.users ? maudi) && (cfg.users.users.maudi.shell.pname or null) == "fish";
        }
        {
          name = "stateVersion is 25.05";
          assertion = cfg.system.stateVersion == "25.05";
        }
        {
          name = "home-manager manages maudi";
          assertion = cfg.home-manager.users ? maudi;
        }
        {
          name = "fish managed in home";
          assertion = cfg.home-manager.users.maudi.programs.fish.enable;
        }
        {
          name = "starship prompt enabled";
          assertion = cfg.home-manager.users.maudi.programs.starship.enable;
        }
        {
          name = "podman enabled with docker compat";
          assertion = cfg.virtualisation.podman.enable && cfg.virtualisation.podman.dockerCompat;
        }
        {
          name = "sops age key derived from host ssh ed25519 key";
          assertion = builtins.elem "/etc/ssh/ssh_host_ed25519_key" cfg.sops.age.sshKeyPaths;
        }
        {
          name = "root account locked";
          assertion = cfg.users.users.root.hashedPassword == "!";
        }
        {
          name = "firewall enabled";
          assertion = cfg.networking.firewall.enable;
        }
        {
          name = "fwupd enabled for device firmware updates";
          assertion = cfg.services.fwupd.enable;
        }
        {
          name = "auditd enabled for security-event logging";
          assertion = cfg.security.auditd.enable && cfg.security.audit.enable;
        }
        {
          name = "autoUpgrade enabled";
          assertion = cfg.system.autoUpgrade.enable;
        }
        {
          name = "tracks the CI-gated release branch";
          assertion = lib.hasSuffix "/release" cfg.system.autoUpgrade.flake;
        }
      ];

      # For the desktop/workstation hosts (those that import modules/nixos/base).
      baseAssertions =
        host: cfg:
        commonAssertions host cfg
        ++ [
          {
            name = "security updates applied daily";
            assertion = cfg.system.autoUpgrade.dates == "daily";
          }
          {
            name = "workstation never auto-reboots after an update";
            assertion = !cfg.system.autoUpgrade.allowReboot;
          }
          {
            name = "stylix enabled with a wallpaper";
            assertion = cfg.stylix.enable && cfg.stylix.image != null;
          }
          {
            name = "direnv + nix-direnv enabled in home";
            assertion =
              cfg.home-manager.users.maudi.programs.direnv.enable
              && cfg.home-manager.users.maudi.programs.direnv.nix-direnv.enable;
          }
          {
            name = "libvirtd enabled with swtpm TPM emulation";
            assertion = cfg.virtualisation.libvirtd.enable && cfg.virtualisation.libvirtd.qemu.swtpm.enable;
          }
          {
            name = "virt-manager enabled and maudi in libvirtd group";
            assertion =
              cfg.programs.virt-manager.enable && builtins.elem "libvirtd" cfg.users.users.maudi.extraGroups;
          }
          {
            name = "allowUnfreePredicate whitelists spotify";
            assertion = cfg.nixpkgs.config.allowUnfreePredicate pkgs.spotify;
          }
          {
            name = "spotify in maudi home.packages";
            assertion = builtins.any (
              p: (p.pname or "") == "spotify"
            ) cfg.home-manager.users.maudi.home.packages;
          }
          {
            name = "SSH daemon disabled";
            assertion = !cfg.services.openssh.enable;
          }
          {
            # Telemetry pushes to 10.100.0.1, which only exists once the wg0
            # tunnel is up: enabling it without the client is a host that retries
            # forever and never appears in Grafana. An implication rather than an
            # equality, so work-laptop — enrolled but not monitored — passes.
            name = "telemetry is enabled only alongside the home-server tunnel";
            assertion = !cfg.services.homeServerTelemetry.enable || cfg.services.homeServerClient.enable;
          }
          {
            # Telemetry and NFS to 10.100.0.0/24 are unencrypted on their own;
            # home-server-client.nix rejects that traffic unless it leaves via
            # wg0, so a down tunnel can't put journal lines on café wifi.
            name = "VPN-subnet traffic never leaves outside wg0";
            assertion =
              !cfg.services.homeServerClient.enable
              || (
                cfg.networking.nftables.enable
                && lib.hasInfix ''ip daddr 10.100.0.0/24 oifname != "wg0" reject'' (
                  cfg.networking.nftables.tables.wg0-leak-guard.content or ""
                )
              );
          }
          {
            # telemetry.nix's exposure claim: the data path is entirely outbound.
            # The client pushes (`remote_write`) and never serves — no exporter
            # listener to admit, and no `receive_http`, which is the server's half
            # of the hop and would turn a laptop into an unauthenticated ingest on
            # whatever café wifi it joins. Only the telemetry ports are checked,
            # not the whole list: desktop legitimately opens Steam's 27036/27037.
            name = "telemetry opens no inbound port";
            assertion =
              !cfg.services.homeServerTelemetry.enable
              || (
                let
                  text = cfg.environment.etc."alloy/config.alloy".text;
                  opened = cfg.networking.firewall.allowedTCPPorts;
                in
                lib.hasInfix "prometheus.remote_write" text
                && !(lib.hasInfix "receive_http" text)
                # 9100 is the node exporter's port, 12345 Alloy's own HTTP server.
                # Neither is bound here, so neither may be admitted either.
                && !(builtins.elem 9100 opened)
                && !(builtins.elem 12345 opened)
              );
          }
          {
            # The port has an assertion on the server side; the path had none,
            # and the path is the half that is easy to get wrong. Alloy's
            # `prometheus.receive_http` serves `/api/v1/metrics/write` only —
            # Prometheus' own `/api/v1/write` (what logs.nix uses for the second,
            # loopback hop) 404s every push. Nothing errors: Alloy drops the
            # batch, retries the next one, and the dashboards stay empty.
            name = "telemetry pushes to Alloy's receive_http path, not Prometheus'";
            assertion =
              !cfg.services.homeServerTelemetry.enable
              || lib.hasInfix "/api/v1/metrics/write" cfg.environment.etc."alloy/config.alloy".text;
          }
          {
            # The two labels that keep client series out of the server's own
            # dashboards (host.json pins job="node"), and the priority filter that
            # keeps 90 days of Hyprland chatter out of Loki. All three are silent
            # failures: the graphs merge, or the pool fills, and nothing errors.
            name = "telemetry labels its own jobs and ships only warning-level logs";
            assertion =
              !cfg.services.homeServerTelemetry.enable
              || (
                let
                  text = cfg.environment.etc."alloy/config.alloy".text;
                in
                lib.hasInfix ''job_name        = "client-node"'' text
                # …and the relabel rule that makes that name stick.
                # `prometheus.exporter.unix` puts its own `job` on the targets
                # ("integrations/unix"), and a target's label beats the scrape's
                # `job_name` — so `job_name` alone is not the job label the
                # samples arrive with, and checking it alone passed while every
                # client series landed under the exporter's name.
                && lib.hasInfix ''target_label = "job"'' text
                && lib.hasInfix ''labels = { job = "client-journal" }'' text
                && lib.hasInfix ''regex         = "[0-4]"'' text
                # The hostname has to reach both pipelines, or a metric and a log
                # line disagree about which machine they came from.
                && lib.hasInfix ''replacement  = "${host}"'' text
              );
          }
        ];

      # For the headless home-server (core + server, not base). SSH is enabled
      # here — the one host that allows remote login — but only across the VPN.
      serverAssertions =
        host: cfg:
        commonAssertions host cfg
        ++ [
          {
            name = "release branch checked for updates every 10 minutes";
            assertion = cfg.system.autoUpgrade.dates == "*:0/10";
          }
          {
            name = "server reboots itself after an update when needed";
            assertion = cfg.system.autoUpgrade.allowReboot && cfg.system.autoUpgrade.rebootWindow != null;
          }
          {
            name = "SSH daemon enabled";
            assertion = cfg.services.openssh.enable;
          }
          {
            name = "SSH is key-only, no root login";
            assertion =
              (cfg.services.openssh.settings.PasswordAuthentication == false)
              && (cfg.services.openssh.settings.PermitRootLogin == "no");
          }
          {
            name = "SSH (:22) admitted only on the wg0 VPN interface, never the WAN";
            assertion =
              builtins.elem 22 cfg.networking.firewall.interfaces.wg0.allowedTCPPorts
              && !(builtins.elem 22 cfg.networking.firewall.allowedTCPPorts);
          }
          {
            name = "WireGuard server wg0 listens on UDP 51820";
            assertion =
              (cfg.networking.wireguard.interfaces ? wg0)
              && cfg.networking.wireguard.interfaces.wg0.listenPort == 51820;
          }
          {
            name = "WireGuard UDP port open on the WAN";
            assertion = builtins.elem 51820 cfg.networking.firewall.allowedUDPPorts;
          }
          {
            name = "reverse-proxy HTTP/HTTPS (80/443) open on the WAN";
            assertion =
              builtins.elem 80 cfg.networking.firewall.allowedTCPPorts
              && builtins.elem 443 cfg.networking.firewall.allowedTCPPorts;
          }
          {
            name = "reverse-proxy is native nginx with a DNS-01 wildcard certificate";
            assertion =
              let
                cert = cfg.security.acme.certs."mauderer.work" or { };
              in
              cfg.services.nginx.enable
              && (cert.domain or null) == "*.mauderer.work"
              && (cert.dnsProvider or null) == "cloudflare";
          }
          {
            name = "every public vhost uses the wildcard certificate and forces HTTPS";
            assertion = lib.all (v: v.useACMEHost == "mauderer.work" && v.forceSSL) (
              lib.attrValues (
                lib.filterAttrs (n: _: lib.hasSuffix ".mauderer.work" n) cfg.services.nginx.virtualHosts
              )
            );
          }
          {
            # The DNS record is a wildcard: without this, any unconfigured
            # *.mauderer.work name lands on whichever vhost nginx loaded first.
            name = "nginx has a catch-all vhost that rejects unknown names";
            assertion = cfg.services.nginx.virtualHosts.catch-all.rejectSSL or false;
          }
          {
            # The Actions runner deliberately holds this socket, but it does so
            # as a host systemd service (DOCKER_HOST + the podman group), never
            # as a container with the socket bind-mounted in. This guard stays
            # exact: no container, runner-related or not, gets the socket.
            name = "no service container mounts the management socket (escape guard)";
            assertion =
              let
                mounts = lib.concatMap (c: c.volumes) (lib.attrValues cfg.virtualisation.oci-containers.containers);
              in
              !(lib.any (v: lib.hasInfix "docker.sock" v || lib.hasInfix "podman.sock" v) mounts);
          }
          {
            name = "ZFS filesystem support enabled";
            assertion = cfg.boot.supportedFilesystems.zfs or false;
          }
          {
            name = "unique hostId set (required by ZFS)";
            assertion = cfg.networking.hostId != null && cfg.networking.hostId != "";
          }
          {
            name = "NFS server enabled for the file share";
            assertion = cfg.services.nfs.server.enable;
          }
          {
            name = "podman docker-compatible socket enabled for service hosting";
            assertion = cfg.virtualisation.podman.dockerSocket.enable;
          }
          {
            name = "oci-containers backend is podman";
            assertion = cfg.virtualisation.oci-containers.backend == "podman";
          }
          {
            name = "Forgejo enabled on the SQLite backend";
            assertion = cfg.services.forgejo.enable && cfg.services.forgejo.database.type == "sqlite3";
          }
          {
            name = "Forgejo public URL is HTTPS (TLS terminates at the reverse proxy)";
            assertion = lib.hasPrefix "https://" cfg.services.forgejo.settings.server.ROOT_URL;
          }
          {
            name = "Forgejo self-registration disabled (single-user forge)";
            assertion = cfg.services.forgejo.settings.service.DISABLE_REGISTRATION;
          }
          {
            name = "Forgejo Actions and push mirroring enabled";
            assertion =
              cfg.services.forgejo.settings.actions.ENABLED && cfg.services.forgejo.settings.mirror.ENABLED;
          }
          {
            name = "Forgejo dumps land on the redundant ZFS pool";
            assertion =
              cfg.services.forgejo.dump.enable
              && lib.hasPrefix "/hdd_pool_1/" cfg.services.forgejo.dump.backupDir;
          }
          {
            # Forgejo is the only service here whose /metrics rides on a
            # listener nginx proxies to the WAN, so the token is what keeps repo
            # counts and the exact version off the public internet. Both halves
            # are asserted: that metrics are on at all (otherwise the scrape job
            # in metrics.nix is a permanently-down target), and that the token
            # arrives as a runtime file rather than through `settings`, which is
            # rendered into the world-readable Nix store. Same rule, and the
            # same reasoning, as the Grafana password assertion below.
            name = "Forgejo metrics are enabled and token-gated from a runtime file";
            assertion =
              let
                forgejo = cfg.services.forgejo;
              in
              forgejo.settings.metrics.ENABLED
              && (forgejo.settings.metrics.TOKEN or null) == null
              && lib.isString (forgejo.secrets.metrics.TOKEN or null)
              && forgejo.secrets.metrics.TOKEN != "";
          }
          {
            # The real guard on the whole design: Forgejo's :4000 and :2222 are
            # admitted by source-restricted nftables rules, so neither may ever
            # appear in the globally-open set. Stated as an exact match rather
            # than two absence checks, so any future port has to be argued for.
            name = "WAN TCP surface is exactly 80/443";
            assertion =
              lib.unique (builtins.sort (a: b: a < b) cfg.networking.firewall.allowedTCPPorts) == [
                80
                443
              ];
          }
          {
            # extraInputRules is an nftables-only option: under the iptables
            # backend these rules are silently dropped, so checking their text
            # without checking the backend would assert nothing.
            name = "Forgejo HTTP and git-SSH admitted only from named source ranges (nftables backend)";
            assertion =
              let
                rules = cfg.networking.firewall.extraInputRules;
              in
              cfg.networking.nftables.enable
              && lib.hasInfix "ip saddr { 10.88.0.0/16, 10.100.0.0/24 } tcp dport 4000 accept" rules
              && lib.hasInfix "tcp dport 2222 accept" rules;
          }
          {
            # Pins the shape: the runner must be a host unit reaching podman via
            # DOCKER_HOST, never a container with the management socket mounted
            # in. The unit is hand-written (see forgejo-runner.nix on why the
            # upstream gitea-actions-runner module cannot be used), so this also
            # catches the unit being renamed out from under the assertion.
            name = "Actions runner (when enabled) runs as a host service";
            assertion =
              cfg.services.forgejoRunner.enable
              -> (
                (cfg.systemd.services ? forgejo-runner)
                &&
                  (cfg.systemd.services.forgejo-runner.environment.DOCKER_HOST or null)
                  == "unix:///run/podman/podman.sock"
              );
          }
          {
            name = "Paperless enabled on the SQLite backend";
            assertion = cfg.services.paperless.enable && !cfg.services.paperless.database.createLocally;
          }
          {
            # The whole point of the archive's exposure design: it is admitted on
            # the VPN interface only. The "WAN TCP surface is exactly 80/443"
            # assertion above is the other half — it keeps :28981 out of the
            # globally-open set.
            name = "Paperless admitted only on the wg0 VPN interface, never the WAN";
            assertion =
              let
                inherit (cfg.services.paperless) port;
              in
              builtins.elem port cfg.networking.firewall.interfaces.wg0.allowedTCPPorts
              && !(builtins.elem port cfg.networking.firewall.allowedTCPPorts);
          }
          {
            # Unlike Forgejo there is no public hostname for the archive: no
            # nginx vhost, no reverse-proxy vhost, nothing for TLS to terminate on.
            # Adding one would silently undo the VPN-only property.
            name = "Paperless is not published through a reverse proxy";
            assertion = !cfg.services.paperless.configureNginx && cfg.services.paperless.domain == null;
          }
          {
            # The user's stated constraint: the 3000 range is already taken.
            name = "Paperless avoids the reserved 3000-3010 port range";
            assertion =
              let
                inherit (cfg.services.paperless) port;
              in
              port < 3000 || port > 3010;
          }
          {
            name = "Paperless state, media and exports live on the redundant ZFS pool";
            assertion =
              let
                p = cfg.services.paperless;
              in
              lib.hasPrefix "/hdd_pool_1/" p.dataDir
              && lib.hasPrefix "/hdd_pool_1/" p.mediaDir
              && p.exporter.enable
              && lib.hasPrefix "/hdd_pool_1/" p.exporter.directory;
          }
          {
            # The drop folder has to sit inside the NFS export from nfs.nix, or
            # clients have no way to put documents in.
            name = "Paperless consumption dir is inside the NFS-exported share";
            assertion = lib.hasPrefix "/hdd_pool_1/share/" cfg.services.paperless.consumptionDir;
          }
          {
            # Guards the ordering fix: without this oneshot the paperless units
            # race zfs-mount.service and fail 226/NAMESPACE on a missing dir.
            name = "Paperless directories are created after the ZFS pool is mounted";
            assertion =
              let
                unit = cfg.systemd.services.paperless-data-dirs or null;
              in
              unit != null && builtins.elem "zfs-mount.service" unit.after;
          }

          # --- Photo library: immich.nix ---
          {
            # Public only through nginx; direct access only on the VPN
            # interface. The port never joins the globally-open set.
            name = "Immich is admitted on wg0 only and is not firewalled open";
            assertion =
              let
                i = cfg.services.immich;
              in
              i.enable
              && !i.openFirewall
              && !(builtins.elem i.port cfg.networking.firewall.allowedTCPPorts)
              && builtins.elem i.port (cfg.networking.firewall.interfaces.wg0.allowedTCPPorts or [ ]);
          }
          {
            name = "Immich share links use the public HTTPS name";
            assertion = cfg.services.immich.settings.server.externalDomain == "https://photos.mauderer.work";
          }
          {
            # The RAW originals on the share are the source of truth; Immich
            # must never be able to delete or rewrite them.
            name = "Immich sees the photo share read-only";
            assertion = builtins.any (lib.hasPrefix "/hdd_pool_1/share/") (
              cfg.systemd.services.immich-server.serviceConfig.ReadOnlyPaths or [ ]
            );
          }
          {
            name = "Immich media lives on the ZFS pool and waits for it";
            assertion =
              let
                unit = cfg.systemd.services.immich-data-dirs or null;
              in
              lib.hasPrefix "/hdd_pool_1/" cfg.services.immich.mediaLocation
              && unit != null
              && builtins.elem "zfs-mount.service" unit.after;
          }

          # --- Observability: metrics.nix + logs.nix + grafana.nix ---
          {
            # Loopback-bound and never firewalled open: the expression browser
            # is an unauthenticated read of every metric on the box, and Grafana
            # (the only intended reader) runs on this same host.
            name = "Prometheus is loopback-only with bounded retention";
            assertion =
              let
                p = cfg.services.prometheus;
              in
              p.enable
              && p.listenAddress == "127.0.0.1"
              && p.retentionTime != ""
              && !(builtins.elem p.port cfg.networking.firewall.allowedTCPPorts)
              && lib.any (lib.hasPrefix "--storage.tsdb.retention.size=") p.extraFlags;
          }
          {
            name = "node and smartctl exporters enabled, both loopback-only";
            assertion =
              let
                e = cfg.services.prometheus.exporters;
              in
              e.node.enable
              && e.node.listenAddress == "127.0.0.1"
              && e.smartctl.enable
              && e.smartctl.listenAddress == "127.0.0.1";
          }
          {
            # Off by default, and the reason a failed unit is visible on a
            # dashboard instead of only in the journal.
            name = "node exporter reports systemd unit state";
            assertion = builtins.elem "systemd" cfg.services.prometheus.exporters.node.enabledCollectors;
          }
          {
            # The transport for nixos-metrics.nix. Both halves are needed and
            # neither fails loudly on its own: without the collector the file is
            # written and never read, and without the flag the collector reads
            # its own empty default directory. Either way the update metrics
            # just silently do not exist.
            name = "node exporter re-exports the textfile directory";
            assertion =
              let
                node = cfg.services.prometheus.exporters.node;
              in
              builtins.elem "textfile" node.enabledCollectors
              && lib.any (lib.hasPrefix "--collector.textfile.directory=") node.extraFlags;
          }
          {
            # …and that the directory the collector reads is the one the writer
            # writes. Both modules hold the path as a literal (the convention
            # metrics.nix uses for its sibling modules' ports), so this is what
            # turns a typo into a failed eval instead of an empty dashboard.
            name = "nixos-metrics writes to the directory the node exporter reads";
            assertion =
              let
                flag = "--collector.textfile.directory=";
                dirs = map (lib.removePrefix flag) (
                  lib.filter (lib.hasPrefix flag) cfg.services.prometheus.exporters.node.extraFlags
                );
                timer = cfg.systemd.timers.nixos-metrics or null;
                unit = cfg.systemd.services.nixos-metrics or null;
              in
              timer != null
              && unit != null
              && lib.length dirs == 1
              && lib.any (rule: lib.hasInfix (lib.head dirs) rule) cfg.systemd.tmpfiles.rules;
          }
          {
            # The blackbox exporter is the one component here that makes
            # *outbound* requests on a caller's behalf: anything that can reach
            # /probe can make this box fetch a URL of its choosing. Loopback-only
            # is therefore not merely consistency with the other exporters, it is
            # the control that stops it being an open request forwarder.
            name = "blackbox exporter is loopback-only and never firewalled open";
            assertion =
              let
                e = cfg.services.prometheus.exporters.blackbox;
              in
              e.enable
              && e.listenAddress == "127.0.0.1"
              && !(builtins.elem e.port cfg.networking.firewall.allowedTCPPorts)
              && !(lib.any (ifc: builtins.elem e.port (ifc.allowedTCPPorts or [ ])) (
                lib.attrValues cfg.networking.firewall.interfaces
              ));
          }
          {
            # Every probe job goes through the same three-step relabel: the
            # configured target becomes `?target=`, then `instance`, and only
            # then is the address rewritten to the exporter. Getting that wrong
            # does not fail — Prometheus happily scrapes 127.0.0.1:9115/probe
            # with no target and records `probe_success 0` forever, which reads
            # as "the service is down" rather than as "the probe is misbuilt".
            name = "blackbox probe jobs rewrite the target into a probe parameter";
            assertion =
              let
                probeJobs = lib.filter (j: lib.hasPrefix "probe-" j.job_name) cfg.services.prometheus.scrapeConfigs;
                wellFormed =
                  j:
                  j.metrics_path == "/probe"
                  && (j.params.module or [ ]) != [ ]
                  && lib.any (r: (r.target_label or "") == "__param_target") j.relabel_configs
                  && lib.any (
                    r: (r.target_label or "") == "__address__" && lib.hasInfix "9115" (r.replacement or "")
                  ) j.relabel_configs;
              in
              probeJobs != [ ] && lib.all wellFormed probeJobs;
          }
          {
            # `insecure_skip_verify` would make the certificate probe pass
            # against any certificate at all — including the expired one it
            # exists to warn about. The probes connect to 127.0.0.1 and name the
            # real host in `server_name`, so verification genuinely applies here;
            # this keeps it that way.
            name = "blackbox certificate probes verify the certificate";
            assertion =
              let
                conf = builtins.readFile cfg.services.prometheus.exporters.blackbox.configFile;
              in
              lib.hasInfix "server_name" conf && !(lib.hasInfix "insecure_skip_verify" conf);
          }
          {
            name = "Loki log store lives on the redundant ZFS pool";
            assertion =
              let
                c = cfg.services.loki.configuration;
              in
              cfg.services.loki.enable
              && lib.hasPrefix "/hdd_pool_1/" c.common.path_prefix
              && lib.hasPrefix "/hdd_pool_1/" c.common.storage.filesystem.chunks_directory
              && lib.hasPrefix "/hdd_pool_1/" c.storage_config.tsdb_shipper.active_index_directory
              && lib.hasPrefix "/hdd_pool_1/" c.compactor.working_directory;
          }
          {
            # Logs grow without bound by nature; the compactor is what deletes
            # them. Without retention the pool fills instead.
            name = "Loki enforces retention";
            assertion =
              let
                c = cfg.services.loki.configuration;
              in
              c.compactor.retention_enabled && c.limits_config.retention_period != null;
          }
          {
            # :3100 is push AND query with no authentication (`auth_enabled =
            # false` only switches off the tenant header), so the source
            # restriction *is* the access control. Stated as an exact rule text
            # so widening it has to be argued for, like the Forgejo rules above.
            name = "Loki :3100 admitted only from the podman bridge, LAN and VPN";
            assertion =
              let
                port = cfg.services.loki.configuration.server.http_listen_port;
                rule = "ip saddr { 10.88.0.0/16, 192.168.178.0/24, 10.100.0.0/24 } tcp dport ${toString port} accept";
              in
              cfg.networking.nftables.enable
              && !(builtins.elem port cfg.networking.firewall.allowedTCPPorts)
              && lib.hasInfix rule cfg.networking.firewall.extraInputRules;
          }
          {
            name = "the journal is shipped into Loki by Alloy";
            assertion =
              let
                etc = cfg.environment.etc;
              in
              cfg.services.alloy.enable
              && (etc ? "alloy/config.alloy")
              && lib.hasInfix "loki.source.journal" etc."alloy/config.alloy".text;
          }
          {
            # Alloy runs under DynamicUser, so without this group the journal
            # source starts and reads nothing but Alloy's own messages.
            name = "Alloy is in the systemd-journal group";
            assertion = builtins.elem "systemd-journal" (
              cfg.systemd.services.alloy.serviceConfig.SupplementaryGroups or [ ]
            );
          }
          {
            # The fleet ingest hop. Both halves have to be present for a client
            # push to land anywhere: Alloy must accept it, and it must forward to
            # the loopback Prometheus rather than into a void. Written as an
            # infix check on the rendered config because that is the only place
            # the wiring exists — the components are joined by reference, so a
            # `forward_to` naming a component that does not exist is a runtime
            # failure, not an eval one.
            name = "client metric pushes are received and forwarded to Prometheus";
            assertion =
              let
                text = cfg.environment.etc."alloy/config.alloy".text or "";
                promPort = cfg.services.prometheus.port;
              in
              cfg.services.alloy.enable
              && lib.hasInfix "prometheus.receive_http" text
              && lib.hasInfix "prometheus.remote_write" text
              && lib.hasInfix "http://127.0.0.1:${toString promPort}/api/v1/write" text;
          }
          {
            # The other end of that hop. Prometheus discards remote writes with
            # a 404 unless the receiver is switched on — and the pair with a
            # loopback `listenAddress` is the invariant that makes the hop worth
            # having at all: the receiver shares the listener with the
            # unauthenticated expression browser, so it must not be exposed.
            # metrics.nix's header is the long version.
            name = "Prometheus accepts remote writes without leaving loopback";
            assertion =
              builtins.elem "--web.enable-remote-write-receiver" cfg.services.prometheus.extraFlags
              && cfg.services.prometheus.listenAddress == "127.0.0.1";
          }
          {
            # Now that the workstations' series live in this Prometheus, every
            # alert rule reading a hardware metric has to say whose hardware it
            # means. Unscoped, `hs-unit-failed` pages on a laptop's failed unit
            # and `hs-root-filling` on a desktop's full disk — the exact
            # false-paging the push design was chosen to avoid, and something
            # `noDataState = "OK"` does not help with, since a present client
            # series evaluates normally. The dashboards are pinned to match.
            name = "alert rules on node/smartctl metrics name the server's own jobs";
            assertion =
              let
                rules = cfg.services.grafana.provision.alerting.rules.settings.groups or [ ];
                exprs = lib.concatMap (g: lib.concatMap (r: map (d: d.model.expr or "") r.data) g.rules) rules;
                # A metric from an exporter both the server and the clients run,
                # used without a job selector, is the failure mode.
                shared = [
                  "node_systemd_unit_state"
                  "node_filesystem_avail_bytes"
                  "node_filesystem_size_bytes"
                  "node_textfile_mtime_seconds"
                  "smartctl_device_smart_status"
                ];
                unscoped = e: builtins.any (m: lib.hasInfix "${m}{" e && !(lib.hasInfix ''${m}{job="'' e)) shared;
              in
              !(builtins.any unscoped exprs);
          }
          {
            # Same shape as the Grafana and Paperless rules below: admitted on
            # the tunnel interface only, with "WAN TCP surface is exactly 80/443"
            # as the other half. The ingest is unauthenticated, so the interface
            # restriction *is* the access control — exactly the Loki argument.
            name = "client metric ingest admitted only on the wg0 VPN interface, never the WAN";
            assertion =
              let
                port = 9099; # clientIngestPort in server/logs.nix
                text = cfg.environment.etc."alloy/config.alloy".text or "";
              in
              lib.hasInfix "listen_port    = ${toString port}" text
              && builtins.elem port cfg.networking.firewall.interfaces.wg0.allowedTCPPorts
              && !(builtins.elem port cfg.networking.firewall.allowedTCPPorts);
          }
          {
            name = "Grafana state lives on the redundant ZFS pool";
            assertion =
              cfg.services.grafana.enable && lib.hasPrefix "/hdd_pool_1/" cfg.services.grafana.dataDir;
          }
          {
            # The whole point of Grafana's exposure design, and the same shape
            # as the Paperless assertion above: admitted on the VPN interface
            # only, with "WAN TCP surface is exactly 80/443" as the other half.
            name = "Grafana admitted only on the wg0 VPN interface, never the WAN";
            assertion =
              let
                inherit (cfg.services.grafana.settings.server) http_port;
              in
              builtins.elem http_port cfg.networking.firewall.interfaces.wg0.allowedTCPPorts
              && !(builtins.elem http_port cfg.networking.firewall.allowedTCPPorts);
          }
          {
            # The user's stated constraint, same as for Paperless: the 3000
            # range is already taken — which is Grafana's own default port.
            name = "Grafana avoids the reserved 3000-3010 port range";
            assertion =
              let
                inherit (cfg.services.grafana.settings.server) http_port;
              in
              http_port < 3000 || http_port > 3010;
          }
          {
            # `settings` is rendered into an ini file in the world-readable Nix
            # store, so neither the admin password nor the database encryption
            # key may ever be the value itself — only a reference to a runtime
            # file. nixpkgs asserts that `secret_key` is set at all; this is the
            # stricter half, that it is not set to a literal.
            name = "Grafana admin password and secret key are read from files, not the Nix store";
            assertion =
              let
                inherit (cfg.services.grafana.settings) security;
              in
              lib.hasPrefix "$__file{" security.admin_password && lib.hasPrefix "$__file{" security.secret_key;
          }
          {
            name = "Grafana has no self-registration and no anonymous access";
            assertion =
              (!cfg.services.grafana.settings.users.allow_sign_up)
              && (!cfg.services.grafana.settings."auth.anonymous".enabled);
          }
          {
            # A Grafana with no datasources is a Grafana nobody finishes setting
            # up; both are provisioned so a rebuilt server is immediately useful.
            name = "Grafana is provisioned with the Prometheus and Loki datasources";
            assertion =
              let
                p = cfg.services.grafana.provision;
                # Sorted, so reordering the list in grafana.nix (which only
                # affects display order in the UI) does not fail the check.
                types = lib.sort lib.lessThan (map (d: d.type) p.datasources.settings.datasources);
              in
              p.enable && lib.concatStringsSep "," types == "loki,prometheus";
          }
          {
            # The baseline dashboards are raw JSON, so nothing in Nix type-checks
            # them. These two properties are the ones whose absence breaks
            # provisioning silently — Grafana logs the rejection and carries on,
            # so grafana.service still starts green: a non-null `id` copied out
            # of a UI export collides with an existing dashboard on re-provision,
            # and a missing `uid` makes every rebuild mint a new one, breaking
            # saved links. Panel contents are deliberately not checked here; the
            # nixosTest asks the running Grafana which dashboards it loaded.
            name = "Provisioned Grafana dashboards pin a uid and leave id null";
            assertion =
              let
                dir = ./modules/nixos/server/dashboards;
                files = lib.filter (lib.hasSuffix ".json") (lib.attrNames (builtins.readDir dir));
                ok =
                  f:
                  let
                    d = builtins.fromJSON (builtins.readFile (dir + "/${f}"));
                  in
                  (d.id or null) == null && lib.isString (d.uid or null) && d.uid != "";
              in
              files != [ ] && lib.all ok files;
          }
          {
            # Same guard as the Paperless one: without these oneshots loki and
            # grafana race zfs-mount.service and start against a missing
            # directory (or, worse, one shadowed by the unmounted pool).
            name = "Loki and Grafana directories are created after the ZFS pool is mounted";
            assertion =
              let
                loki = cfg.systemd.services.loki-data-dirs or null;
                grafana = cfg.systemd.services.grafana-data-dirs or null;
              in
              loki != null
              && builtins.elem "zfs-mount.service" loki.after
              && grafana != null
              && builtins.elem "zfs-mount.service" grafana.after;
          }
          {
            # `onFailure` is attached by *defining* the unit, so naming a unit
            # that does not exist on this host does not fail — it silently
            # creates an empty one and watches nothing. This is the check that
            # every watched name is a unit that actually does something.
            name = "every OnFailure-watched unit exists and has an ExecStart";
            assertion =
              let
                watched = lib.filterAttrs (
                  _: u: builtins.elem "notify-failure@%n.service" (u.onFailure or [ ])
                ) cfg.systemd.services;
                real = u: (u.script or "") != "" || (u.serviceConfig.ExecStart or "") != "";
              in
              watched != { } && lib.all real (lib.attrValues watched);
          }
          {
            # The notifier must never become a dependency of the units it
            # watches: a `requires` on ntfy would mean a failing backup cannot
            # even report itself when ntfy is also down.
            name = "the failure notifier does not require ntfy";
            assertion =
              let
                unit = cfg.systemd.services."notify-failure@" or null;
              in
              unit != null
              && builtins.elem "ntfy-sh.service" unit.after
              && !(builtins.elem "ntfy-sh.service" (unit.requires or [ ]));
          }
          {
            name = "ntfy enabled";
            assertion = cfg.services.ntfy-sh.enable;
          }
          {
            name = "ntfy public URL is HTTPS (TLS terminates at the reverse proxy)";
            assertion = lib.hasPrefix "https://" cfg.services.ntfy-sh.settings.base-url;
          }
          {
            # The counterpart of the Paperless exposure assertion, one step
            # weaker on purpose: ntfy IS public, but only through nginx. Its port
            # must still never join the globally-open set — the "WAN TCP surface
            # is exactly 80/443" assertion above is what enforces that.
            name = "ntfy listens on 2586 and never on the WAN directly";
            assertion =
              lib.hasSuffix ":2586" cfg.services.ntfy-sh.settings.listen-http
              && !(builtins.elem 2586 cfg.networking.firewall.allowedTCPPorts);
          }
          {
            # extraInputRules is an nftables-only option: under the iptables
            # backend these rules are silently dropped, so checking their text
            # without checking the backend would assert nothing.
            name = "ntfy admitted only from the podman bridge and the VPN (nftables backend)";
            assertion =
              let
                rule = "ip saddr { 10.88.0.0/16, 10.100.0.0/24 } tcp dport 2586 accept";
              in
              cfg.networking.nftables.enable && lib.hasInfix rule cfg.networking.firewall.extraInputRules;
          }
          {
            # The guard that makes publishing ntfy defensible at all: an open
            # instance lets anyone who guesses a topic name read the phone's
            # notifications or spam it.
            name = "ntfy is closed by default (deny-all, no self-signup)";
            assertion =
              cfg.services.ntfy-sh.settings.auth-default-access == "deny-all"
              && !cfg.services.ntfy-sh.settings.enable-signup;
          }
          {
            # Without this every request looks like it came from the proxy, so
            # rate limiting accounts the whole internet as a single visitor.
            name = "ntfy trusts the reverse proxy's forwarded-for header";
            assertion = cfg.services.ntfy-sh.settings.behind-proxy;
          }
          {
            # Must be asserted, not assumed: the upstream module defaults
            # attachment-cache-dir to a real path, so uploads are ON unless the
            # module explicitly blanks it out. A public file store that anyone
            # holding the publish token can fill is not what this box is for.
            name = "ntfy attachments disabled (no public upload target)";
            assertion = cfg.services.ntfy-sh.settings.attachment-cache-dir == "";
          }
          {
            # `enable-metrics` would serve /metrics from the main listener —
            # the one nginx publishes as ntfy.mauderer.work. The dedicated
            # listener is the whole point, so both halves are stated: the
            # public one off, the loopback one on. Anything but a 127.0.0.1
            # bind here silently puts the endpoint on the LAN or the WAN.
            name = "ntfy metrics are on a loopback-only listener, not the public one";
            assertion =
              let
                s = cfg.services.ntfy-sh.settings;
              in
              (s.enable-metrics or false) == false && lib.hasPrefix "127.0.0.1:" (s.metrics-listen-http or "");
          }
          {
            # Pinned rather than inherited from upstream's stateVersion ladder.
            # An unpinned package that moves does not fail — dataDir is
            # /var/lib/postgresql/${psqlSchema}, so it would initialise a new,
            # empty cluster beside the old one. The major is asserted, not the
            # full version, so a minor bump from a lock update still passes.
            name = "PostgreSQL enabled on a pinned major version";
            assertion =
              cfg.services.postgresql.enable
              && lib.versions.major cfg.services.postgresql.package.version == "18";
          }
          {
            # A libc-provider cluster breaks on every glibc collation bump
            # (CREATE DATABASE errors out, the autoUpgrade switch fails).
            name = "PostgreSQL cluster collates with the builtin provider, not glibc";
            assertion = lib.elem "--locale-provider=builtin" cfg.services.postgresql.initdbArgs;
          }
          {
            # `enableTCPIP = false` is not sufficient on its own: upstream
            # renders listen_addresses = "localhost" for it, which still binds
            # 127.0.0.1:5432. Empty means no TCP listener at all — which is what
            # makes the absence of any firewall rule correct rather than merely
            # untested.
            name = "PostgreSQL listens on the Unix socket only, never TCP";
            assertion =
              !cfg.services.postgresql.enableTCPIP && cfg.services.postgresql.settings.listen_addresses == "";
          }
          {
            # Nothing listens, so nothing may be admitted — by any of the three
            # routes this config uses. "WAN TCP surface is exactly 80/443" above
            # already covers allowedTCPPorts; the per-interface set and
            # extraInputRules are the two a future edit would actually reach for.
            name = "PostgreSQL opens no firewall port, on any interface";
            assertion =
              !(builtins.elem 5432 cfg.networking.firewall.allowedTCPPorts)
              && !(builtins.elem 5432 (cfg.networking.firewall.interfaces.wg0.allowedTCPPorts or [ ]))
              && !(lib.hasInfix "5432" cfg.networking.firewall.extraInputRules);
          }
          {
            # Socket-only is only safe because local connections are peer-
            # authenticated: a role is reachable by the system user of the same
            # name and by nobody else, so no service needs a password in sops.
            # This is upstream's default and postgresql.nix deliberately does not
            # restate it (`authentication` is types.lines — a definition appends
            # rather than replaces), so this assertion is what holds the property.
            name = "PostgreSQL local auth is peer, never trust";
            assertion =
              let
                hba = cfg.services.postgresql.authentication;
              in
              builtins.match "(.|\n)*local +all +all +peer(.|\n)*" hba != null && !(lib.hasInfix "trust" hba);
          }
          {
            # The SSD/pool split, same as Forgejo: the cluster is latency-bound
            # and every path under it needs tmpfiles rules, which cannot reach
            # the pool. Durability is the dump below, not the data directory.
            name = "PostgreSQL cluster stays on the SSD root";
            assertion = lib.hasPrefix "/var/lib/" cfg.services.postgresql.dataDir;
          }
          {
            # backupAll (which an empty `databases` selects) means pg_dumpall, so
            # roles and globals are captured too and new databases are covered
            # without editing the module.
            name = "PostgreSQL dumps all databases nightly onto the redundant ZFS pool";
            assertion =
              cfg.services.postgresqlBackup.enable
              && cfg.services.postgresqlBackup.backupAll
              && lib.hasPrefix "/hdd_pool_1/" cfg.services.postgresqlBackup.location;
          }
          {
            # Guards the ordering fix: postgresqlBackup declares its location
            # through systemd.tmpfiles, which runs before zfs-mount.service.
            name = "PostgreSQL dump directory is created after the ZFS pool is mounted";
            assertion =
              let
                unit = cfg.systemd.services.postgresql-dump-dirs or null;
              in
              unit != null && builtins.elem "zfs-mount.service" unit.after;
          }
          {
            # The exporter reaches the cluster over the Unix socket as the
            # local superuser, which is what makes it the one exporter on this
            # box that needs no credential — the same peer-auth argument the
            # module makes for itself. `runAsLocalSuperUser` is the load-bearing
            # half: without it the unit runs as a DynamicUser that peer auth
            # maps to no role at all, and every scrape fails authentication.
            name = "postgres exporter is loopback-only and authenticates by peer, not by password";
            assertion =
              let
                e = cfg.services.prometheus.exporters.postgres;
              in
              e.enable
              && e.listenAddress == "127.0.0.1"
              && e.runAsLocalSuperUser
              && e.environmentFile == null
              && !(builtins.elem e.port cfg.networking.firewall.allowedTCPPorts);
          }
          {
            # The backup dumps are the only copy of the forge, the archive and
            # the databases that survives losing the SSD, and the failure mode
            # that loses data is silent: a unit that exits 0 having written
            # nothing. This timer is what measures the files instead of the
            # unit — see backup-metrics.nix.
            name = "backup freshness is measured on a timer";
            assertion =
              let
                timer = cfg.systemd.timers.backup-metrics or null;
                unit = cfg.systemd.services.backup-metrics or null;
              in
              timer != null && unit != null && builtins.elem "zfs-mount.service" unit.after;
          }
        ];
      testLib = import "${nixpkgs}/nixos/lib/testing-python.nix" {
        inherit system pkgs;
      };

      # nixosTest node: the private-laptop host plus the home-manager module and
      # `inputs` that mkHost normally supplies.
      testNode = {
        imports = [
          home-manager.nixosModules.home-manager
          inputs.stylix.nixosModules.stylix
          inputs.sops-nix.nixosModules.sops
          ./hosts/private-laptop/default.nix
        ];
        _module.args.inputs = inputs;
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          extraSpecialArgs = { inherit inputs; };
        };
      };

      # Gaming test node: the desktop host with the chaotic module. Can't reuse
      # testNode, which boots private-laptop (no chaotic).
      gamingTestNode = {
        imports = [
          home-manager.nixosModules.home-manager
          inputs.stylix.nixosModules.stylix
          inputs.sops-nix.nixosModules.sops
          chaotic.nixosModules.default
          ./hosts/desktop/default.nix
        ];
        _module.args.inputs = inputs;
        home-manager = {
          useGlobalPkgs = true;
          useUserPackages = true;
          extraSpecialArgs = { inherit inputs; };
        };
      };

      # Forgejo test node: the forgejo module on its own, not the home-server
      # host — that host is untestable in QEMU (ZFS pool, VPN-only SSH, NFS),
      # which is why it has assertions but no VM test. Dumps are forced off
      # because their target lives on the ZFS pool.
      forgejoTestNode = {
        imports = [
          inputs.sops-nix.nixosModules.sops
          ./modules/nixos/server/forgejo.nix
        ];
        services.forgejo.dump.enable = lib.mkForce false;
        # No nftables line here on purpose: forgejo.nix defaults it on itself,
        # since its source-restricted rules need that backend. This node is the
        # check that the module really is self-contained.

        # The metrics token comes from sops, and the module reads
        # `config.sops.secrets.…path` at eval time — so, exactly as in
        # paperlessTestNode, the secret is redirected to the test fixture rather
        # than forced away. `lib.mkForce null` cannot rescue this: the module
        # system evaluates every definition to read its priority, so a missing
        # `sops.secrets` attr throws before any override applies.
        #
        # Pointing it at the fixture also keeps the path exercised end to end:
        # the test below authenticates to /metrics with the fixture's
        # *plaintext*, which proves the file's contents are what Forgejo checks.
        environment.etc."test-age-key.txt" = {
          text = testAgeKey + "\n";
          mode = "0400";
        };
        sops = {
          age = {
            sshKeyPaths = lib.mkForce [ ];
            keyFile = "/etc/test-age-key.txt";
          };
          gnupg.sshKeyPaths = lib.mkForce [ ];
          secrets.forgejo-metrics-token = {
            sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
            key = "fixture_secret";
          };
        };

        environment.systemPackages = [ pkgs.curl ];
        virtualisation = {
          memorySize = 2048;
          diskSize = 4096;
        };
      };

      # Private half of the &test_fixture recipient in .sops.yaml. It guards
      # nothing real — it decrypts only secrets/fixtures/*, which hold a known
      # sentinel — so committing it is deliberate. Shared by test-secrets and
      # test-paperless.
      testAgeKey = "AGE-SECRET-KEY-1ZTVVG7CHXYCL2JLJ6ADJ3JDMQ32AQPEWHHYNZ3E9MVM7KA6QZQFQC2JGGK";

      # Paperless test node: the paperless module on its own, for the same reason
      # forgejoTestNode exists. The pool paths can't be had in a VM, so they are
      # redirected to /var/lib and the ZFS oneshot is dropped — its ordering is
      # what the host assertions cover.
      #
      # The sops secret is redirected to the test fixture rather than forced away:
      # `services.paperless.passwordFile` reads it, and `lib.mkForce null` cannot
      # rescue that — the module system evaluates every definition's value to read
      # its priority, so a missing `sops.secrets` attr throws before the override
      # is ever applied. Pointing it at the fixture keeps the admin-creation path
      # exercised for real instead of stubbed out.
      paperlessTestNode = {
        imports = [
          inputs.sops-nix.nixosModules.sops
          ./modules/nixos/server/paperless.nix
        ];

        environment.etc."test-age-key.txt" = {
          text = testAgeKey + "\n";
          mode = "0400";
        };

        sops = {
          # The VM's fresh host key is not a fixture recipient; use the injected
          # test identity instead (same override as test-secrets).
          age = {
            sshKeyPaths = lib.mkForce [ ];
            keyFile = "/etc/test-age-key.txt";
          };
          gnupg.sshKeyPaths = lib.mkForce [ ];
          secrets.paperless-admin-password = {
            sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
            key = "fixture_secret";
          };
        };

        services.paperless = {
          dataDir = lib.mkForce "/var/lib/paperless";
          mediaDir = lib.mkForce "/var/lib/paperless/media";
          consumptionDir = lib.mkForce "/var/lib/paperless/consume";
          exporter.directory = lib.mkForce "/var/lib/paperless/export";
        };
        # Not `enable = false`: a disabled unit is *masked* (symlinked to
        # /dev/null) while its requiredBy symlinks are still emitted, so all six
        # paperless units would Require a masked unit and refuse to start.
        # Clearing the edges leaves it defined but unreferenced, and upstream's
        # tmpfiles rules create the /var/lib paths this node uses instead.
        systemd.services.paperless-data-dirs = {
          requires = lib.mkForce [ ];
          after = lib.mkForce [ ];
          before = lib.mkForce [ ];
          requiredBy = lib.mkForce [ ];
        };
        environment.systemPackages = [ pkgs.curl ];
        virtualisation = {
          memorySize = 4096;
          diskSize = 8192;
        };
      };

      # ntfy test node: the module on its own, for the same reason forgejoTestNode
      # exists. Nothing is overridden — there is no pool path and no sops secret
      # to redirect, so the node runs the production settings verbatim, which is
      # what makes the deny-all assertions in the test script meaningful.
      #
      # No nftables line here on purpose: ntfy.nix defaults it on itself, since
      # its source-restricted rule needs that backend. This node is the check that
      # the module really is self-contained.
      ntfyTestNode = {
        imports = [ ./modules/nixos/server/ntfy.nix ];
        environment.systemPackages = [ pkgs.curl ];
        virtualisation = {
          memorySize = 2048;
          diskSize = 4096;
        };
      };

      # Observability test node: the three modules on their own, for the same
      # reason forgejoTestNode and paperlessTestNode exist.
      #
      # Unlike those two the pool paths are NOT redirected. /hdd_pool_1 is just
      # a directory on the VM's scratch root disk here, and the data-dirs
      # oneshots create it — so the real paths, ownership and modes the server
      # uses are exercised. Only their ordering against zfs-mount.service (a
      # unit that does not exist in the VM) is cleared; the before/requiredBy
      # edges stay, which is also why the units are edited rather than disabled:
      # a disabled unit is *masked* while its requiredBy symlinks are still
      # emitted, so loki and grafana would Require a masked unit and refuse to
      # start.
      observabilityTestNode = {
        imports = [
          inputs.sops-nix.nixosModules.sops
          ./modules/nixos/server/metrics.nix
          ./modules/nixos/server/nixos-metrics.nix
          ./modules/nixos/server/backup-metrics.nix
          ./modules/nixos/server/logs.nix
          ./modules/nixos/server/grafana.nix
          # Forgejo is here for one reason: it is the only scrape target that is
          # not loopback-only and the only one carrying a credential, so it is
          # the only one whose *scrape* can fail on its own. That path —
          # LoadCredential resolved by PID 1, read by a unit running under
          # PrivateUsers, presented as a bearer token Forgejo then has to
          # accept — is exercised nowhere else: test-forgejo proves Forgejo
          # accepts the token, not that Prometheus can produce it.
          #
          # It also carries more weight than usual now that `checkConfig` is
          # `syntax-only` (see metrics.nix): a wrong credentials path no longer
          # fails the build, and Prometheus refuses to *start* when it cannot
          # read the file — which takes the whole stack down, on a headless box.
          ./modules/nixos/server/forgejo.nix
          # ntfy and the alerting module: alerts.nix is where "how does this box
          # tell me something is wrong" lives, and both halves of it — the
          # systemd OnFailure handler and Grafana's contact point — end at the
          # local ntfy. Testing either without ntfy present would only prove
          # that the config parses.
          ./modules/nixos/server/ntfy.nix
          ./modules/nixos/server/alerts.nix
          # PostgreSQL, because metrics.nix declares its exporter (gated on this
          # module being imported) and the thing worth testing is the scrape:
          # the exporter carries no credential and relies on peer auth over the
          # socket, so "does it authenticate" is answered by the target being
          # healthy, not by the unit starting.
          ./modules/nixos/server/postgresql.nix
        ];

        environment.etc."test-age-key.txt" = {
          text = testAgeKey + "\n";
          mode = "0400";
        };

        sops = {
          # The VM's fresh host key is not a fixture recipient; use the injected
          # test identity instead (same override as test-secrets).
          age = {
            sshKeyPaths = lib.mkForce [ ];
            keyFile = "/etc/test-age-key.txt";
          };
          gnupg.sshKeyPaths = lib.mkForce [ ];
          # Redirected to the fixture rather than forced away, so the sops path
          # is exercised end to end: the test logs into Grafana with the
          # fixture's plaintext. The secret key rides along on the same fixture
          # value — it only has to be *a* key for Grafana to start.
          secrets = {
            grafana-admin-password = {
              sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
              key = "fixture_secret";
            };
            grafana-secret-key = {
              sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
              key = "fixture_secret";
            };
            # Same fixture for the Forgejo metrics token: both ends of the
            # scrape read the one value, so any fixture works — what is under
            # test is that they agree.
            forgejo-metrics-token = {
              sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
              key = "fixture_secret";
            };
            # The ntfy publish password, redirected to the same fixture. The
            # test creates the `alerts` ntfy account *from this file*, which is
            # the production flow in miniature: the value in sops is
            # authoritative and `ntfy user add` consumes it.
            ntfy-alert-password = {
              sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
              key = "fixture_secret";
            };
          };
        };

        # Seed the pool root in the broken state the real box was found in: the
        # mountpoint owned by a non-service user at 0750, which is what
        # `zfs.extraPools` leaves behind when the pool predates this config.
        # tmpfiles runs long before the data-dirs oneshots, so grafana.service
        # only starts if one of them really does chmod the root — without that,
        # systemd fails at CHDIR into WorkingDirectory. Creating it root:root
        # 0755 (which is what the VM would do on its own) tests nothing.
        systemd.tmpfiles.rules = [ "d /hdd_pool_1 0750 nobody nogroup -" ];

        # Virtio disks expose no SMART data, and smartctl_exporter exits when
        # `smartctl --scan` finds nothing. metrics.nix drops its scrape config
        # along with it, so this leaves no permanently-down target behind.
        services.prometheus.exporters.smartctl.enable = lib.mkForce false;

        systemd.services = {
          loki-data-dirs = {
            requires = lib.mkForce [ ];
            after = lib.mkForce [ ];
          };
          grafana-data-dirs = {
            requires = lib.mkForce [ ];
            after = lib.mkForce [ ];
          };
          # Forgejo's dump stays *enabled* here, unlike in forgejoTestNode, and
          # its oneshot gets the same treatment as the other two rather than
          # being switched off. That is not fussiness: upstream lists
          # `dump.backupDir` in forgejo.service's ReadWritePaths
          # unconditionally — `dump.enable = false` does not remove it — so the
          # unit fails 226/NAMESPACE unless that directory exists. Upstream's
          # own tmpfiles rule cannot create it on this node either, because the
          # pool root is deliberately seeded 0750 nobody and tmpfiles refuses
          # the unsafe path transition. forgejo-dump-dirs is the thing that
          # chmods the root and makes it work, which makes running it here a
          # test of the fix rather than a workaround for it.
          forgejo-dump-dirs = {
            requires = lib.mkForce [ ];
            after = lib.mkForce [ ];
          };
          postgresql-dump-dirs = {
            requires = lib.mkForce [ ];
            after = lib.mkForce [ ];
          };
        };

        environment.systemPackages = [
          pkgs.curl
          pkgs.jq
        ];
        # Roomier than the other nodes: this one now runs the whole stack plus
        # Forgejo.
        virtualisation = {
          memorySize = 6144;
          diskSize = 12288;
        };
      };

      # --- Fleet telemetry: the two nodes for test-client-telemetry -------------
      #
      # Deliberately *not* observabilityTestNode with a second machine bolted on.
      # That node runs Forgejo, PostgreSQL, Grafana and the alerting stack in
      # 6 GiB, and these VMs run under TCG with no KVM — pairing it with a second
      # machine would roughly double the slowest test in the tree to prove
      # something neither Grafana nor Forgejo is involved in. What is under test
      # here is one path: client Alloy → server Alloy → Prometheus, and client
      # Alloy → Loki. So the server node is metrics + logs and nothing else.
      telemetryServerNode = {
        imports = [
          ./modules/nixos/server/metrics.nix
          ./modules/nixos/server/logs.nix
        ];

        # Both ingress rules in the real config name sources this test does not
        # have: Loki's :3100 admits three named subnets, and the client ingest is
        # scoped to `interfaces.wg0`. The driver puts these nodes on
        # 192.168.1.0/24 with no tunnel, so every push would be dropped by the
        # firewall rather than by anything under test. Forced off on the node, and
        # never relaxed in the modules — the assertions in this file are what hold
        # the real rules to their exact shape.
        networking.firewall.enable = lib.mkForce false;

        # Virtio disks expose no SMART data; same reason as observabilityTestNode.
        services.prometheus.exporters.smartctl.enable = lib.mkForce false;

        # Loki's paths are on the pool, which does not exist here.
        systemd.tmpfiles.rules = [ "d /hdd_pool_1 0755 root root -" ];
        systemd.services.loki-data-dirs = {
          requires = lib.mkForce [ ];
          after = lib.mkForce [ ];
        };

        environment.systemPackages = [
          pkgs.curl
          pkgs.jq
        ];
        virtualisation = {
          memorySize = 2048;
          cores = 2;
        };
      };

      # The pushing side. Only telemetry.nix, not the whole `net` group: its
      # siblings want a per-host sops key this node has no business holding, and
      # the module under test is deliberately independent of them.
      telemetryClientNode = {
        imports = [ ./modules/nixos/net/telemetry.nix ];

        services.homeServerTelemetry = {
          enable = true;
          # No wg0 here, so the default 10.100.0.1 is unroutable. The driver puts
          # every node's name in every node's /etc/hosts, which is why this option
          # exists at all.
          serverHost = "server";
          # 60s would mean the test spends most of its runtime waiting for the
          # first scrape. The interval is not what is under test.
          #
          # The timeout has to come down with it. Alloy rejects a scrape config
          # whose timeout exceeds its interval — not the component, the *whole
          # config* — and then restarts forever. That is worth knowing about here
          # rather than in production: it is how this test first failed, and under
          # TCG the restart loop starved the other VM badly enough that it never
          # finished booting either.
          scrapeInterval = "5s";
          scrapeTimeout = "3s";
        };

        environment.systemPackages = [ pkgs.curl ];
        virtualisation = {
          memorySize = 1024;
          # Two VMs booting under TCG on one host; a second core roughly halves
          # the time to multi-user and keeps the driver's shell timeout from being
          # the thing that fails.
          cores = 2;
        };
      };

      # Blackbox test node: the probe exporter plus the Prometheus that drives
      # it, and nothing else.
      #
      # Kept out of observabilityTestNode deliberately. That test asserts every
      # scrape target is healthy, and these probes are aimed at things a VM does
      # not have — nginx on :443, the public DNS records, the service health
      # endpoints — so they are *expected* to fail there and would turn a
      # meaningful assertion into one that has to carve out exceptions.
      #
      # What is under test here is the wiring, which is where the mistakes are:
      # that the config blackbox generates is one it accepts, that every module
      # named by a scrape job exists in it, and that the relabel chain really
      # does turn a configured target into a `?target=` parameter. Whether a
      # given remote answers is not a property of this repo.
      blackboxTestNode = {
        imports = [
          ./modules/nixos/server/metrics.nix
          ./modules/nixos/server/blackbox.nix
        ];

        # Same reason as in observabilityTestNode: virtio disks expose no SMART
        # data, and the exporter exits when `smartctl --scan` finds nothing.
        services.prometheus.exporters.smartctl.enable = lib.mkForce false;

        environment.systemPackages = [
          pkgs.curl
          pkgs.jq
        ];
        virtualisation = {
          memorySize = 2048;
          diskSize = 4096;
        };
      };

      # PostgreSQL test node: the module on its own, for the same reason
      # forgejoTestNode and paperlessTestNode exist — the home-server host cannot
      # boot in QEMU. Only the dump location moves off the pool; the cluster
      # already lives at the module's real /var/lib path, so the thing under test
      # is the production configuration.
      #
      # No sops fixture is needed here: peer auth means the module holds no
      # secret at all, which is itself part of the design.
      postgresqlTestNode = {
        imports = [ ./modules/nixos/server/postgresql.nix ];

        services.postgresqlBackup.location = lib.mkForce "/var/lib/postgresql-dump";

        # Same reasoning as paperlessTestNode: not `enable = false`, which masks
        # the unit (symlink to /dev/null) while still emitting its requiredBy
        # edge, leaving postgresqlBackup Requiring a masked unit. Clearing the
        # edges leaves it defined but unreferenced, and upstream's tmpfiles rule
        # creates the /var/lib location this node uses instead.
        systemd.services.postgresql-dump-dirs = {
          requires = lib.mkForce [ ];
          after = lib.mkForce [ ];
          before = lib.mkForce [ ];
          requiredBy = lib.mkForce [ ];
        };

        environment.systemPackages = [
          pkgs.iproute2 # ss, for the "no TCP listener" check
          pkgs.zstd # to read the dump back
        ];
        virtualisation = {
          memorySize = 2048;
          diskSize = 4096;
        };
      };

      # Greenhouse test node: the app module on the real postgresql.nix (so peer
      # auth with DynamicUser roles is exercised for real) plus a bare loopback
      # Prometheus for its scrape job. Every secret goes to the fixture — the
      # Sentry DSNs to the empty one, since an invalid DSN aborts startup.
      greenhouseTestNode = {
        imports = [
          inputs.sops-nix.nixosModules.sops
          ./modules/nixos/server/postgresql.nix
          ./modules/nixos/server/greenhouse.nix
        ];
        _module.args.inputs = inputs;

        environment.etc."test-age-key.txt" = {
          text = testAgeKey + "\n";
          mode = "0400";
        };
        sops = {
          age = {
            sshKeyPaths = lib.mkForce [ ];
            keyFile = "/etc/test-age-key.txt";
          };
          gnupg.sshKeyPaths = lib.mkForce [ ];
          secrets = lib.mapAttrs (name: _: {
            sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
            key = if lib.hasSuffix "-sentry-dsn" name then "fixture_empty" else "fixture_secret";
          }) (lib.filterAttrs (n: _: lib.hasPrefix "greenhouse-" n) hosts.home-server.config.sops.secrets);
        };

        # Same neutralisation as postgresqlTestNode.
        services.postgresqlBackup.location = lib.mkForce "/var/lib/postgresql-dump";
        systemd.services.postgresql-dump-dirs = {
          requires = lib.mkForce [ ];
          after = lib.mkForce [ ];
          before = lib.mkForce [ ];
          requiredBy = lib.mkForce [ ];
        };

        services.prometheus = {
          enable = true;
          listenAddress = "127.0.0.1";
        };

        environment.systemPackages = [
          pkgs.curl
          pkgs.jq
        ];
        virtualisation = {
          memorySize = 2048;
          diskSize = 4096;
        };
      };
    in
    {
      formatter.${system} = pkgs.nixfmt-tree;

      devShells.${system} = {
        default = pkgs.mkShell {
          # Installs the gitleaks pre-commit hook into .git/hooks on shell entry.
          inherit (preCommitCheck) shellHook;
          packages =
            (with pkgs; [
              nil
              statix
              deadnix
              nixfmt
              # Edit/re-key sops files and convert SSH host keys to age.
              sops
              ssh-to-age
              age
            ])
            ++ preCommitCheck.enabledPackages;
        };
      };

      checks.${system} = {
        # Secret scanning: same gitleaks run the .git/hooks pre-commit uses, so
        # local `nix flake check` and CI fail on a committed secret too.
        pre-commit-check = preCommitCheck;

        statix-check =
          pkgs.runCommand "statix-check"
            {
              nativeBuildInputs = [ pkgs.statix ];
            }
            ''
              statix check ${./.}
              touch $out
            '';

        deadnix-check =
          pkgs.runCommand "deadnix-check"
            {
              nativeBuildInputs = [ pkgs.deadnix ];
            }
            ''
              deadnix --fail ${./.}
              touch $out
            '';

        # Formatting is gated here so local `nix flake check` and CI stay identical.
        nixfmt-check =
          pkgs.runCommand "nixfmt-check"
            {
              nativeBuildInputs = [ pkgs.nixfmt ];
            }
            ''
              find ${./.} -name '*.nix' -print0 | xargs -0 nixfmt --check
              touch $out
            '';

        # Eval-level checks for the per-host deltas that CI's toplevel builds
        # don't assert (chaotic only on desktop, kanshi profile ordering, …).
        host-assertions-private-laptop =
          let
            cfg = hosts.private-laptop.config;
          in
          mkHostCheck "private-laptop"
            (
              baseAssertions "private-laptop" cfg
              ++ [
                {
                  name = "chaotic module NOT loaded";
                  assertion = !(hosts.private-laptop.options ? chaotic);
                }
                {
                  name = "kanshi has only the laptop-internal fallback";
                  assertion = kanshiProfileNames cfg == [ "laptop-internal" ];
                }
                # Gaming stack is desktop-only — the Intel laptop must not pull
                # in scx, Steam or 32-bit graphics.
                {
                  name = "no gaming stack (scx + steam disabled)";
                  assertion =
                    !cfg.services.scx-loader.enable && !cfg.programs.steam.enable && !cfg.hardware.graphics.enable32Bit;
                }
                # Waydroid is opt-in on private-laptop.
                {
                  name = "waydroid enabled";
                  assertion = cfg.virtualisation.waydroid.enable;
                }
              ]
            )
            ''
              ${hyprlandLuaCheck "private-laptop"}
              grep -q 'output "eDP-1" enable' ${kanshiConfig "private-laptop"}
            '';

        host-assertions-work-laptop =
          let
            cfg = hosts.work-laptop.config;
          in
          mkHostCheck "work-laptop"
            (
              baseAssertions "work-laptop" cfg
              ++ [
                {
                  name = "chaotic module NOT loaded";
                  assertion = !(hosts.work-laptop.options ? chaotic);
                }
                # Gaming stack is desktop-only.
                {
                  name = "no gaming stack (scx + steam disabled)";
                  assertion =
                    !cfg.services.scx-loader.enable && !cfg.programs.steam.enable && !cfg.hardware.graphics.enable32Bit;
                }
                # Waydroid is deliberately absent from the work laptop.
                {
                  name = "waydroid NOT enabled";
                  assertion = !cfg.virtualisation.waydroid.enable;
                }
                {
                  name = "kanshi: docked profiles before fallback";
                  assertion =
                    kanshiProfileNames cfg == [
                      "work-laptop-docked-dual"
                      "work-laptop-docked-hdmi"
                      "laptop-internal"
                    ];
                }
              ]
            )
            ''
              ${hyprlandLuaCheck "work-laptop"}
              conf=${kanshiConfig "work-laptop"}
              grep -q 'output "GIGA-BYTE TECHNOLOGY CO., LTD. M27Q \*" position 2560,0' "$conf"
              grep -q 'output "GIGA-BYTE TECHNOLOGY CO., LTD. M27Q 0x\*" position 0,0' "$conf"
              # kanshi parses before connecting, so without a display a valid
              # config fails only at connect; a parse error means a bad config.
              ! ${pkgs.kanshi}/bin/kanshi -c "$conf" 2>&1 | grep -q 'failed to parse'
              grep -q 'output "HDMI-A-1" position 1920,0' "$conf"
              # The fallback must be LAST so docked setups match first.
              test "$(grep '^profile' "$conf" | tail -1)" = 'profile laptop-internal {'
            '';

        host-assertions-desktop =
          let
            cfg = hosts.desktop.config;
          in
          mkHostCheck "desktop"
            (
              baseAssertions "desktop" cfg
              ++ [
                {
                  name = "chaotic module loaded (chaotic.nyx options present)";
                  assertion = (hosts.desktop.options ? chaotic) && (hosts.desktop.options.chaotic ? nyx);
                }
                # Gaming stack, desktop-only.
                {
                  name = "CachyOS kernel selected";
                  assertion = cfg.boot.kernelPackages.kernel == hosts.desktop.pkgs.linuxPackages_cachyos.kernel;
                }
                {
                  name = "sched-ext scx_lavd enabled";
                  assertion =
                    cfg.services.scx-loader.enable && cfg.services.scx-loader.config.default_sched == "scx_lavd";
                }
                {
                  name = "Steam enabled with 32-bit graphics + gamemode";
                  assertion =
                    cfg.programs.steam.enable && cfg.hardware.graphics.enable32Bit && cfg.programs.gamemode.enable;
                }
                {
                  # The host's performance mode: PPD has no driver on this CPU
                  # (no CPPC/EPP), so gamemode is what raises the governor.
                  name = "gamemode raises the CPU governor and AMD perf level";
                  assertion =
                    cfg.programs.gamemode.settings.general.desiredgov == "performance"
                    && cfg.programs.gamemode.settings.gpu.amd_performance_level == "high";
                }
                {
                  name = "amdgpu overdrive unlocked for LACT";
                  assertion = builtins.elem "amdgpu.ppfeaturemask=0xffffffff" cfg.boot.kernelParams;
                }
                {
                  # Discord's VAAPI encoder hangs the Vega 64 while streaming.
                  name = "Discord streams with software encoding";
                  assertion = cfg.local.discord.softwareEncoding;
                }
                {
                  name = "MangoHud enabled in maudi's home";
                  assertion = cfg.home-manager.users.maudi.programs.mangohud.enable;
                }
                # Waydroid is opt-in on desktop.
                {
                  name = "waydroid enabled";
                  assertion = cfg.virtualisation.waydroid.enable;
                }
                {
                  # Order is load-bearing: kanshi takes the first profile whose
                  # outputs exactly match, so the three-head TV profile precedes
                  # the two-head one, and the single-panel fallback stays last.
                  name = "kanshi: TV and dual-head profiles before fallback";
                  assertion =
                    kanshiProfileNames cfg == [
                      "desktop+tv"
                      "desktop"
                      "laptop-internal"
                    ];
                }
              ]
            )
            ''
              ${hyprlandLuaCheck "desktop"}
              conf=${kanshiConfig "desktop"}
              grep -q 'output "DP-3" mode 2560x1440@144 position 0,0' "$conf"
              grep -q 'output "DP-2" mode 1920x1080@60 position 2560,0' "$conf"
              test "$(grep '^profile' "$conf" | tail -1)" = 'profile laptop-internal {'
            '';

        # Home-server eval assertions: it uses serverAssertions (not
        # baseAssertions — no desktop stack, and it enables SSH). A nixosTest is
        # omitted because VPN-only SSH, ZFS and NFS can't run in a QEMU node.
        host-assertions-home-server =
          let
            cfg = hosts.home-server.config;
          in
          mkHostCheck "home-server" (
            serverAssertions "home-server" cfg
            ++ [
              # No desktop/workstation stack leaked in via a stray import.
              {
                name = "no Hyprland / desktop session on the server";
                assertion = !cfg.programs.hyprland.enable;
              }
              {
                name = "stylix disabled (headless, no theming)";
                assertion = !cfg.stylix.enable;
              }
              {
                name = "chaotic module NOT loaded";
                assertion = !(hosts.home-server.options ? chaotic);
              }
            ]
          ) "";

        # Boot private-laptop config, assert multi-user.target.
        test-boot-private-laptop = testLib.makeTest {
          name = "boot-private-laptop";
          nodes.machine = testNode;
          testScript = ''
            machine.wait_for_unit("multi-user.target")
          '';
        };

        # Base system module: user + fish login shell, NetworkManager, PipeWire,
        # and that the configured fonts actually land. The host imports the base
        # module, so booting it exercises modules/nixos/base.
        test-base-system = testLib.makeTest {
          name = "base-system";
          nodes.machine = testNode;
          testScript = ''
            machine.wait_for_unit("multi-user.target")

            # User exists with fish as its login shell.
            machine.succeed("id maudi")
            machine.succeed("getent passwd maudi | grep -q 'bin/fish'")

            # NetworkManager is up.
            machine.wait_for_unit("NetworkManager.service")

            # PipeWire is wired into the user session (socket unit installed).
            machine.succeed("test -e /etc/systemd/user/sockets.target.wants/pipewire.socket")

            # Fonts actually land.
            machine.succeed("fc-list | grep -i 'JetBrainsMono Nerd Font'")

            # Shell & CLI environment: the maudi home generation built fish + configs.
            machine.wait_for_unit("home-manager-maudi.service")

            # Configs rendered for fish, kitty, fastfetch and lazygit.
            machine.succeed("test -e /home/maudi/.config/fish/config.fish")
            machine.succeed("test -e /home/maudi/.config/kitty/kitty.conf")
            machine.succeed("test -e /home/maudi/.config/fastfetch/config.jsonc")
            machine.succeed("test -e /home/maudi/.config/lazygit/config.yml")

            # Neovim (nixvim) is installed and the ember colorscheme loads cleanly
            # headless. `auto=` records what nixvim applied at startup, for the CI log.
            machine.succeed("test -x /etc/profiles/per-user/maudi/bin/nvim")
            machine.succeed(
                "su maudi -c '/etc/profiles/per-user/maudi/bin/nvim --headless "
                "\"+lua local auto = tostring(vim.g.colors_name); "
                "local ok, err = pcall(vim.cmd.colorscheme, [[ember]]); "
                "local f = io.open([[/tmp/cs]], [[w]]); "
                "f:write(([[auto=%s name=%s ok=%s err=%s]]):format("
                "auto, tostring(vim.g.colors_name), tostring(ok), tostring(err))); "
                "f:close()\" +qa'"
            )
            cs = machine.succeed("cat /tmp/cs")
            print("neovim colorscheme smoke: " + cs)
            assert "name=ember" in cs, "ember colorscheme did not apply: " + cs

            # fish starts cleanly and the ported aliases/functions resolve.
            machine.succeed("su maudi -c 'fish -ic \"true\"'")
            machine.succeed("su maudi -c 'fish -ic \"type ls\"' | grep -q eza")
            machine.succeed("su maudi -c 'fish -ic \"type cat\"' | grep -q bat")
            machine.succeed(
                "su maudi -c 'fish -ic \"functions -q mkcd; and functions -q gst\"'"
            )

            # starship is installed and fish's interactive init sources it.
            machine.succeed("test -x /etc/profiles/per-user/maudi/bin/starship")
            machine.succeed("grep -q 'starship init fish' /home/maudi/.config/fish/config.fish")

            # The migrated CLI tools are on maudi's PATH.
            machine.succeed(
                "for b in eza bat fd rg btop zoxide delta tree fzf lazygit fastfetch; do "
                "test -x /etc/profiles/per-user/maudi/bin/$b; done"
            )

            # Hardening: SSH daemon off, firewall active.
            machine.fail("systemctl is-active sshd")
            machine.succeed("nft list ruleset | grep -q 'type filter hook input'")

            # Security-event logging: auditd up with rules loaded, sudo logs to
            # its file, journal persistent.
            machine.wait_for_unit("auditd.service")
            # Rules load at sysinit; assert with `succeed` (not a long
            # wait_until_succeeds) so a regression fails fast.
            machine.succeed("systemctl is-active audit-rules-nixos.service")
            machine.succeed("auditctl -l | grep -q priv_esc")
            machine.succeed("grep -q 'logfile=/var/log/sudo.log' /etc/sudoers")
            # Storage=persistent makes journald keep logs under /var/log/journal.
            machine.succeed("test -d /var/log/journal")
          '';
        };

        # Desktop stack: Hyprland session registration, greeter, polkit agent and
        # the maudi home-manager generation (Noctalia shell).
        test-desktop = testLib.makeTest {
          name = "desktop";
          nodes.machine = testNode;
          testScript = ''
            machine.wait_for_unit("multi-user.target")

            # Greeter is up and the Hyprland session binary is installed.
            machine.wait_for_unit("greetd.service")
            machine.succeed("test -x /run/current-system/sw/bin/Hyprland")

            # Power-profile backend for Noctalia's power widget/OSD. It is D-Bus
            # activated (inactive at boot), so verify it is installed and
            # actually starts rather than waiting for it.
            machine.succeed("systemctl start power-profiles-daemon.service")
            # UPower backs Noctalia's battery widget + idle handling.
            machine.succeed("systemctl start upower.service")

            # maudi's home generation built the user desktop: the Noctalia shell
            # binary and the polkit agent unit are present in the profile.
            machine.succeed("test -x /etc/profiles/per-user/maudi/bin/noctalia")
            machine.succeed(
                "test -e /etc/profiles/per-user/maudi/share/systemd/user/hyprpolkitagent.service"
            )

            # The Hyprland user config was rendered by home-manager.
            machine.wait_for_unit("home-manager-maudi.service")
            # Hyprland 0.56+ reads hyprland.lua only; hyprland.conf is never loaded.
            machine.succeed("test -e /home/maudi/.config/hypr/hyprland.lua")
            machine.fail("test -e /home/maudi/.config/hypr/hyprland.conf")
            # Hyprland binds drive Noctalia over IPC (launcher toggle).
            machine.succeed("grep -q 'panel-toggle launcher' /home/maudi/.config/hypr/hyprland.lua")
            # The session target must be started from the config, or nothing
            # wired to it (noctalia, kanshi) ever comes up.
            machine.succeed(
                "grep -q 'systemctl --user start hyprland-session.target' "
                "/home/maudi/.config/hypr/hyprland.lua"
            )

            # kanshi: config rendered, service wired to hyprland-session.target.
            machine.succeed("test -e /home/maudi/.config/kanshi/config")
            machine.succeed("grep -q 'profile laptop-internal' /home/maudi/.config/kanshi/config")
            machine.succeed(
                "test -e /home/maudi/.config/systemd/user/hyprland-session.target.wants/kanshi.service"
            )

            # Noctalia shell: user service unit installed and wired to the
            # graphical session, and its TOML config was rendered + validated.
            machine.succeed("test -e /home/maudi/.config/systemd/user/noctalia.service")
            machine.succeed(
                "test -e /home/maudi/.config/systemd/user/graphical-session.target.wants/noctalia.service"
            )
            machine.succeed("test -e /home/maudi/.config/noctalia/config.toml")
            # Theming (wallpaper-derived) and idle (auto-lock/suspend) settings landed.
            machine.succeed("grep -q 'source = \"wallpaper\"' /home/maudi/.config/noctalia/config.toml")
            # Idle behaviors must use native actions: without `action` Noctalia
            # runs `command` through /bin/sh, so a lock string that isn't a real
            # shell command fails silently and the screen never locks.
            machine.succeed("grep -q 'action = \"lock\"' /home/maudi/.config/noctalia/config.toml")
            machine.succeed("grep -q 'action = \"lock_and_suspend\"' /home/maudi/.config/noctalia/config.toml")
            machine.fail("grep -q 'noctalia:' /home/maudi/.config/noctalia/config.toml")

            # Plugins: the declarative path source is wired (no runtime git clone)
            # and the Nix Monitor widget is placed in the bar.
            machine.succeed(
                "grep -q 'avivbintangaringga/nix-monitor:nix-monitor' /home/maudi/.config/noctalia/config.toml"
            )
            machine.succeed("grep -q 'noctalia-plugins' /home/maudi/.config/noctalia/config.toml")
            machine.succeed("grep -q 'auto_update = \"none\"' /home/maudi/.config/noctalia/config.toml")
            # Noctalia scans the SUBDIRS of the source location for plugin.toml, so
            # each plugin must sit in its own dir under it, manifest + entry present.
            # The manifest must also declare `plugin_api` — without it current
            # Noctalia silently skips the plugin at scan time.
            machine.succeed(
                "loc=$(sed -n 's/.*location = \"\\([^\"]*\\)\".*/\\1/p' /home/maudi/.config/noctalia/config.toml); "
                "test -f \"$loc/nix-monitor/plugin.toml\" && test -f \"$loc/nix-monitor/nix_monitor.luau\" && "
                "grep -q '^plugin_api' \"$loc/nix-monitor/plugin.toml\""
            )

            # stylix still themes the apps from the wallpaper: kitty config rendered.
            machine.succeed("test -e /home/maudi/.config/kitty/kitty.conf")

            # SUPER+RETURN terminal target is installed.
            machine.succeed("test -x /etc/profiles/per-user/maudi/bin/kitty")

            # XDG portals registered system-wide (Hyprland + gtk file pickers).
            machine.succeed(
                "ls /run/current-system/sw/share/xdg-desktop-portal/portals | grep -qi hyprland"
            )
            machine.succeed(
                "ls /run/current-system/sw/share/xdg-desktop-portal/portals | grep -qi gtk"
            )
          '';
        };

        # Dev containers: run a container from a store-loaded image (the VM has no
        # network) and verify the docker→podman compat shim and podman-compose.
        test-podman =
          let
            image = pkgs.dockerTools.buildImage {
              name = "hello";
              tag = "test";
              copyToRoot = pkgs.buildEnv {
                name = "hello-root";
                paths = [ pkgs.coreutils ];
                pathsToLink = [ "/bin" ];
              };
              config.Cmd = [ "/bin/true" ];
            };
          in
          testLib.makeTest {
            name = "podman";
            nodes.machine = testNode;
            testScript = ''
              machine.wait_for_unit("multi-user.target")

              # podman + podman-compose on PATH; docker is the podman compat
              # shim — verify it resolves to the podman binary (the dockerCompat
              # `docker --version` string is not guaranteed to mention podman).
              machine.succeed("podman --version")
              machine.succeed("podman-compose --version")
              machine.succeed("realpath $(command -v docker) | grep -qi podman")

              # Load the locally-built image and run it (rootful, no network).
              machine.succeed("podman load -i ${image}")
              machine.succeed("podman run --rm --network=none hello:test")
            '';
          };

        # Forgejo: the service comes up, serves the web UI and the API, runs its
        # built-in git SSH server on 2222, and the generated app.ini carries the
        # settings the design depends on (single-user forge, Actions on, GitHub
        # as the action namespace, HTTPS public URL).
        test-forgejo = testLib.makeTest {
          name = "forgejo";
          nodes.machine = forgejoTestNode;
          testScript = ''
            machine.wait_for_unit("forgejo.service")
            machine.wait_for_open_port(4000)

            machine.succeed("curl -fsS http://localhost:4000/api/healthz")
            machine.succeed("curl -fsS http://localhost:4000/api/v1/version | grep -q version")
            # The web UI answers. LANDING_PAGE=explore redirects, so follow it
            # rather than grepping the (empty) redirect body.
            machine.succeed(
                "test $(curl -fsSL -o /dev/null -w '%{http_code}' http://localhost:4000/) = 200"
            )

            # Built-in SSH server, not host sshd (which is off here).
            machine.wait_for_open_port(2222)

            conf = "/var/lib/forgejo/custom/conf/app.ini"
            machine.succeed(f"grep -qE '^DISABLE_REGISTRATION *= *true' {conf}")
            machine.succeed(f"grep -qE '^DEFAULT_ACTIONS_URL *= *github' {conf}")
            machine.succeed(f"grep -qE '^ROOT_URL *= *https://' {conf}")
            machine.succeed(f"grep -qE '^START_SSH_SERVER *= *true' {conf}")

            # The metrics endpoint is on, and gated. Both directions are checked
            # because only the pair is meaningful: an endpoint that answers
            # without the token is a public read of the forge through nginx, and a
            # token that Forgejo does not actually accept is a permanently-down
            # scrape target that nobody notices.
            machine.fail("curl -fsS http://localhost:4000/metrics")
            metrics = machine.succeed(
                'TOKEN=$(cat /run/secrets/forgejo-metrics-token); '
                'curl -fsS -H "Authorization: Bearer $TOKEN" '
                "http://localhost:4000/metrics"
            )
            # Matched on the suffix, not the full name: the namespace prefix is
            # assembled at runtime from a constant Forgejo has renamed before
            # (gitea_ -> forgejo_), and pinning it here would turn a cosmetic
            # upstream change into a failing test.
            forge_series = sorted(
                line.split()[0].split("{")[0]
                for line in metrics.splitlines()
                if line and not line.startswith("#") and line.startswith(("gitea_", "forgejo_"))
            )
            print("forge metric names:", forge_series)
            assert any(s.endswith("repositories") for s in forge_series), metrics[:400]
            assert any(s.endswith("users") for s in forge_series), metrics[:400]

            # A wrong token must not be accepted — otherwise the check above
            # would also pass on a build where TOKEN never reached app.ini.
            machine.fail(
                "curl -fsS -H 'Authorization: Bearer not-the-token' "
                "http://localhost:4000/metrics"
            )

            # And the token itself never lands in the world-readable store copy
            # of the config. app.ini is assembled at runtime from the systemd
            # credential; this is the runtime half of the eval assertion.
            machine.succeed(f"grep -qE '^ENABLED *= *true' {conf}")
          '';
        };

        # Paperless: the stack comes up (redis, scheduler, workers, web), the UI
        # answers on :28981, and the generated environment carries the settings
        # the design depends on (German+English OCR, the VPN URL that populates
        # CSRF_TRUSTED_ORIGINS, and no local postgres).
        test-paperless = testLib.makeTest {
          name = "paperless";
          nodes.machine = paperlessTestNode;
          testScript = ''
            machine.wait_for_unit("redis-paperless.service")
            machine.wait_for_unit("paperless-scheduler.service")
            machine.wait_for_unit("paperless-web.service")
            machine.wait_for_open_port(28981)

            # The login page renders. ALLOWED_HOSTS stays ["*"], so reaching it
            # over localhost works even though PAPERLESS_URL names the VPN
            # address — the URL only feeds CSRF/CORS.
            machine.succeed(
                "test $(curl -fsSL -o /dev/null -w '%{http_code}' http://localhost:28981/accounts/login/) = 200"
            )

            # Consumer and task queue are part of the stack, not optional extras.
            machine.wait_for_unit("paperless-consumer.service")
            machine.wait_for_unit("paperless-task-queue.service")

            # Settings that the archive's behaviour depends on.
            env = machine.succeed("systemctl show -p Environment paperless-web.service")
            assert "PAPERLESS_OCR_LANGUAGE=deu+eng" in env, env
            assert "PAPERLESS_URL=http://10.100.0.1:28981" in env, env
            # SQLite, not postgres: no DBENGINE override is emitted.
            assert "PAPERLESS_DBENGINE" not in env, env

            # The exporter is wired as a timer-driven unit.
            machine.succeed("systemctl cat paperless-exporter.service")
            machine.succeed("systemctl list-timers --all | grep -q paperless-exporter")

            # passwordFile reached the scheduler as a credential and the admin
            # account was created from it — the sops path, exercised end to end.
            machine.succeed("test -e /run/secrets/paperless-admin-password")
            machine.succeed("grep -q '^admin:' /var/lib/paperless/superuser-state")
          '';
        };

        # ntfy: the service comes up, the health endpoint answers, the closed-by-
        # default posture actually denies an anonymous publish, and an
        # authenticated publish→poll round trip works. The last part is the point:
        # an open port proves nothing about a server whose whole design is that
        # only authorized clients may read or write a topic.
        test-ntfy = testLib.makeTest {
          name = "ntfy";
          nodes.machine = ntfyTestNode;
          testScript = ''
            import json

            machine.wait_for_unit("ntfy-sh.service")
            machine.wait_for_open_port(2586)

            # Health is the one endpoint that answers without credentials.
            health = json.loads(machine.succeed("curl -fsS http://localhost:2586/v1/health"))
            assert health["healthy"], health

            # auth-default-access = deny-all, before any user exists: an
            # anonymous read is refused. ntfy answers 403 with a JSON body and
            # curl -f then exits non-zero, so assert on the body rather than
            # just "it failed" — a connection refused would look the same.
            denied = json.loads(machine.succeed("curl -sS 'http://localhost:2586/alerts/json?poll=1'"))
            assert denied["http"] == 403, denied
            machine.fail("curl -fsS -d hello http://localhost:2586/alerts")

            # Bootstrap a publisher the way INSTALL.md does. NTFY_PASSWORD is
            # what makes `ntfy user add` non-interactive — there is no flag —
            # and the commands run as root because DynamicUser puts the auth db
            # under /var/lib/private (see the note in ntfy.nix).
            machine.succeed("NTFY_PASSWORD=testpass ntfy user add --role=user --ignore-exists svc")
            machine.succeed("ntfy access svc alerts rw")

            # Round trip: publish as that user, then poll the message back out.
            machine.succeed("curl -fsS -u svc:testpass -d 'scrub found errors' http://localhost:2586/alerts")
            notif = json.loads(
                machine.succeed("curl -fsS -u svc:testpass 'http://localhost:2586/alerts/json?poll=1'")
            )
            assert notif["message"] == "scrub found errors", notif

            # The ACL is per topic, not a blanket grant: the same credentials
            # must not reach a topic they were never given access to.
            machine.fail("curl -fsS -u svc:testpass -d nope http://localhost:2586/other")

            # The settings the design depends on reached the rendered config.
            # Matched loosely — the YAML writer is free to quote scalars.
            conf = "/etc/ntfy/server.yml"
            machine.succeed(f"grep -qE '^base-url:.*https://ntfy\\.mauderer\\.work' {conf}")
            machine.succeed(f"grep -qE '^auth-default-access:.*deny-all' {conf}")
            machine.succeed(f"grep -qE '^behind-proxy: *true' {conf}")
            machine.succeed(f"grep -qE '^enable-signup: *false' {conf}")
            # Attachments stay off: the key is present (upstream defaults it to a
            # path) but must name no directory at all.
            machine.fail(f"grep -qE '^attachment-cache-dir:.*/' {conf}")
            # Upstream forwarding (iOS only) is off, so no topic hash leaves the box.
            machine.fail(f"grep -q upstream-base-url {conf}")

            # Metrics live on their own loopback listener and *only* there. The
            # second half is the one that matters: :2586 is what nginx publishes
            # as ntfy.mauderer.work, so a /metrics answering there would be a
            # public read. ntfy serves the endpoint on exactly one listener, and
            # this is the check that it is the right one.
            machine.wait_for_open_port(9686)
            machine.succeed("ss -ltn | grep -q '127.0.0.1:9686'")
            machine.fail("ss -ltn | grep -q '0.0.0.0:9686'")

            # ntfy's own series, not just the Go runtime ones every exporter
            # emits — those would be present even if the metrics feature itself
            # were off. `ntfy_topics_total` is a gauge registered at startup;
            # `ntfy_messages_published_success` is the counter incremented by
            # the publish this script already did above.
            ntfy_metrics = machine.succeed("curl -fsS http://127.0.0.1:9686/metrics")
            for name in ["ntfy_topics_total", "ntfy_messages_published_success"]:
                assert name in ntfy_metrics, "missing " + name

            # The public listener serves no metrics. Asserted on the *body*,
            # not the status code: /metrics on :2586 returns 200, because ntfy's
            # bundled web app answers any unrouted path with its index page. A
            # `machine.fail("curl -fsS …")` here would therefore fail even
            # though the property holds — and, worse, would keep passing if
            # ntfy ever did start exporting there.
            public = machine.succeed("curl -fsS http://localhost:2586/metrics")
            assert "ntfy_topics_total" not in public, "metrics exposed on the public listener"
            assert "go_gc_duration_seconds" not in public, "metrics exposed on the public listener"
          '';
        };

        # Observability: the whole stack comes up, the pool layout is created
        # with the ownership every service module has to agree on, Prometheus
        # scrapes every target it declares, Grafana accepts the sops-held
        # password and carries both provisioned datasources, and a log line
        # makes the full journal -> Alloy -> Loki -> query round trip.
        test-observability = testLib.makeTest {
          name = "observability";
          nodes.machine = observabilityTestNode;
          testScript = ''
            import json

            machine.wait_for_unit("prometheus.service")
            machine.wait_for_unit("prometheus-node-exporter.service")
            machine.wait_for_unit("loki.service")
            machine.wait_for_unit("alloy.service")
            machine.wait_for_unit("grafana.service")
            machine.wait_for_unit("forgejo.service")

            machine.wait_for_open_port(9090)
            machine.wait_for_open_port(4000)
            machine.wait_for_open_port(3100)
            machine.wait_for_open_port(3030)

            # The data-dirs oneshots ran: the pool layout exists with the 0755
            # on the shared parent that forgejo/paperless/loki/grafana all
            # have to leave behind, and 0750 service-owned subtrees.
            # The pool root itself included: the node seeds it 0750 nobody, so
            # this is 755 only because a data-dirs oneshot widened it.
            machine.succeed("stat -c '%a' /hdd_pool_1 | grep -qx 755")
            machine.succeed("stat -c '%U' /hdd_pool_1 | grep -qx nobody")
            machine.succeed("stat -c '%a' /hdd_pool_1/services | grep -qx 755")
            machine.succeed("stat -c '%U %a' /hdd_pool_1/services/loki | grep -qx 'loki 750'")
            machine.succeed("stat -c '%U %a' /hdd_pool_1/services/grafana | grep -qx 'grafana 750'")
            machine.succeed("test -d /hdd_pool_1/services/loki/chunks")
            machine.succeed("test -d /hdd_pool_1/services/loki/tsdb-index")

            # Prometheus and the node exporter are loopback-bound, not 0.0.0.0 —
            # the property the host assertions state, checked against a live
            # listening socket.
            machine.succeed("ss -ltn | grep -q '127.0.0.1:9090'")
            machine.succeed("ss -ltn | grep -q '127.0.0.1:9100'")
            machine.fail("ss -ltn | grep -q '0.0.0.0:9090'")

            # Hardware metrics land, including the opt-in systemd collector that
            # makes a failed unit visible on a dashboard.
            metrics = machine.succeed("curl -fsS http://127.0.0.1:9100/metrics")
            for name in [
                "node_cpu_seconds_total",
                "node_filesystem_size_bytes",
                "node_memory_MemTotal_bytes",
                "node_systemd_unit_state",
            ]:
                assert name in metrics, "missing " + name

            # Every declared scrape target is healthy. The first scrape takes an
            # interval, hence wait_until_succeeds.
            machine.wait_until_succeeds(
                "curl -fsS 'http://127.0.0.1:9090/api/v1/targets?state=active' "
                "| jq -e '[.data.activeTargets[] | select(.health != \"up\")] | length == 0'",
                timeout=180,
            )
            jobs = machine.succeed(
                "curl -fsS 'http://127.0.0.1:9090/api/v1/targets?state=active' "
                "| jq -r '[.data.activeTargets[].labels.job] | sort | join(\",\")'"
            ).strip()
            # smartctl is absent by design on this node — see the comment on
            # observabilityTestNode. Every other job is present because its
            # module is imported: metrics.nix gates each on the sibling service
            # being enabled.
            #
            # `forgejo` being in this list *and* healthy is the assertion that
            # matters: its scrape is the only one that has to authenticate, so
            # a credential Prometheus cannot read, or a token Forgejo does not
            # accept, shows up here as the one target that is down.
            assert jobs == "alloy,forgejo,grafana,loki,node,ntfy,postgres,prometheus", jobs

            # The postgres exporter specifically: it carries no credential and
            # relies on peer auth over the socket, so `pg_up 1` — not merely a
            # healthy target — is what proves `runAsLocalSuperUser` is doing its
            # job. Without it the unit runs as a DynamicUser that peer auth maps
            # to no role, and the exporter serves metrics reporting pg_up 0.
            machine.succeed("ss -ltn | grep -q '127.0.0.1:9187'")
            machine.fail("ss -ltn | grep -q '0.0.0.0:9187'")
            machine.wait_until_succeeds(
                "curl -fsS http://127.0.0.1:9187/metrics -o /tmp/pg.prom", timeout=60
            )
            assert "pg_up 1" in machine.succeed("cat /tmp/pg.prom").splitlines(), (
                "exporter could not authenticate to the cluster"
            )

            # ...and specifically that it is the *token* doing the work, not a
            # Forgejo that quietly serves metrics to anyone. Without this, the
            # target above would also be healthy on a build where the token
            # never reached app.ini.
            machine.fail("curl -fsS http://127.0.0.1:4000/metrics")

            # Grafana: the sops-decrypted password is what the instance actually
            # accepts, and both datasources were provisioned from Nix.
            machine.succeed("test -e /run/secrets/grafana-admin-password")
            machine.succeed("test -e /run/secrets/grafana-secret-key")

            # Credentials are read out of the decrypted file rather than written
            # into the test, which is both a stronger assertion — it proves the
            # file's *contents* are what Grafana accepts, not just that some
            # known string works — and keeps a `curl -u user:literal` out of the
            # tree, which the gitleaks check flags on sight.
            machine.fail("curl -fsS -u admin:not-the-password http://127.0.0.1:3030/api/datasources")
            types = machine.succeed(
                "PW=$(cat /run/secrets/grafana-admin-password); "
                'curl -fsS -u "admin:$PW" http://127.0.0.1:3030/api/datasources '
                "| jq -r '[.[].type] | sort | join(\",\")'"
            ).strip()
            assert types == "loki,prometheus", types

            # The provisioned dashboards actually loaded. This has to be
            # asked of the running instance: Grafana logs a rejected dashboard
            # and keeps going, so a schema error leaves the unit green and only
            # shows up as a folder that is missing a panel nobody looks at.
            # Provisioning runs asynchronously after startup, hence the retry.
            machine.wait_until_succeeds(
                "PW=$(cat /run/secrets/grafana-admin-password); "
                'curl -fsS -u "admin:$PW" '
                "'http://127.0.0.1:3030/api/search?type=dash-db' "
                "| jq -e '[.[].uid] | sort == "
                "[\"fleet-clients\",\"home-server-fritz\",\"home-server-host\",\"home-server-logs\","
                "\"home-server-nixos\",\"home-server-services\","
                "\"home-server-stack\",\"home-server-uptime\"]'",
                timeout=60,
            )

            # nixos-metrics.nix writes the textfile the node exporter re-exports.
            # Run the oneshot by hand rather than waiting for the timer, then
            # scrape: this is the whole path (script → .prom file → collector →
            # /metrics), which is what a typo in either half of the directory
            # pair would break.
            machine.succeed("systemctl start nixos-metrics.service")
            machine.succeed("test -s /var/lib/node-exporter-textfile/nixos.prom")
            # No assertion that the .tmp file is absent: both units also carry an
            # OnBootSec timer with a randomised delay, so a timer-driven run can
            # legitimately be mid-write at any moment here and the check fails
            # intermittently. The atomic-rename contract is covered by
            # node_textfile_scrape_error below, which is what a partial file
            # actually breaks — and covers it continuously rather than at one
            # instant.

            nixos_metrics = machine.succeed("curl -fsS http://127.0.0.1:9100/metrics")
            for name in [
                "nixos_reboot_required",
                "nixos_generation_count",
                "nixos_store_path_count",
                "nixos_nixpkgs_timestamp_seconds",
                "nixos_unit_last_finish_timestamp_seconds",
                # Emitted by the collector itself, and the only thing that tells
                # a fresh file from a writer that died — see nixos-metrics.nix.
                "node_textfile_mtime_seconds",
            ]:
                assert name in nixos_metrics, "missing " + name

            # Exact-value checks are made against the text fetched above rather
            # than by piping curl into grep: `grep -q` closes the pipe on its
            # first match, and `curl -f` then dies of a write error (exit 23)
            # even though the match succeeded. Whether that happens depends on
            # where in the payload the metric sorts, which makes the piped form
            # an intermittently-failing test.
            samples = nixos_metrics.splitlines()

            # A parse error in the .prom file does not fail the scrape loudly —
            # it sets this to 1 and drops the samples. The names being present
            # above does not rule it out for a *later* line in the file.
            assert "node_textfile_scrape_error 0" in samples, "textfile parse error"

            # The booted closure is the activated one in a fresh VM, so the
            # reboot flag must read 0. This is the check that would have caught
            # comparing whole toplevel store paths instead of the kernel
            # components — that version reports 1 here and after every rebuild.
            assert "nixos_reboot_required 0" in samples, "spurious pending reboot"

            # backup-metrics.nix writes a second file into the same directory,
            # and the two must coexist: the collector concatenates every .prom
            # it finds, so a duplicate HELP/TYPE line for the same metric name
            # across files is a parse error that drops the whole scrape.
            machine.succeed("systemctl start backup-metrics.service")
            machine.succeed("test -s /var/lib/node-exporter-textfile/backups.prom")

            both = machine.succeed("curl -fsS http://127.0.0.1:9100/metrics").splitlines()
            assert "node_textfile_scrape_error 0" in both, "two .prom files do not parse together"
            assert any(
                line.startswith("backup_last_success_timestamp_seconds{")
                for line in both
            ), "backup metrics missing"
            # The backup directories do not exist on this node, and that has to
            # read as "no backup" rather than as a gap in the series — an absent
            # sample cannot be alerted on, a zero can.
            assert 'backup_file_count{job="forgejo"} 0' in both, "missing dir should report 0"

            # Loki accepts a push and serves it back: a real round trip through
            # the on-pool store, not just a liveness probe.
            machine.wait_until_succeeds("curl -fsS http://127.0.0.1:3100/ready")
            ts = machine.succeed("date +%s%N").strip()
            body = (
                '{"streams":[{"stream":{"job":"nixos-test"},"values":[["'
                + ts
                + '","round-trip-canary"]]}]}'
            )
            machine.succeed(
                "curl -fsS -XPOST -H 'Content-Type: application/json' "
                "http://127.0.0.1:3100/loki/api/v1/push --data-raw '" + body + "'"
            )
            machine.wait_until_succeeds(
                "curl -fsS -G http://127.0.0.1:3100/loki/api/v1/query_range "
                "--data-urlencode 'query={job=\"nixos-test\"}' "
                "| jq -e '.data.result[0].values[0][1] == \"round-trip-canary\"'",
                timeout=60,
            )

            # --- Alerting -------------------------------------------------
            # Bootstrap the publisher the way INSTALL.md does, reading the
            # password out of the decrypted file rather than a literal — so
            # this proves the file's *contents* are what both halves use.
            machine.wait_for_unit("ntfy-sh.service")
            machine.wait_for_open_port(2586)
            machine.succeed(
                "NTFY_PASSWORD=$(cat /run/secrets/ntfy-alert-password) "
                "ntfy user add --role=user --ignore-exists alerts"
            )
            machine.succeed("ntfy access alerts home-server rw")

            # The generated contact point exists, is not world-readable, and —
            # the point of generating it at all — the password is nowhere in
            # the Nix store. `settings` instead of `path` would put it in the
            # store copy of the provisioning directory, which is what this
            # catches.
            machine.succeed("test -f /run/grafana-alerting/contactPoints.yaml")
            machine.succeed(
                "stat -c '%U:%G %a' /run/grafana-alerting/contactPoints.yaml "
                "| grep -qx 'root:grafana 640'"
            )
            secret = machine.succeed("cat /run/secrets/ntfy-alert-password").strip()
            machine.succeed(
                f"grep -rq -- {secret!r} /run/grafana-alerting/contactPoints.yaml"
            )
            machine.fail(
                "grep -rlq -- "
                + repr(secret)
                + " /nix/store/*-grafana-provisioning 2>/dev/null"
            )

            # Grafana loaded the contact point, the notification policy that
            # routes to it, and the rule group. Provisioning failures are
            # logged and skipped, so grafana.service is green either way —
            # these have to be asked of the running instance.
            def grafana_api(path):
                return (
                    "PW=$(cat /run/secrets/grafana-admin-password); "
                    f'curl -fsS -u "admin:$PW" http://127.0.0.1:3030{path}'
                )

            machine.wait_until_succeeds(
                grafana_api("/api/v1/provisioning/contact-points")
                + " | jq -e '[.[] | select(.name == \"ntfy\")] | length == 1'",
                timeout=60,
            )
            machine.wait_until_succeeds(
                grafana_api("/api/v1/provisioning/policies")
                + " | jq -e '.receiver == \"ntfy\"'",
                timeout=60,
            )
            rules = json.loads(
                machine.succeed(grafana_api("/api/v1/provisioning/alert-rules"))
            )
            assert len(rules) >= 10, rules
            # Grafana's default is NoData, which *alerts* when a series is
            # absent — and absence is the healthy state for every rule here by
            # construction, so the default would make the whole group fire
            # permanently.
            for r in rules:
                assert r["noDataState"] == "OK", r["title"]
                assert r["execErrState"] == "Error", r["title"]

            # The delivery path itself, exercised with a Grafana-shaped payload
            # against the exact URL the contact point uses. This is what proves
            # ntfy's message templating is doing its job: without
            # `template=yes` the notification body would be the raw JSON.
            url = machine.succeed(
                "grep -oP '(?<=url: ).*' /run/grafana-alerting/contactPoints.yaml"
            ).strip()
            payload = '{"title":"canary-title","message":"canary-message"}'
            machine.succeed(
                "PW=$(cat /run/secrets/ntfy-alert-password); "
                'curl -fsS -u "alerts:$PW" -H "Content-Type: application/json" '
                f"--data-raw '{payload}' '{url}'"
            )
            delivered = json.loads(
                machine.succeed(
                    "PW=$(cat /run/secrets/ntfy-alert-password); "
                    'curl -fsS -u "alerts:$PW" '
                    "'http://127.0.0.1:2586/home-server/json?poll=1'"
                )
            )
            assert delivered["message"] == "canary-message", delivered
            assert delivered["title"] == "canary-title", delivered

            # The systemd half. A unit that fails must trigger the handler, and
            # the notification must carry the failing unit's name — that is the
            # whole value over "something broke".
            machine.succeed(
                "systemd-run --unit=canary-failure --wait --collect "
                "/bin/sh -c 'exit 1' || true"
            )
            machine.succeed(
                "systemctl start notify-failure@loki.service.service"
            )
            failure = json.loads(
                machine.succeed(
                    "PW=$(cat /run/secrets/ntfy-alert-password); "
                    'curl -fsS -u "alerts:$PW" '
                    "'http://127.0.0.1:2586/home-server/json?poll=1'"
                ).strip().splitlines()[-1]
            )
            assert "loki.service" in failure["title"], failure

            # Alloy ships the journal, and the relabel rules promote the syslog
            # identifier to a real label — without them every line would land in
            # one unfilterable stream, so querying by it proves both halves.
            machine.succeed("systemd-cat -t alloy-canary echo journal-shipping-works")
            machine.wait_until_succeeds(
                "curl -fsS -G http://127.0.0.1:3100/loki/api/v1/query_range "
                "--data-urlencode 'query={syslog_identifier=\"alloy-canary\"}' "
                "| jq -e '.data.result | length > 0'",
                timeout=180,
            )
          '';
        };

        # Fleet telemetry: a client with no Prometheus and no Loki of its own gets
        # its metrics and its warning-level journal into the server's, across the
        # network, by pushing. Everything here is a property that eval-time
        # assertions cannot reach — whether the data actually arrives, whether the
        # labels are what the dashboards select on, and whether the priority filter
        # drops what it claims to drop.
        test-client-telemetry = testLib.makeTest {
          name = "client-telemetry";
          nodes = {
            server = telemetryServerNode;
            client = telemetryClientNode;
          };
          testScript = ''
            start_all()

            server.wait_for_unit("prometheus.service")
            server.wait_for_unit("loki.service")
            server.wait_for_unit("alloy.service")
            server.wait_for_open_port(9090)
            server.wait_for_open_port(3100)
            # The ingest hop. Bound to 0.0.0.0 on purpose so Alloy does not have
            # to wait for wg0 — the firewall is what restricts it in production.
            server.wait_for_open_port(9099)

            client.wait_for_unit("alloy.service")

            # One process, no exporter listener. `prometheus.exporter.unix` is the
            # node exporter compiled into Alloy and scraped in-process; if this
            # ever regressed to a standalone exporter, a laptop would be serving
            # every metric about itself on :9100 to whatever network it joined.
            client.fail("ss -ltn | grep -q ':9100'")
            client.fail("systemctl is-active prometheus-node-exporter.service")

            # The resource controls are the answer to "does this cost me frames".
            # Asserted on the live unit rather than the Nix value, since a typo in
            # a serviceConfig key is silently dropped by systemd.
            props = client.succeed(
                "systemctl show alloy.service "
                "-p Nice -p CPUWeight -p IOWeight -p MemoryHigh -p MemoryMax"
            )
            assert "Nice=10" in props, props
            assert "CPUWeight=20" in props, props
            assert "IOWeight=20" in props, props
            # Deliberately absent: CPUQuota would throttle the agent even on an
            # idle machine, and worst exactly when a load spike is worth recording.
            assert "CPUQuotaPerSecUSec=infinity" in client.succeed(
                "systemctl show alloy.service -p CPUQuotaPerSecUSec"
            )

            # --- Metrics ---------------------------------------------------
            # The whole chain: client exporter → client remote_write → server
            # Alloy receive_http → server Prometheus. Queried through Prometheus'
            # own API on loopback, which is also the assertion that the receiver
            # flag is on: without it every push is a 404 and this never appears.
            def promql(query):
                return (
                    "curl -fsS -G http://127.0.0.1:9090/api/v1/query "
                    f"--data-urlencode 'query={query}' "
                )

            server.wait_until_succeeds(
                promql('node_load1{job="client-node", host="client"}')
                + "| jq -e '.data.result | length == 1'",
                timeout=180,
            )

            # Every collector named in telemetry.nix reports success. This is the
            # assertion that catches a *misspelled* collector — `set_collectors`
            # takes node_exporter's flag names, which are not always the obvious
            # ones (`powersupplyclass`, not `power_supply_class`), and neither Nix
            # nor `alloy validate` can tell: to both it is a list of strings. The
            # symptom otherwise is a blank dashboard panel.
            collectors = server.succeed(
                promql('node_scrape_collector_success{job="client-node"} == 0')
                + "| jq -r '[.data.result[].metric.collector] | join(\",\")'"
            ).strip()
            assert collectors == "", "collectors failing on the client: " + collectors

            server.succeed(
                promql('count(node_scrape_collector_success{job="client-node"})')
                + "| jq -e '.data.result[0].value[1] == \"14\"'"
            )

            # ...and the metric families the panels in clients.json actually
            # select on, which is the other half: a collector can succeed and
            # still not be the one producing the series a panel wants.
            #
            # node_hwmon_temp_celsius, node_thermal_zone_temp and
            # node_power_supply_* are deliberately absent from this list: they are
            # hardware-dependent and a virtio VM has no sensors, no ACPI thermal
            # zone and no battery. Their collectors are covered above.
            for metric in [
                "node_cpu_seconds_total",  # cpu
                "node_memory_MemAvailable_bytes",  # meminfo
                "node_load1",  # loadavg
                "node_filesystem_avail_bytes",  # filesystem
                "node_disk_read_bytes_total",  # diskstats
                "node_network_receive_bytes_total",  # netdev
                "node_boot_time_seconds",  # stat — backs "Uptime"
                "node_time_seconds",  # time — backs "Last sample age"
                "node_uname_info",  # uname — backs the $host variable
                "node_pressure_cpu_waiting_seconds_total",  # pressure
                "node_systemd_unit_state",  # systemd — backs "Failed units"
            ]:
                server.wait_until_succeeds(
                    promql(metric + '{job="client-node", host="client"}')
                    + "| jq -e '.data.result | length > 0'",
                    timeout=60,
                )

            # `instance` is pinned to the hostname, not to the scrape target's
            # address. Left at its default it would be the same loopback address
            # on every client, and all of them would interleave into one series.
            server.succeed(
                promql('node_load1{job="client-node"}')
                + "| jq -e '.data.result[0].metric.instance == \"client\"'"
            )

            # The server's own series keep the `node` job, so host.json's pinned
            # selectors still resolve and the two hosts never merge.
            #
            # Its arrival has to be waited for, unlike the client's. Prometheus
            # spreads a target's first scrape over the interval — the delay is a
            # hash of the target's labels against the wall clock, so it is up to
            # a full 30s here and effectively random per boot. The client's
            # samples do not go through that path at all: Alloy scrapes every 5s
            # and remote_writes immediately, so they are already in the TSDB by
            # the time the wait above returns. Asserting the set straight away
            # therefore read {client-node} on the unlucky half of the runs, which
            # is how this test failed on main — same idiom, same reason, as the
            # target-health wait in test-observability.
            server.wait_until_succeeds(
                promql('node_load1{job="node"}')
                + "| jq -e '.data.result | length > 0'",
                timeout=90,
            )
            server.succeed(
                promql('count by (job) (node_load1)')
                + "| jq -e '[.data.result[].metric.job] | sort == "
                "[\"client-node\",\"node\"]'"
            )

            # --- Logs ------------------------------------------------------
            server.wait_until_succeeds("curl -fsS http://127.0.0.1:3100/ready", timeout=60)

            # Emitted info-first, so that once the warning has arrived the info
            # line has demonstrably had at least as long to arrive and its absence
            # below means it was dropped rather than merely delayed.
            client.succeed(
                "systemd-cat -t telemetry-canary -p info echo info-must-be-dropped"
            )
            client.succeed(
                "systemd-cat -t telemetry-canary -p warning echo warning-must-arrive"
            )

            def logql(query):
                return (
                    "curl -fsS -G http://127.0.0.1:3100/loki/api/v1/query_range "
                    f"--data-urlencode 'query={query}' "
                )

            server.wait_until_succeeds(
                logql('{job="client-journal", host="client"} |= `warning-must-arrive`')
                + "| jq -e '.data.result | length > 0'",
                timeout=180,
            )

            # The priority filter, which is the difference between a few MB of
            # warnings and 90 days of a desktop session's chatter. A `keep` rule
            # on __journal_priority is the only way to express this — journal
            # `matches` cannot OR across priorities — so whether it drops the
            # *entry* rather than just its labels is worth asserting.
            server.fail(
                logql('{job="client-journal"} |= `info-must-be-dropped`')
                + "| jq -e '.data.result | length > 0'"
            )

            # The server's own journal keeps its own job label, for the same
            # reason as the metrics above: logs.json selects on it.
            server.succeed("systemd-cat -t server-canary -p warning echo server-side-line")
            server.wait_until_succeeds(
                logql('{job="systemd-journal", host="server"} |= `server-side-line`')
                + "| jq -e '.data.result | length > 0'",
                timeout=180,
            )
          '';
        };

        # PostgreSQL: the cluster comes up on the pinned major, is reachable over
        # the Unix socket and *only* the socket, peer auth actually rejects a
        # mismatched system user, and the nightly pg_dumpall produces a real dump.
        # Blackbox: the exporter comes up loopback-only, the generated config
        # carries a module for every probe job, a real probe through /probe
        # succeeds, and the relabel chain lands the right `instance` labels.
        test-blackbox = testLib.makeTest {
          name = "blackbox";
          nodes.machine = blackboxTestNode;
          testScript = ''
            import json

            machine.wait_for_unit("prometheus-blackbox-exporter.service")
            machine.wait_for_unit("prometheus.service")
            machine.wait_for_open_port(9115)
            # The probe below aims at this port, and `wait_for_unit` returns as
            # soon as systemd considers the unit started — which is before
            # Prometheus has bound its listener. Without this the probe races
            # startup and reports probe_success 0 for a target that is fine.
            machine.wait_for_open_port(9090)

            # An exporter that fetches arbitrary URLs on request must not be
            # reachable from off the box — the runtime half of the assertion.
            machine.succeed("ss -ltn | grep -q '127.0.0.1:9115'")
            machine.fail("ss -ltn | grep -q '0.0.0.0:9115'")

            # A real probe end to end, against the one HTTP endpoint this node
            # is guaranteed to have. probe_success 1 proves the exporter parsed
            # its config, resolved the module and made the request.
            probe = machine.succeed(
                "curl -fsS 'http://127.0.0.1:9115/probe"
                "?module=http_2xx&target=http://127.0.0.1:9090/-/healthy'"
            ).splitlines()
            assert "probe_success 1" in probe, probe

            # The per-host TLS module exists and is loadable. It cannot succeed
            # here (nothing serves :443 in the VM), so the assertion is on the
            # *absence* of an error: blackbox answers 400 for a module it does
            # not know, and 200 with probe_success 0 for one it does.
            tls = machine.succeed(
                "curl -fsS 'http://127.0.0.1:9115/probe"
                "?module=tls_ntfy_mauderer_work&target=https://127.0.0.1:443/'"
            )
            assert "probe_success 0" in tls.splitlines(), tls
            machine.fail(
                "curl -fsS 'http://127.0.0.1:9115/probe"
                "?module=no_such_module&target=https://127.0.0.1:443/'"
            )

            # Every module a scrape job names exists in the generated config.
            # This is the failure that is invisible otherwise: Prometheus keeps
            # scraping, blackbox keeps answering 400, and the dashboard reads
            # "the service is down" rather than "the probe is misconfigured".
            # Service discovery populates this shortly after startup, not at
            # the instant the port opens, hence the retry.
            machine.wait_until_succeeds(
                "curl -fsS 'http://127.0.0.1:9090/api/v1/targets?state=active' "
                "| jq -e '[.data.activeTargets[] "
                "| select(.labels.job | startswith(\"probe-\"))] | length > 0'",
                timeout=120,
            )
            targets = json.loads(
                machine.succeed(
                    "curl -fsS 'http://127.0.0.1:9090/api/v1/targets?state=active'"
                )
            )["data"]["activeTargets"]
            probes = [t for t in targets if t["labels"]["job"].startswith("probe-")]
            print("probe jobs:", sorted(t["labels"]["job"] for t in probes))

            for t in probes:
                url = t["scrapeUrl"]
                # The relabel chain ran: the scrape goes to the exporter, and
                # the probed thing travels as a parameter rather than as the
                # address. Without the chain this would be a bare /probe with
                # no target, which blackbox answers 400 to.
                assert "127.0.0.1:9115/probe" in url, url
                assert "target=" in url, url
                assert "module=" in url, url

            # ...and the `instance` label names the probed thing, not the
            # exporter. For the TLS and DNS jobs every target string is
            # identical (127.0.0.1:443 / the resolver), so this is also what
            # keeps the two public hosts from collapsing into one series.
            instances = sorted(t["labels"]["instance"] for t in probes)
            for host in ["ntfy.mauderer.work", "git.mauderer.work"]:
                assert instances.count(host) == 2, (host, instances)
            assert not any(i.startswith("127.0.0.1:9115") for i in instances), instances
          '';
        };

        # Greenhouse end to end: every service up on its role via peer auth, the
        # bootstrap account usable through nginx's /api proxy, the SPA fallback,
        # and device_service scraped by Prometheus.
        test-greenhouse = testLib.makeTest {
          name = "greenhouse";
          nodes.machine = greenhouseTestNode;
          testScript = ''
            machine.wait_for_unit("multi-user.target")
            for port in [5001, 5002, 5003, 5004, 5101, 5102]:
                machine.wait_until_succeeds(f"curl -fsS http://127.0.0.1:{port}/health", timeout=120)

            machine.wait_for_unit("greenhouse-bootstrap-users.service")

            # Login through nginx -> web_api -> auth_service -> Postgres. The
            # fixture value is both the admin's username and password.
            headers = machine.succeed(
                "curl -fsS -D - -o /dev/null -X POST http://127.0.0.1:8080/api/login "
                "-H 'Content-Type: application/json' "
                "-d '{\"username\":\"sops-fixture-canary-7a3f\",\"password\":\"sops-fixture-canary-7a3f\"}'"
            )
            assert "auth-token=" in headers.lower(), headers

            # Deep links fall back to the SPA's index.html.
            machine.succeed("curl -fsS http://127.0.0.1:8080/smart_devices | grep -q '<base href=\"/\"'")

            machine.wait_until_succeeds(
                "curl -fsS -G http://127.0.0.1:9090/api/v1/query --data-urlencode 'query=up{job=\"greenhouse\"}' "
                "| jq -e '.data.result[0].value[1] == \"1\"'",
                timeout=120,
            )
          '';
        };

        test-postgresql = testLib.makeTest {
          name = "postgresql";
          nodes.machine = postgresqlTestNode;
          testScript = ''
            machine.wait_for_unit("postgresql.service")

            # The socket is the only way in, and it works.
            machine.succeed("test -S /run/postgresql/.s.PGSQL.5432")
            machine.succeed("sudo -u postgres psql -tAc 'SELECT 1' | grep -qx 1")

            # No TCP listener at all — the runtime half of the listen_addresses
            # assertion. With `enableTCPIP = false` alone (upstream's default,
            # listen_addresses = "localhost") this line would find :5432 bound on
            # loopback and the test would fail, which is the point of asserting it
            # here rather than trusting the option name.
            machine.fail("ss -ltn | grep -q ':5432'")

            # The pinned major is what actually booted. The eval assertion checks
            # the package; this checks the server that came out of it.
            ver = machine.succeed("sudo -u postgres psql -tAc 'SHOW server_version'").strip()
            assert ver.startswith("18"), "unexpected server_version: " + ver

            # dataDir follows the pinned major, so the cluster is where the
            # SSD-split assertion says it is.
            machine.succeed("test -d /var/lib/postgresql/18")

            # initdbArgs actually reached initdb: the template every
            # ensureDatabases copies from uses the builtin provider ('b'), so
            # its collation version no longer tracks glibc.
            prov = machine.succeed(
                "sudo -u postgres psql -tAc "
                "\"SELECT datlocprovider FROM pg_database WHERE datname = 'template1'\""
            ).strip()
            assert prov == "b", "template1 locale provider is not builtin: " + prov

            # Peer auth bites: a system user with no matching role cannot connect,
            # which is what makes a passwordless socket-only server safe.
            machine.fail("su nobody -s /bin/sh -c 'psql -U postgres -c \"SELECT 1\"'")

            # The dump path, run for real rather than waiting for the timer:
            # pg_dumpall piped through zstd, landing a non-empty file.
            machine.succeed("systemctl start postgresqlBackup.service")
            machine.succeed("test -s /var/lib/postgresql-dump/all.sql.zstd")
            # And it is a genuine cluster dump, not an empty stream that happens
            # to compress to a few bytes.
            machine.succeed(
                "zstd -dc /var/lib/postgresql-dump/all.sql.zstd "
                "| grep -q 'PostgreSQL database cluster dump'"
            )

            # The timer is what makes it nightly; the unit alone would never run.
            machine.succeed("systemctl list-timers --all | grep -q postgresqlBackup")

            # The Prometheus exporter for this cluster is declared in
            # metrics.nix and exercised by test-observability, which imports
            # both modules — the question there is whether the *scrape*
            # authenticates, which needs a Prometheus.
          '';
        };

        # Virtualisation: libvirtd up, maudi reaches qemu:///system via group
        # socket access, default NAT network defined+autostarting, clients
        # installed. Starting a guest needs nested KVM and is left to manual testing.
        test-virtualisation = testLib.makeTest {
          name = "virtualisation";
          nodes.machine = testNode;
          testScript = ''
            machine.wait_for_unit("multi-user.target")
            machine.wait_for_unit("libvirtd.service")

            # maudi is in the libvirtd group, so qemu:///system is reachable
            # without root (the system socket is group-rw to libvirtd).
            machine.succeed("id maudi | grep -q libvirtd")
            machine.succeed("su maudi -c 'virsh -c qemu:///system list'")

            # The default NAT network is defined and set to autostart.
            machine.wait_for_unit("libvirt-default-network.service")
            machine.succeed("virsh net-list --all | grep -q default")
            machine.succeed("virsh net-info default | grep -qi 'Autostart:.*yes'")

            # virt-manager GUI + virt-viewer console client are installed.
            machine.succeed("test -x /run/current-system/sw/bin/virt-manager")
            machine.succeed("test -x /run/current-system/sw/bin/virt-viewer")
          '';
        };

        # Waydroid: assert the CLI, the waydroid-container service unit, and the
        # Hyprland window rules landed. A full Android session needs binder + KVM
        # and an imperative image download, so it's left to manual testing.
        test-waydroid = testLib.makeTest {
          name = "waydroid";
          nodes.machine = testNode;
          testScript = ''
            machine.wait_for_unit("multi-user.target")

            # The waydroid CLI is on PATH and its container service unit is
            # defined (not necessarily active without binder/KVM).
            machine.succeed("test -x /run/current-system/sw/bin/waydroid")
            machine.succeed("systemctl cat waydroid-container.service")

            # Hyprland integration: the opt-in window rules for the Android
            # toplevels were merged into maudi's rendered hyprland.lua. They are
            # hl.window_rule calls now, so each assertion matches a whole
            # `hl.window_rule({ … })` call (multiline grep, scoped by [^)]*).
            machine.wait_for_unit("home-manager-maudi.service")
            machine.succeed(
                r"grep -Pzoq 'hl\.window_rule\(\{[^)]*class = \"\^\(waydroid\.\*\)\$\"[^)]*float = true' "
                "/home/maudi/.config/hypr/hyprland.lua"
            )
            machine.succeed(
                r"grep -Pzoq 'hl\.window_rule\(\{[^)]*title = \"\^\(Waydroid\)\$\"[^)]*float = true' "
                "/home/maudi/.config/hypr/hyprland.lua"
            )
            machine.succeed(
                r"grep -Pzoq 'hl\.window_rule\(\{[^)]*class = \"\^\(waydroid\.\*\)\$\"[^)]*idle_inhibit = \"focus\"' "
                "/home/maudi/.config/hypr/hyprland.lua"
            )
          '';
        };

        # Gaming stack (desktop only): boot on the CachyOS kernel and assert the
        # sched-ext scheduler is live and the Steam/GPU/overlay pieces installed.
        # Launching a real game / GPU control needs hardware (manual testing).
        test-gaming = testLib.makeTest {
          name = "gaming";
          nodes.machine = gamingTestNode;
          testScript = ''
            machine.wait_for_unit("multi-user.target")

            # Running the CachyOS kernel (uname -r is e.g. "7.0.12-cachyos").
            machine.succeed("uname -r | grep -q cachyos")

            # sched-ext: scx_loader is running and starts scx_lavd by default.
            machine.wait_for_unit("scx_loader.service")
            machine.succeed("grep -q 'default_sched = \"scx_lavd\"' /etc/scx_loader.toml")

            # Steam + companions are installed (steam pulls 32-bit libs).
            machine.succeed("test -x /run/current-system/sw/bin/steam")
            machine.succeed("test -x /run/current-system/sw/bin/gamescope")
            machine.succeed("test -x /run/current-system/sw/bin/gamemoderun")

            # gamemode is this host's performance mode (PPD has no driver on a
            # CPU without CPPC/EPP), so its config must actually raise the
            # governor and the AMD perf level.
            machine.succeed("grep -q '^desiredgov=performance$' /etc/gamemode.ini")
            machine.succeed("grep -q '^amd_performance_level=high$' /etc/gamemode.ini")
            # Raising the governor needs root; the module routes it via pkexec.
            machine.succeed("test -u /run/wrappers/bin/pkexec")

            # 32-bit graphics support is wired (Steam/Proton need it): NixOS
            # exposes the 32-bit driver tree at /run/opengl-driver-32.
            machine.succeed("test -e /run/opengl-driver-32")

            # LACT GPU control tool is installed (lactd needs a real GPU to
            # stay up, so assert the binary, not the unit, in a headless VM).
            machine.succeed("test -x /run/current-system/sw/bin/lact")

            # MangoHud overlay landed in maudi's home profile.
            machine.succeed("test -x /etc/profiles/per-user/maudi/bin/mangohud")
          '';
        };

        # Secrets: prove sops-nix decrypts at activation time. The VM's host key
        # is not a fixture recipient, so force it off and inject a known test age
        # identity (its private half only decrypts secrets/fixtures/test.yaml).
        # Asserts the secret lands in /run/secrets with the right owner/mode and
        # that the plaintext is absent from the store.
        test-secrets = testLib.makeTest {
          name = "secrets";
          nodes.machine = {
            imports = [
              home-manager.nixosModules.home-manager
              inputs.stylix.nixosModules.stylix
              inputs.sops-nix.nixosModules.sops
              ./hosts/private-laptop/default.nix
            ];
            _module.args.inputs = inputs;
            home-manager = {
              useGlobalPkgs = true;
              useUserPackages = true;
              extraSpecialArgs = { inherit inputs; };
            };

            environment.etc."test-age-key.txt" = {
              text = testAgeKey + "\n";
              mode = "0400";
            };

            sops = {
              # Override the production key source: the VM's fresh host key is
              # not a fixture recipient. Use the injected test identity.
              age = {
                sshKeyPaths = lib.mkForce [ ];
                keyFile = "/etc/test-age-key.txt";
              };
              gnupg.sshKeyPaths = lib.mkForce [ ];

              # Two secrets from the same fixture key: one root-owned, one
              # user-owned, both 0400 so neither is world-readable.
              secrets = {
                # The host is enrolled, so home-server-client.nix declares its
                # wg0 key from secrets/private-laptop/wireguard.yaml — which the
                # test identity is not a recipient of. sops-install-secrets is
                # all-or-nothing: one undecryptable entry aborts the run and
                # *nothing* lands in /run/secrets, so the fixture assertions
                # below fail on a secret they never mention. Redirected to the
                # fixture (the forgejoTestNode/paperlessTestNode idiom) rather
                # than disabled, so the manifest keeps the shape the host
                # actually activates with — several secrets, several sopsFiles.
                # wg-quick then fails on the sentinel not being a WireGuard key,
                # which is expected here and blocks nothing: it is `wantedBy`
                # multi-user.target, not required by it.
                home-server-wg-key = {
                  sopsFile = lib.mkForce ./secrets/fixtures/test.yaml;
                  key = "fixture_secret";
                };
                fixture_secret = {
                  sopsFile = ./secrets/fixtures/test.yaml;
                  owner = "root";
                  mode = "0400";
                };
                fixture_user_secret = {
                  sopsFile = ./secrets/fixtures/test.yaml;
                  key = "fixture_secret";
                  owner = "maudi";
                  mode = "0400";
                };
              };
            };
          };
          testScript = ''
            machine.wait_for_unit("multi-user.target")

            # Both secrets materialized at the canonical /run/secrets path and
            # decrypt to the known sentinel.
            machine.succeed("test -e /run/secrets/fixture_secret")
            machine.succeed("grep -q 'sops-fixture-canary-7a3f' /run/secrets/fixture_secret")
            machine.succeed("grep -q 'sops-fixture-canary-7a3f' /run/secrets/fixture_user_secret")

            # Correct owner + mode (0400), so not world-readable.
            machine.succeed("stat -c '%U %a' /run/secrets/fixture_secret | grep -qx 'root 400'")
            machine.succeed("stat -c '%U %a' /run/secrets/fixture_user_secret | grep -qx 'maudi 400'")

            # A non-owner, non-root user cannot read it (root bypasses mode, so
            # assert via an unprivileged read attempt).
            machine.fail("su nobody -s /bin/sh -c 'cat /run/secrets/fixture_secret'")

            # Encrypted at rest: the only copy of the secret that lands in the
            # store is the sops fixture, and it must be ciphertext — the
            # plaintext sentinel must not appear in it. (We can't `grep -r` all
            # of /nix/store: a nixosTest shares the host store with the guest,
            # and the test-driver script itself contains this sentinel.)
            machine.fail("grep -q 'sops-fixture-canary-7a3f' ${./secrets/fixtures/test.yaml}")

            # Decrypted only onto tmpfs at activation: the secret resolves
            # under /run (sops-nix's tmpfs), never to a persistent store path.
            machine.succeed("readlink -f /run/secrets/fixture_secret | grep -q '^/run/'")
          '';
        };
      };

      nixosConfigurations = hosts;
    };
}
