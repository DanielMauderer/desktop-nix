# darktable

Photo editing — darktable (RAW) and GIMP (raster). Opt-in per host. Imported
only from the hosts that want it (private-laptop + desktop); never work-laptop,
and not from `base`.

- `default.nix` — installs `darktable` (built `withAi`, i.e. with ONNX Runtime
  for AI masking/denoise) and `gimp` (with the resynthesizer plugin) into
  maudi's `home.packages`. RAW files still open in merle by default
  (`modules/nixos/apps.nix`); darktable is for editing.
