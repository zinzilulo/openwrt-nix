{
  imports = [
    ../packages/argon.nix
    ../packages/iperf3-server.nix
    ../packages/nikki.nix
    ../packages/prometheus-exporter.nix
    ../packages/proxmox-guest.nix
  ];

  packages = [ "btop" ];

  hostname = "openwrt";
  address = "192.168.1.1/24";
  https = "on";

  firstBoot = ''
    uci -q batch <<'EOF'
    set system.@system[0].ttylogin='1'
    set firewall.@defaults[0].flow_offloading='1'
    EOF
  '';
}
