{
  inputs,
  pkgs,
  lib,
  ...
}:
let
  # Every merle extension (merle-photo's RAW_EXTENSIONS + RASTER_EXTENSIONS)
  # that shared-mime-info knows; arq, crm, ori and pam have no MIME type.
  merleMimeTypes = [
    "image/x-hasselblad-3fr"
    "image/x-sony-arw"
    "image/x-canon-cr2"
    "image/x-canon-cr3"
    "image/x-adobe-dng"
    "image/x-hasselblad-fff"
    "image/x-nikon-nef"
    "image/x-nikon-nrw"
    "image/x-olympus-orf"
    "image/x-pentax-pef"
    "image/x-fuji-raf"
    "image/x-panasonic-rw2"
    "image/x-sinar-sti"
    "image/bmp"
    "image/vnd.ms-dds"
    "image/x-farbfeld"
    "image/vnd.microsoft.icon"
    "image/jpeg"
    "image/x-portable-bitmap"
    "image/x-portable-graymap"
    "image/x-portable-anymap"
    "image/x-portable-pixmap"
    "image/png"
    "image/qoi"
    "image/x-tga"
    "image/tiff"
    "image/webp"
  ];
in
{
  # Single authoritative unfree allow-list (only one may be defined per host).
  # Listing steam here only permits it — nothing installs it on the laptops.
  # The predicate is asked about every derivation, so wrapper packages need
  # their `-unwrapped` (and friends) listed too, not just the wrapper's name.
  nixpkgs.config.allowUnfreePredicate =
    pkg:
    builtins.elem (lib.getName pkg) [
      "spotify"
      "claude-code"
      "discord"
      "discord-unwrapped"
      "steam"
      "steam-unwrapped"
      "steam-original"
      "steam-run"
    ];

  home-manager.users.maudi = {
    home.packages = [
      pkgs.spotify
      inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.twilight
      pkgs.mpv
      pkgs.imv
      pkgs.zathura
      inputs.merle.packages.${pkgs.stdenv.hostPlatform.system}.default
      pkgs.imhex
    ];

    xdg = {
      # merle ships no .desktop file. merle-view takes exactly one path, hence %f.
      desktopEntries.merle-view = {
        name = "merle";
        genericName = "Photo Viewer";
        exec = "merle-view %f";
        terminal = false;
        categories = [
          "Graphics"
          "Viewer"
        ];
        mimeType = merleMimeTypes;
      };

      # Declarative mimeapps.list. force replaces the file that apps used to edit
      # in place, so every handler they had registered is carried over here.
      configFile."mimeapps.list".force = true;
      mimeApps = {
        enable = true;
        defaultApplications =
          lib.genAttrs [
            "image/gif"
            "image/svg+xml"
            "image/avif"
            "image/heif"
            "image/jxl"
          ] (_: "imv.desktop")
          // lib.genAttrs merleMimeTypes (_: "merle-view.desktop")
          // {
            "application/pdf" = "org.pwmt.zathura.desktop";
            "application/zip" = "thunar.desktop";
            "x-scheme-handler/discord" = "vesktop.desktop";
            "x-scheme-handler/claude-cli" = "claude-code-url-handler.desktop";
          };
      };
    };
  };
}
