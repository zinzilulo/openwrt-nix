{ lib, pkgs, ... }:
let
  lock = lib.importJSON ./argon.json;
  version = lock.luci-theme-argon;
in
{
  theme = "argon";

  apks.luci-theme-argon = {
    inherit version;
    file = pkgs.fetchurl {
      url = "https://github.com/jerrykuku/luci-theme-argon/releases/download/${lock.tag}/luci-theme-argon-${version}.apk";
      inherit (lock) hash;
    };
    depends = [
      "ca-bundle"
      "coreutils"
      "coreutils-timeout"
      "flock"
      "jsonfilter"
      "luci-base"
      "ucode-mod-math"
      "wget-ssl"
    ];
  };
}
