{
  lib,
  pkgs,
  openwrt,
  config,
}:
let
  inherit (lib.importJSON ../lock/release.json) release;

  files = pkgs.runCommand "image-files" { } (
    lib.concatLines (
      lib.mapAttrsToList (path: file: "install -Dm644 ${file} $out/${path}") (
        config.files
        // {
          "etc/uci-defaults/zz-image" = pkgs.writeText "first-boot" config.firstBootScript;
        }
      )
    )
  );

  flag = kind: list: if lib.elem kind list then "y" else "n";

  settings = {
    CONFIG_TARGET_KERNEL_PARTSIZE = toString config.bootSize;
    CONFIG_GRUB_IMAGES = flag "bios" config.boot;
    CONFIG_GRUB_EFI_IMAGES = flag "efi" config.boot;
    CONFIG_TARGET_ROOTFS_SQUASHFS = flag config.filesystem [ "squashfs" ];
    CONFIG_TARGET_ROOTFS_EXT4FS = flag config.filesystem [ "ext4" ];
    CONFIG_TARGET_ROOTFS_TARGZ = if config.rootfsTarball then "y" else "n";
    CONFIG_VMDK_IMAGES = if config.vmdk then "y" else "n";
  };

  wanted = lib.filter (p: !lib.hasPrefix "-" p) config.packages;
  unwanted = map (lib.removePrefix "-") (lib.filter (lib.hasPrefix "-") config.packages);

  common = {
    inherit pkgs release;
    cachePath = ../lock;
    target = "x86";
    variant = "64";
    profile = "generic";
    packages = lib.unique config.packages;
    extraPackages = lib.mapAttrs (
      pname: apk:
      apk
      // {
        inherit pname;
        filename = "${pname}-${apk.version}.apk";
        type = "real";
      }
    ) config.apks;
  };

  base = (openwrt.build common).overrideAttrs (old: {
    name = "openwrt-base-${release}.tar.zst";

    postPatch = old.postPatch + ''
      substituteInPlace Makefile --replace-fail \
        "grep openwrt:abiversion | awk -F= '{print \$\$2; exit}'" \
        "tr ' ' '\n' | sed -n 's/^openwrt:abiversion=//p' | head -n1"
      cp Makefile Makefile.image
      sed -i -E '/^\t\$\(MAKE\) -s (build_image|json_overview_image_info|checksum)$/d' Makefile
      sed -i -E \
        -e '/^\trm -rf \$\(TARGET_DIR\) \$\(TARGET_DIR_ORIG\)$/d' \
        -e '/^\t\$\(MAKE\) (package_reload|package_install|-s prepare_rootfs)$/d' Makefile.image
    '';

    postBuild = ''
      mv Makefile.image Makefile
      rm -rf packages dl
      mkdir packages
      : > repositories
    '';

    installPhase = ''
      tar -C .. --zstd -cf $out "$(basename "$PWD")"
    '';

    passthru = { };
  });
in
(openwrt.build (
  common
  // {
    inherit files;
    rootFsPartSize = config.rootfsSize;
  }
)).overrideAttrs
  (old: {
    src = base;

    unpackPhase = ''
      tar --zstd -xpf $src
      cd */
    '';

    nativeBuildInputs = old.nativeBuildInputs ++ lib.optional config.vmdk pkgs.qemu-utils;

    postPatch = lib.concatLines (
      lib.mapAttrsToList (key: value: ''
        sed -i -E '/^(# )?${key}[= ]/d' .config
        echo '${key}=${value}' >> .config
      '') settings
    );

    configurePhase = ''
      cp -r --no-preserve=all ${files} files
      if test -d files/etc/init.d; then chmod 755 files/etc/init.d/*; fi

      root=$(echo "$PWD"/build_dir/target-*/root-x86)
      touch -r "$root/etc/openwrt_release" built
      cp -R files/. "$root"
      for script in files/etc/init.d/*; do
        test -e "$script" || continue
        (cd "$root" && IPKG_INSTROOT=$root bash ./etc/rc.common "./etc/init.d/$(basename "$script")" enable)
      done
      find "$root" -mindepth 1 -newer built -print0 | xargs -0 touch -h -r built
    '';

    postInstall =
      old.postInstall
      + lib.optionalString (!config.rootfsTarball) ''
        rm -f $out/*rootfs.tar.gz
        sed -i '/rootfs\.tar\.gz$/d' $out/sha256sums
      '';

    passthru = old.passthru // {
      sources = pkgs.writeText "openwrt-sources" "${base.src}\n${base.configurePhase}";
    };

    doInstallCheck = true;
    installCheckPhase = ''
      manifest=$(echo $out/*.manifest)
      failed=
      for p in ${lib.escapeShellArgs wanted}; do
        grep -qE "^$p[0-9.]* - " "$manifest" || { echo "missing from the image: $p"; failed=1; }
      done
      for p in ${lib.escapeShellArgs unwanted}; do
        ! grep -q "^$p - " "$manifest" || { echo "still in the image: $p"; failed=1; }
      done
      test -z "$failed"
    '';
  })
