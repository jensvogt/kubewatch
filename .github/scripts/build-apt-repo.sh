#!/usr/bin/env bash
# Builds a signed APT repository from the .deb files in a directory.
#
#   build-apt-repo.sh <deb-dir> <out-dir>
#
# Layout written to <out-dir> (served as https://<pages>/apt):
#   pool/main/<name>_<version>_<arch>.deb
#   dists/stable/main/binary-amd64/Packages{,.gz}
#   dists/stable/{Release,Release.gpg,InRelease}
#   kubewatch.gpg   the public key, binary (for /etc/apt/keyrings)
#   kubewatch.asc   the public key, armored
#
# The signing key comes from the environment:
#   APT_GPG_PRIVATE_KEY  armored private key (required)
#   APT_GPG_PASSPHRASE   its passphrase (optional)
#
# Each run builds the repository from scratch with the packages it is given. That is enough for
# `apt upgrade`, which only needs the newest version listed.
set -euo pipefail

DEB_DIR=${1:?deb directory}
OUT_DIR=${2:?output directory}
SUITE=stable
COMPONENT=main
ARCH=amd64

if [ -z "${APT_GPG_PRIVATE_KEY:-}" ]; then
  echo "APT_GPG_PRIVATE_KEY is not set" >&2
  exit 2
fi

shopt -s nullglob
debs=("$DEB_DIR"/*.deb)
if [ ${#debs[@]} -eq 0 ]; then
  echo "No .deb files in $DEB_DIR" >&2
  exit 3
fi

GNUPGHOME=$(mktemp -d)
export GNUPGHOME
trap 'rm -rf "$GNUPGHOME"' EXIT
chmod 700 "$GNUPGHOME"
echo "$APT_GPG_PRIVATE_KEY" | gpg --batch --import 2>/dev/null
KEY_ID=$(gpg --batch --list-secret-keys --with-colons | awk -F: '/^sec/ { print $5; exit }')
if [ -z "$KEY_ID" ]; then
  echo "APT_GPG_PRIVATE_KEY holds no secret key" >&2
  exit 4
fi

sign() {
  local args=(--batch --yes --pinentry-mode loopback --local-user "$KEY_ID")
  if [ -n "${APT_GPG_PASSPHRASE:-}" ]; then
    args+=(--passphrase "$APT_GPG_PASSPHRASE")
  else
    args+=(--passphrase "")
  fi
  gpg "${args[@]}" "$@"
}

mkdir -p "$OUT_DIR/pool/$COMPONENT" "$OUT_DIR/dists/$SUITE/$COMPONENT/binary-$ARCH"
for deb in "${debs[@]}"; do
  name=$(dpkg-deb -f "$deb" Package)
  version=$(dpkg-deb -f "$deb" Version)
  arch=$(dpkg-deb -f "$deb" Architecture)
  cp "$deb" "$OUT_DIR/pool/$COMPONENT/${name}_${version}_${arch}.deb"
done

(
  cd "$OUT_DIR"
  apt-ftparchive packages "pool/$COMPONENT" > "dists/$SUITE/$COMPONENT/binary-$ARCH/Packages"
  gzip -9 -k -f "dists/$SUITE/$COMPONENT/binary-$ARCH/Packages"
  apt-ftparchive \
    -o "APT::FTPArchive::Release::Origin=KubeWatch" \
    -o "APT::FTPArchive::Release::Label=KubeWatch" \
    -o "APT::FTPArchive::Release::Suite=$SUITE" \
    -o "APT::FTPArchive::Release::Codename=$SUITE" \
    -o "APT::FTPArchive::Release::Architectures=$ARCH" \
    -o "APT::FTPArchive::Release::Components=$COMPONENT" \
    -o "APT::FTPArchive::Release::Description=KubeWatch packages" \
    release "dists/$SUITE" > "dists/$SUITE/Release"
)

sign --clearsign --output "$OUT_DIR/dists/$SUITE/InRelease" "$OUT_DIR/dists/$SUITE/Release"
sign --armor --detach-sign --output "$OUT_DIR/dists/$SUITE/Release.gpg" "$OUT_DIR/dists/$SUITE/Release"

gpg --batch --export "$KEY_ID" > "$OUT_DIR/kubewatch.gpg"
gpg --batch --armor --export "$KEY_ID" > "$OUT_DIR/kubewatch.asc"

echo "APT repository written to $OUT_DIR (key $KEY_ID, ${#debs[@]} package(s))"
