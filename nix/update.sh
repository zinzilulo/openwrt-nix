root=$PWD
test -f "$root/nix/update.sh" || { echo "run this from the openwrt-nix folder" >&2; exit 1; }

release=$(curl -fsSL https://downloads.openwrt.org/.versions.json | jq -r .stable_version)
branch=${release%.*}
echo "OpenWrt $release"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
release2nix -Q -o "$work/lock" "$release" x86/64
test -s "$work/lock/targets/x86/64/default.nix"
jq -n --arg release "$release" '{release: $release}' > "$work/lock/release.json"
rm -rf "$root/lock"
cp -R "$work/lock" "$root/lock"

latest() {
  curl -fsSL "https://api.github.com/repos/$1/releases/latest"
}

hash() {
  nix store prefetch-file --json "$1" | jq -r .hash
}

tag=$(latest nikkinikki-org/OpenWrt-nikki | jq -r .tag_name)
url=https://github.com/nikkinikki-org/OpenWrt-nikki/releases/download/$tag/nikki_x86_64-openwrt-$branch.tar.gz
curl -fsSL -o "$work/nikki.tar.gz" "$url"
tar -xzf "$work/nikki.tar.gz" -C "$work" ./index.json
jq --arg tag "$tag" --arg branch "$branch" --arg hash "$(hash "$url")" '
  .packages as $p
  | {tag: $tag, branch: $branch, hash: $hash}
  + ({nikki, "luci-app-nikki", "mihomo-meta"} | with_entries(.value = $p[.key]))
' "$work/index.json" > "$root/packages/nikki.json"
echo "Nikki $tag"

argon=$(latest jerrykuku/luci-theme-argon)
tag=$(jq -r .tag_name <<< "$argon")
version=$(jq -r '.assets[].name | capture("^luci-theme-argon-(?<v>[0-9].*)\\.apk$").v' <<< "$argon")
url=https://github.com/jerrykuku/luci-theme-argon/releases/download/$tag/luci-theme-argon-$version.apk
jq -n --arg tag "$tag" --arg version "$version" --arg hash "$(hash "$url")" \
  '{tag: $tag, hash: $hash, "luci-theme-argon": $version}' > "$root/packages/argon.json"
echo "Argon $tag"
