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
  'https://cli.moonbitlang.com/binaries/1.0.0-rc3%2B59b6157b9/moonbit-linux-x86_64.tar.gz' -o "$archive_dir/moonbit.tar.gz"
curl --fail --location --retry 2 --connect-timeout 20 --max-time 120 \
  'https://cli.moonbitlang.com/cores/core-1.0.0-rc3%2B59b6157b9.tar.gz' -o "$archive_dir/core.tar.gz"
(cd "$archive_dir" && printf '%s\n' \
  '578dae6dfa7abb5d2a3e7c5072457daeacfeb0ae025623a987a576d43cc10e74  moonbit.tar.gz' \
  '29b5deb23d0deee17dfac59f71a68e74df41d5c6fc3a94a8029a50404c88c5e8  core.tar.gz' | sha256sum --check)
# Create a new destination only after the downloads have been verified.
mkdir -p -- "$(dirname -- "$dest")"
mkdir -- "$dest"
mkdir -- "$dest/lib"
tar -xzf "$archive_dir/moonbit.tar.gz" -C "$dest"
tar -xzf "$archive_dir/core.tar.gz" -C "$dest/lib"
# Official archives may omit executable bits; Linux filesystems enforce them.
chmod +x "$dest"/bin/* "$dest/bin/internal/tcc"
if [[ -d "$dest/lib/llvm/bin" ]]; then
  chmod +x "$dest"/lib/llvm/bin/*
fi
export MOON_HOME="$dest"
export MOON_TOOLCHAIN_ROOT="$dest"
export PATH="$dest/bin:$PATH"
moon version --all | tee "$archive_dir/versions.txt"
grep -F 'moon 0.1.20261218 ' "$archive_dir/versions.txt"
grep -F 'moonc v1.0.0-rc3+59b6157b9 ' "$archive_dir/versions.txt"
grep -F 'moonrun 0.1.20261218 ' "$archive_dir/versions.txt"
grep -Fx 'version = "1.0.0-rc3+59b6157b9"' "$dest/lib/core/moon.mod"
moon -C "$dest/lib/core" bundle --all
