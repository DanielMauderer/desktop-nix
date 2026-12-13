# Printing: CUPS with driverless (IPP Everywhere) queues. USB printers that
# speak IPP-over-USB (e.g. the Kyocera ECOSYS P2040dn) are exposed by ipp-usb
# as a local network printer; Avahi lets CUPS discover them and network
# printers, so no vendor driver is needed.
{ pkgs, ... }:
{
  services = {
    printing.enable = true;
    ipp-usb.enable = true;

    avahi = {
      enable = true;
      nssmdns4 = true;
    };
  };

  environment.systemPackages = [ pkgs.system-config-printer ];
}
