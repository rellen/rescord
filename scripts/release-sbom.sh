#!/usr/bin/env bash
# Writes a software bill of materials (SBOM) for each tarball of a release
# (issue 52, H8): dist/rescord-linux-<arch>.cdx.json, in CycloneDX JSON, from
# what the tarball holds: the Erlang runtime, and each OTP application with
# its version, from its `.app` file. Syft reads the tarball once it is
# unpacked, so the SBOM names what a server runs, not only mix.lock.
#
#   scripts/release-sbom.sh [VERSION]
#
# Run it after scripts/release-tarball.sh, with syft on the PATH:
#   nix shell --inputs-from . nixpkgs#syft -c scripts/release-sbom.sh 0.3.0
set -euo pipefail

root="$(cd -- "$(dirname -- "$0")/.." && pwd)"
version="${1:-}"

shopt -s nullglob
tarballs=("$root"/dist/rescord-linux-*.tar.gz)
if [ "${#tarballs[@]}" -eq 0 ]; then
  echo "No tarball in dist/: run scripts/release-tarball.sh first" >&2
  exit 1
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

for tarball in "${tarballs[@]}"; do
  name="$(basename "$tarball" .tar.gz)"
  mkdir -p "$work/$name"
  tar -xzf "$tarball" -C "$work/$name"

  source_version=()
  if [ -n "$version" ]; then
    source_version=(--source-version "$version")
  fi

  syft scan "dir:$work/$name" \
    --quiet \
    --source-name "$name" \
    "${source_version[@]}" \
    --output "cyclonedx-json=$root/dist/$name.cdx.json"

  count="$(jq '.components | length' "$root/dist/$name.cdx.json")"
  if [ "$count" -lt 10 ]; then
    echo "The SBOM of $name names only $count components: is the tarball whole?" >&2
    exit 1
  fi
  echo "dist/$name.cdx.json names $count components"
done
