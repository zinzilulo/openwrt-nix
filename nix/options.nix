{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  inherit (lib.strings) escapeShellArg;

  set = key: value: "uci -q set ${key}=${escapeShellArg value}";
  nginx = config.webServer == "nginx";
in
{
  options = {
    packages = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Packages to add. A leading '-' removes a default one.";
    };

    apks = mkOption {
      type = types.attrsOf (
        types.submodule {
          options = {
            version = mkOption { type = types.str; };
            file = mkOption { type = types.path; };
            depends = mkOption {
              type = types.listOf types.str;
              default = [ ];
            };
            provides = mkOption {
              type = types.listOf types.str;
              default = [ ];
            };
          };
        }
      );
      default = { };
      description = "Packages from outside OpenWrt's feeds, as .apk files.";
    };

    files = mkOption {
      type = types.attrsOf types.path;
      default = { };
      description = "Files to place in the image, by path. Files in etc/init.d become executable.";
    };

    firstBoot = mkOption {
      type = types.lines;
      default = "";
      description = "Shell commands for the first boot of a fresh install. Skipped when an upgrade keeps settings.";
    };

    theme = mkOption {
      type = types.str;
      default = "bootstrap";
      description = "LuCI theme, without the luci-theme- prefix.";
    };

    webServer = mkOption {
      type = types.enum [
        "uhttpd"
        "nginx"
      ];
      default = "uhttpd";
    };

    https = mkOption {
      type = types.enum [
        "off"
        "on"
        "redirect"
      ];
      default = "redirect";
      description = "Serve LuCI over HTTP only, over both, or send HTTP visitors to HTTPS. The certificate is self-signed.";
    };

    homePage = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "services/nikki";
      description = "LuCI page to open after logging in.";
    };

    boot = mkOption {
      type = types.nonEmptyListOf (
        types.enum [
          "efi"
          "bios"
        ]
      );
      default = [ "efi" ];
      description = "Disk images to build.";
    };

    filesystem = mkOption {
      type = types.enum [
        "squashfs"
        "ext4"
      ];
      default = "squashfs";
    };

    vmdk = mkOption {
      type = types.bool;
      default = false;
      description = "Also build VMDK images, for ESXi.";
    };

    rootfsTarball = mkOption {
      type = types.bool;
      default = false;
      description = "Also keep rootfs.tar.gz, for containers.";
    };

    bootSize = mkOption {
      type = types.ints.positive;
      default = 16;
      description = "Boot partition size in MiB. Changing it repartitions the disk on upgrade.";
    };

    rootfsSize = mkOption {
      type = types.ints.positive;
      default = 512;
      description = "Root partition size in MiB. Changing it repartitions the disk on upgrade.";
    };

    hostname = mkOption {
      type = types.nullOr types.str;
      default = null;
    };

    timezone = mkOption {
      type = types.nullOr (
        types.submodule {
          options = {
            name = mkOption { type = types.str; };
            posix = mkOption { type = types.str; };
          };
        }
      );
      default = null;
      example = {
        name = "Asia/Shanghai";
        posix = "CST-8";
      };
    };

    address = mkOption {
      type = types.strMatching "[0-9.]+/[0-9]+";
      default = "192.168.1.1/24";
      description = "LAN address with prefix length.";
    };

    ipv6 = mkOption {
      type = types.bool;
      default = true;
    };

    dhcp = mkOption {
      type = types.bool;
      default = true;
      description = "Serve DHCP on the LAN.";
    };

    gateway = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Main router's address, when this one is a transparent proxy beside it. Turns WAN off.";
    };

    wanOnEth0 = mkOption {
      type = types.bool;
      default = false;
      description = "Use eth0 for WAN and eth1 for LAN.";
    };

    pppoeUser = mkOption {
      type = types.nullOr types.str;
      default = null;
      description = "Dial up on WAN with this account. Enter the password in LuCI.";
    };

    firstBootScript = mkOption {
      type = types.lines;
      readOnly = true;
      internal = true;
    };
  };

  config = {
    packages =
      (
        if nginx then
          [ "luci-nginx" ]
        else if config.https != "off" then
          [ "luci-ssl" ]
        else
          [ "luci" ]
      )
      ++ [ "luci-theme-${config.theme}" ];

    firstBootScript = lib.concatLines (
      [ "[ -e /etc/config/image ] || {" ]
      ++ lib.optional (config.hostname != null) (set "system.@system[0].hostname" config.hostname)
      ++ lib.optionals (config.timezone != null) [
        (set "system.@system[0].zonename" config.timezone.name)
        (set "system.@system[0].timezone" config.timezone.posix)
      ]
      ++ [
        "uci -q delete network.lan.netmask"
        "uci -q delete network.lan.ipaddr"
        (set "network.lan.ipaddr" config.address)
        (set "luci.main.mediaurlbase" "/luci-static/${config.theme}")
      ]
      ++ lib.optional (config.homePage != null) (set "luci.main.landing_page" config.homePage)
      ++ lib.optionals config.wanOnEth0 [
        (set "network.wan.device" "eth0")
        (set "network.wan6.device" "eth0")
        "uci -q del_list network.@device[0].ports=eth0"
        "uci -q add_list network.@device[0].ports=eth1"
      ]
      ++ lib.optionals (config.pppoeUser != null) [
        (set "network.wan.proto" "pppoe")
        (set "network.wan.username" config.pppoeUser)
      ]
      ++ lib.optionals (!config.ipv6) [
        (set "dhcp.lan.ra" "disabled")
        (set "dhcp.lan.dhcpv6" "disabled")
        (set "dhcp.lan.ndp" "disabled")
        (set "network.wan6.auto" "0")
      ]
      ++ lib.optionals (config.gateway != null) [
        (set "firewall.@zone[0].masq" "1")
        (set "network.wan.auto" "0")
        (set "network.lan.gateway" config.gateway)
        "uci -q add_list network.lan.dns=${escapeShellArg config.gateway}"
      ]
      ++ lib.optional (!config.dhcp) (set "dhcp.lan.ignore" "1")
      ++ lib.optional (!nginx && config.https == "redirect") (set "uhttpd.main.redirect_https" "1")
      ++ lib.optionals (nginx && config.https != "redirect") [
        "uci -q delete nginx._redirect2ssl"
        "uci -q set nginx.http=server"
        (set "nginx.http.server_name" "http")
        (set "nginx.http.access_log" "off; # logd openwrt")
        "uci -q add_list nginx.http.listen='80 default_server'"
        "uci -q add_list nginx.http.listen='[::]:80 default_server'"
        "uci -q add_list nginx.http.include='conf.d/*.locations'"
      ]
      ++ lib.optional (nginx && config.https == "off") "uci -q delete nginx._lan"
      ++ lib.optional (config.firstBoot != "") config.firstBoot
      ++ [
        "uci -q commit"
        "echo \"config image\" > /etc/config/image"
        "}"
        "exit 0"
      ]
    );
  };
}
