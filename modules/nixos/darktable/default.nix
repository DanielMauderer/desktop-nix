# darktable + GIMP — photo editing, opt-in per host.
#
# Imported only from the hosts that want it — private-laptop and desktop — and
# NOT from modules/nixos/base and NOT by work-laptop.
{ pkgs, ... }:
{
  home-manager.users.maudi.home.packages = [
    # withAi builds against onnxruntime: AI masks/denoise + the "AI" prefs tab.
    (pkgs.darktable.override { withAi = true; })
    (pkgs.gimp-with-plugins.override { plugins = [ pkgs.gimpPlugins.resynthesizer ]; })
  ];
}
