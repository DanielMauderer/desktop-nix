# desktop

The NixOS side of the Hyprland desktop — imported by every workstation host. The
per-user Hyprland + Noctalia shell config lives in `modules/home/desktop` and is
wired in by `./home.nix`.

| File          | Configures                                                       |
|---------------|-----------------------------------------------------------------|
| `hyprland.nix`| The Hyprland Wayland session (from the upstream flake), portals, polkit agent, udisks2 (for udiskie). |
| `greetd.nix`  | greetd greeter that launches the Hyprland session.              |
| `packages.nix`| System-level desktop packages.                                  |
| `printing.nix`| CUPS + ipp-usb + Avahi — driverless printing for USB and network printers. |
| `theming.nix` | stylix — palette derived from `wallpaper.png` at build time.    |
| `home.nix`    | Wires the `modules/home/desktop` home-manager module for `maudi`. |
