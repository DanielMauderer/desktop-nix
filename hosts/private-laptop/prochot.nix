{ pkgs, ... }:
let
  # Dell XPS 13 9360 with a dead battery: the firmware asserts BD PROCHOT and pins
  # the CPU at ~1.2 GHz on AC. Clear bit 0 of MSR_POWER_CTL (0x1FC) on every core
  # to stop honouring it. Risk: no battery to absorb load spikes, so a weak
  # adapter can brown out under heavy load. Remove once the battery is replaced.
  disableProchot = pkgs.writeShellScript "disable-bd-prochot" ''
    set -eu
    before=$(${pkgs.msr-tools}/bin/rdmsr -c -p 0 0x1FC)
    ${pkgs.msr-tools}/bin/wrmsr -a 0x1FC $(( before & ~1 ))
    after=$(${pkgs.msr-tools}/bin/rdmsr -c -p 0 0x1FC)
    echo "MSR 0x1FC: $before -> $after"
  '';
in
{
  hardware.cpu.x86.msr.enable = true;

  systemd.services.disable-bd-prochot = {
    description = "Disable BD PROCHOT (dead-battery CPU throttle)";
    # Firmware re-asserts it after resume and on AC plug events.
    wantedBy = [
      "multi-user.target"
      "post-resume.target"
    ];
    after = [ "post-resume.target" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = disableProchot;
    };
  };

  # Re-apply on AC adapter changes.
  services.udev.extraRules = ''
    SUBSYSTEM=="power_supply", KERNEL=="AC", ACTION=="change", TAG+="systemd", ENV{SYSTEMD_WANTS}+="disable-bd-prochot.service"
  '';
}
