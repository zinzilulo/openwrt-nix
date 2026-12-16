{
  packages = [
    "prometheus-node-exporter-lua"
    "prometheus-node-exporter-lua-nat_traffic"
    "prometheus-node-exporter-lua-netstat"
    "prometheus-node-exporter-lua-openwrt"
  ];

  firstBoot = ''
    uci -q set prometheus-node-exporter-lua.main.listen_interface=lan
  '';
}
