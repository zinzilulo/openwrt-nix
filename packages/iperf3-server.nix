{ pkgs, ... }:
{
  packages = [ "iperf3" ];

  files."etc/init.d/iperf3-server" = pkgs.writeText "iperf3-server" ''
    #!/bin/sh /etc/rc.common

    START=99
    USE_PROCD=1

    start_service() {
      procd_open_instance
      procd_set_param command /usr/bin/iperf3 --server
      procd_set_param respawn
      procd_close_instance
    }
  '';
}
