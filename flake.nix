{
  description = "OpenWrt images, built locally from the official ImageBuilder";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    openwrt-imagebuilder = {
      url = "github:astro/nix-openwrt-imagebuilder";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      openwrt-imagebuilder,
    }:
    let
      inherit (nixpkgs) lib;
      eachSystem = lib.genAttrs [
        "aarch64-darwin"
        "x86_64-linux"
      ];
      linux = nixpkgs.legacyPackages.x86_64-linux;

      build =
        host:
        import ./nix/build.nix {
          inherit lib;
          pkgs = linux;
          openwrt = openwrt-imagebuilder.lib;
          config =
            (lib.evalModules {
              specialArgs.pkgs = linux;
              modules = [
                ./nix/options.nix
                host
              ];
            }).config;
        };

      hosts = lib.mapAttrs' (file: _: {
        name = lib.removeSuffix ".nix" file;
        value = build ./hosts/${file};
      }) (builtins.readDir ./hosts);

      default = hosts.home or hosts.example;
    in
    {
      packages = eachSystem (
        _:
        hosts
        // {
          inherit default;
          sources = default.sources;
        }
      );

      apps = eachSystem (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          source = openwrt-imagebuilder.outPath;
          release2nix = pkgs.writeShellApplication {
            name = "release2nix";
            runtimeInputs = [
              pkgs.coreutils
              pkgs.curl
              pkgs.jq
              pkgs.nixfmt
            ];
            runtimeEnv = {
              JQLIBS = "-L${source}";
              PACKAGES2NIX = "false";
            };
            text = builtins.readFile "${source}/release2nix.sh";
          };
        in
        {
          update = {
            type = "app";
            meta.description = "Lock the newest OpenWrt, Nikki and Argon";
            program = lib.getExe (
              pkgs.writeShellApplication {
                name = "update";
                runtimeInputs = [
                  release2nix
                  pkgs.coreutils
                  pkgs.curl
                  pkgs.gnutar
                  pkgs.gzip
                  pkgs.jq
                ];
                text = builtins.readFile ./nix/update.sh;
              }
            );
          };
        }
      );

      formatter = eachSystem (system: nixpkgs.legacyPackages.${system}.nixfmt-tree);
    };
}
