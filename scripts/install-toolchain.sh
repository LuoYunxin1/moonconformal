#!/usr/bin/env bash
set -euo pipefail
if [[ $# != 1 || -z "$1" || "$1" == / ]]; then
  echo 'usage: install-toolchain.sh NEW_TOOLCHAIN_DIRECTORY' >&2
  exit 2
fi
# moon -C changes directory; keep the tool paths absolute throughout.
dest="$1"
if [[ "$dest" != /* ]]; then dest="$PWD/$dest"; fi
while [[ "$dest" != / && "$dest" == */ ]]; do dest="${dest%/}"; done
if [[ -e "$dest" || -L "$dest" ]]; then
  echo 'toolchain directory already exists; choose a fresh directory' >&2
  exit 2
fi
archive_dir="$(mktemp -d)"
trap 'rm -rf -- "$archive_dir"' EXIT
curl --fail --location --retry 2 --connect-timeout 20 --max-time 300 \
  'https://cli.moonbitlang.com/binaries/1.0.0-rc2%2Bca74ebe6d/moonbit-linux-x86_64.tar.gz' -o "$archive_dir/moonbit.tar.gz"
curl --fail --location --retry 2 --connect-timeout 20 --max-time 120 \
  'https://cli.moonbitlang.com/cores/core-1.0.0-rc2%2Bca74ebe6d.tar.gz' -o "$archive_dir/core.tar.gz"
(cd "$archive_dir" && printf '%s\n' \
  'bfc70b6806cc3f4bee8a15ef5ead4b74f152982801168cee663de4cc77d2d4ca  moonbit.tar.gz' \
  '34512ac4ba2847b4c372424dd068baf82a862a7c103bedac259f5b977cff8b64  core.tar.gz' | sha256sum --check)
# Create a new destination only after the downloads have been verified.
mkdir -p -- "$(dirname -- "$dest")"
mkdir -- "$dest"
mkdir -- "$dest/lib"
tar -xzf "$archive_dir/moonbit.tar.gz" -C "$dest"
tar -xzf "$archive_dir/core.tar.gz" -C "$dest/lib"
# Official archives may omit executable bits; Linux filesystems enforce them.
chmod +x "$dest"/bin/*
if [[ -d "$dest/lib/llvm/bin" ]]; then
  chmod +x "$dest"/lib/llvm/bin/*
fi
export MOON_HOME="$dest"
export MOON_TOOLCHAIN_ROOT="$dest"
export PATH="$dest/bin:$PATH"
moon version --all
moonc -v | grep -F 'v1.0.0-rc2+ca74ebe6d'
moon -C "$dest/lib/core" bundle --all
