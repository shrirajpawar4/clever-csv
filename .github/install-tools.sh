#!/usr/bin/env bash
# Installs pinned tools for CI, each checked against a SHA-256 recorded here.
#
#   .github/install-tools.sh toolchain    clever, and elan with the Lean of ./lean-toolchain
#   .github/install-tools.sh pkg          clever-pkg
#
# The clever hashes are those of the v0.4.2 release assets, the elan hashes those of v4.5.0,
# the clever-pkg hashes those published next to the 0.2.0 archives. To change a version,
# change its hashes too.
set -euo pipefail

CLEVER_VERSION=0.4.2
PKG_VERSION=0.2.0
ELAN_VERSION=v4.5.0

case "$(uname -s):$(uname -m)" in
  Linux:x86_64)
    platform=linux-x86_64
    clever_sha=82b28b7fae7463f1cb8c0c39a6be0add281a404849df7d1221b2d78c9f387ec8
    pkg_sha=550955de7e4747093d36a2cd62c72174697c057476e5406600dc0619120fb903
    elan_target=x86_64-unknown-linux-gnu
    elan_sha=797beeb1244d07a6887942f85b32b5c03339c5a69adbb24ffa6ca747eb6bd5e4
    ;;
  Darwin:arm64)
    platform=darwin-arm64
    clever_sha=96ebb09151351916c18792ceaefee1e468711738a43d4527792e730e288c5520
    pkg_sha=c2c709490110dfbce747f7a06ccd3be2ff8ab5bd4f4525f07167be06e1290a26
    elan_target=aarch64-apple-darwin
    elan_sha=168e74a381e01c4d6d322f04dc72ab08fec416cbfb3aaa7805f209231f61acf6
    ;;
  *)
    echo "install-tools: no pinned tools for $(uname -s) $(uname -m)" >&2
    exit 1
    ;;
esac

root=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# fetch URL SHA256 FILE
fetch() {
  curl -fsSL --proto '=https' --tlsv1.2 --retry 3 -o "$tmp/$3" "$1"
  echo "$2  $tmp/$3" | shasum -a 256 -c -
}

# unpack FILE DIR: the archive's one top directory becomes DIR
unpack() {
  mkdir -p "$2"
  tar -xzf "$tmp/$1" -C "$2" --strip-components=1
}

add_path() {
  if [[ -n ${GITHUB_PATH:-} ]]; then echo "$1" >> "$GITHUB_PATH"; fi
}

case ${1:-} in
  toolchain)
    fetch "https://github.com/cleverlang/cleverlang/releases/download/v$CLEVER_VERSION/clever-$CLEVER_VERSION-$platform.tar.gz" \
      "$clever_sha" clever.tar.gz
    unpack clever.tar.gz "$HOME/.clever"
    fetch "https://github.com/leanprover/elan/releases/download/$ELAN_VERSION/elan-$elan_target.tar.gz" \
      "$elan_sha" elan.tar.gz
    tar -xzf "$tmp/elan.tar.gz" -C "$tmp"
    "$tmp/elan-init" -y --no-modify-path --default-toolchain none
    "$HOME/.elan/bin/elan" toolchain install "$(cat "$root/lean-toolchain")"
    add_path "$HOME/.clever/bin"
    add_path "$HOME/.elan/bin"
    "$HOME/.clever/bin/clever" --version
    ;;
  pkg)
    fetch "https://pkg.cleverlang.org/releases/clever-pkg-$PKG_VERSION-$platform.tar.gz" \
      "$pkg_sha" pkg.tar.gz
    unpack pkg.tar.gz "$HOME/.clever"
    add_path "$HOME/.clever/bin"
    "$HOME/.clever/bin/clever-pkg" --version
    ;;
  *)
    echo "usage: install-tools.sh toolchain|pkg" >&2
    exit 2
    ;;
esac
