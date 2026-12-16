{ lib, pkgs, ... }:
let
  lock = lib.importJSON ./nikki.json;

  release = pkgs.runCommand "nikki-${lock.tag}" { } ''
    mkdir $out
    tar -xzf ${
      pkgs.fetchurl {
        url = "https://github.com/nikkinikki-org/OpenWrt-nikki/releases/download/${lock.tag}/nikki_x86_64-openwrt-${lock.branch}.tar.gz";
        inherit (lock) hash;
      }
    } -C $out
  '';

  apk =
    name: attrs:
    {
      version = lock.${name};
      file = "${release}/${name}-${lock.${name}}.apk";
    }
    // attrs;
in
{
  packages = [
    "luci-app-nikki"
    "mihomo-meta"
  ];

  apks = {
    luci-app-nikki = apk "luci-app-nikki" {
      depends = [
        "luci-base"
        "nikki"
      ];
    };
    mihomo-meta = apk "mihomo-meta" {
      depends = [
        "ca-bundle"
        "ip-full"
        "kmod-inet-diag"
        "kmod-tun"
      ];
      provides = [ "mihomo" ];
    };
    nikki = apk "nikki" {
      depends = [
        "ca-bundle"
        "curl"
        "firewall4"
        "ip-full"
        "kmod-dummy"
        "kmod-inet-diag"
        "kmod-nft-socket"
        "kmod-nft-tproxy"
        "kmod-tun"
        "mihomo"
        "yq"
      ];
    };
  };
}
