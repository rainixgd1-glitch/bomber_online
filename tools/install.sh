#!/usr/bin/env bash
# Ставит Godot и cloudflared в ~/.local/bin. Нужен один раз, в Codespaces запускается сам.
set -euo pipefail

case "$(uname -m)" in
  x86_64)  godot_arch=x86_64; tunnel_arch=amd64 ;;
  aarch64) godot_arch=arm64;  tunnel_arch=arm64 ;;
  *) echo "Неизвестная архитектура: $(uname -m)"; exit 1 ;;
esac

bin="$HOME/.local/bin"
mkdir -p "$bin"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"

if ! command -v godot >/dev/null; then
  base=https://github.com/godotengine/godot/releases/download/4.8-stable
  name="Godot_v4.8-stable_linux.$godot_arch"
  curl -fsSL --retry 3 -O "$base/$name.zip" -O "$base/SHA512-SUMS.txt"
  grep -F "  $name.zip" SHA512-SUMS.txt | sha512sum -c -
  unzip -q "$name.zip"
  install -m 755 "$name" "$bin/godot"
fi

if ! command -v cloudflared >/dev/null; then
  curl -fsSL --retry 3 -o cloudflared \
    "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-$tunnel_arch"
  install -m 755 cloudflared "$bin/cloudflared"
fi

echo "Готово. Сервер: tools/server.sh"
