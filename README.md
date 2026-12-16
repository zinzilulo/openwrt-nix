# openwrt-nix

OpenWrt images as a Nix flake: packages, settings and versions are declared here, and
`nix build` turns them into a disk image.

It uses OpenWrt's official x86/64 ImageBuilder, so nothing is compiled. Packages are installed in a first
step that is only repeated when packages or versions change; that takes a few minutes. Changing settings only
repeats the second step, which takes under a minute.

```sh
nix build      # result/openwrt-<version>-x86-64-generic-squashfs-combined-efi.img.gz
```

Building needs x86_64-linux. On a Mac, Nix needs a Linux builder, such as nix-darwin's `linux-builder`.

## Contents

| Path | What it is |
|---|---|
| `hosts/example.nix` | A router with every extra from `packages/` |
| `hosts/minimal.nix` | Plain OpenWrt for a Proxmox VM, as a starting point |
| `packages/` | One file per extra, imported by the hosts that want it |
| `nix/options.nix` | Every option a host can set |
| `nix/build.nix` | Runs the ImageBuilder: `base` installs the packages, then settings are added and the image is packed |
| `nix/update.sh` | `nix run .#update` |
| `lock/`, `packages/*.json` | Pinned versions and hashes, written by `update` |

Each file in `hosts/` is an image: `nix build .#minimal` builds `hosts/minimal.nix`. Without a name,
`nix build` builds `example`.

### Your own router

Copy `hosts/example.nix` to `hosts/home.nix` and edit it. Git ignores that file, so your network details stay
private. Flakes don't see ignored files, so add `path:.` to include it:

```sh
nix build path:.
```

With `path:.`, `home` is the default. Git doesn't keep a copy of it, so back it up yourself.

## Common tasks

Run everything from this folder. Use `path:.` as above for your own router. Without it, flakes only see
files Git knows about, so `git add` new ones first.

### Update OpenWrt, Nikki and Argon

```sh
nix run .#update
nix build path:.
```

Then [flash the image](#upgrade-the-router). `update` follows the newest stable OpenWrt release. Nix's
own inputs are separate: `nix flake update`.

### Add or remove a package

Packages from OpenWrt's feeds only need their name. A leading `-` removes one that is there by default:

```nix
packages = [
  "btop"
  "luci-app-upnp"
  "-ppp-mod-pppoe"
];
```

The build fails if a package doesn't exist, or if a removed one is still needed by another.

### Add or remove an extra

Add or delete its line under `imports` in the host file:

| File | What it adds |
|---|---|
| `argon.nix` | The Argon theme, from its GitHub releases |
| `iperf3-server.nix` | An iperf3 server on port 5201, started at boot |
| `nikki.nix` | Nikki and its LuCI page, from its GitHub releases |
| `prometheus-exporter.nix` | Metrics on port 9100, on the LAN address only |
| `proxmox-guest.nix` | The QEMU guest agent, without drivers for physical hardware |

### Add a package from outside OpenWrt

Create a file in `packages/` that describes the `.apk`, then import it. Dependencies must be listed,
because they are downloaded before the build starts:

```nix
{ pkgs, ... }:
{
  packages = [ "example" ];

  apks.example = {
    version = "1.2.3-r1";
    file = pkgs.fetchurl {
      url = "https://example.com/example-1.2.3-r1.apk";
      hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
    };
    depends = [ "curl" ];
  };
}
```

`version` must match the one inside the package. The first build prints the correct `hash`.
`nix run .#update` only knows Nikki and Argon; add others to `nix/update.sh`, or update them by hand.

### Change a setting

Settings in a host file are applied **once, on the first boot of a fresh install**. An upgrade that keeps
settings skips them. To change the running router, change it in LuCI and here, so that a
reinstall gives the same result.

## Options

Set these in a host file. `nix/options.nix` has the details.

| Option | Default | |
|---|---|---|
| `address` | `"192.168.1.1/24"` | LAN address and prefix length |
| `hostname`, `timezone` | OpenWrt's | |
| `dhcp`, `ipv6` | `true` | On the LAN |
| `gateway` | none | Main router's address, when this one is a transparent proxy beside it; turns WAN off |
| `wanOnEth0` | `false` | By default `eth0` is LAN and `eth1` is WAN |
| `pppoeUser` | none | Dial up on WAN; enter the password in LuCI |
| `theme` | `"bootstrap"` | Also upstream: `footstrap`, `material` |
| `webServer` | `"uhttpd"` | Or `"nginx"` |
| `https` | `"redirect"` | `"off"`: HTTP only, `"on"`: both, `"redirect"`: HTTP goes to HTTPS |
| `homePage` | LuCI's | Page to open after logging in, such as `"services/nikki"` |
| `packages`, `apks`, `files` | empty | What goes into the image |
| `firstBoot` | empty | Shell commands for the first boot, usually `uci` |
| `bootSize`, `rootfsSize` | `16`, `512` | Partition sizes in MiB |
| `boot` | `[ "efi" ]` | Add `"bios"` for a legacy image |
| `filesystem` | `"squashfs"` | Or `"ext4"` |
| `vmdk`, `rootfsTarball` | `false` | Extra outputs, for ESXi and for containers |

## Upgrade the router

1. Back up the VM or take a snapshot.
2. In LuCI, open System → Backup / Flash Firmware, upload the `.img.gz` and leave "Keep settings" on.
3. Check that the WAN address is back, Nikki is running and the exporter answers on port 9100.

- Packages installed by hand are lost. Add them to the host file instead.
- Keep `bootSize` and `rootfsSize` as they are. Changing them rewrites the whole disk.

## Install on Proxmox

Unpack the image and copy it to the Proxmox host:

```sh
gunzip -c result/*combined-efi.img.gz > openwrt.img
```

**New VM.** Use UEFI with Secure Boot off, a VirtIO SCSI controller, and two VirtIO network cards: LAN first, then
WAN. Enable the guest agent. Then import the disk, attach it as `scsi0` and boot from it:

```sh
qm disk import <vmid> openwrt.img <storage>
```

**Replacing a router.** Import the new disk into the existing VM instead, shut it down, and swap the disks.
The MAC addresses stay the same, so the main router sees the same device, and the old disk is the way back.

Two routers built from the same host file must never run on the same network: they share an address, and both
serve DHCP.

### After a fresh install

1. Set the root password right away, in the Proxmox console. A new image has none.
2. In Services → Nikki → Profile, add a subscription. Its name can only contain letters, numbers and underscores.
   Paste the URL, save, and press Update.
3. In Nikki's App Config, choose that subscription as the profile and enable Nikki.

## Secrets

Keep passwords, subscription URLs and keys out of this repository. Anything here ends up in Git, in the
world-readable Nix store and in the image. Enter them on the router, where upgrades keep them.

## Troubleshooting

**`hash mismatch` for something on downloads.openwrt.org.** OpenWrt rebuilds its feeds in place, so the
files no longer match the lock. Run `nix run .#update`.

To keep the current lock buildable, hold on to its downloads; they stay as long as the link exists:

```sh
nix build path:.#sources -o result-sources
```

**`attribute '…' missing`.** A package name in a host file, or a dependency in `packages/`, is not in OpenWrt's feeds.

**LuCI can't be reached after switching to nginx on an existing router.** With settings kept, `https` is not applied, and
nginx redirects HTTP to HTTPS by default.

**qemu-ga logs "failed to create guest agent channel".** Turn on the guest agent in the VM's options.

## Licence

The code in this repository is under the [MIT licence](LICENSE). OpenWrt, Nikki, Argon and the other packages it
downloads keep their own licences.
