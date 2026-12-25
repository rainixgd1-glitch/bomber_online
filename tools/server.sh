#!/usr/bin/env bash
# Запускает сервер с туннелем и сообщает клиентам его адрес. Остановка: Ctrl+C.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.local/bin:$PATH"

port="${PORT:-8080}"
log="$(mktemp)"

# Кладёт server.json в отдельную ветку, рабочие файлы и main не меняются.
publish() {
  local blob tree commit
  blob=$(printf '{"url":"%s"}\n' "$1" | git hash-object -w --stdin)
  tree=$(printf '100644 blob %s\tserver.json\n' "$blob" | git mktree)
  commit=$(git -c user.name=server -c user.email=server@localhost commit-tree "$tree" -m "Server address")
  git push --quiet --force origin "$commit:refs/heads/server-address"
}

stop() {
  trap - EXIT INT TERM
  echo "Останавливаю сервер..."
  kill "${server_pid:-}" "${tunnel_pid:-}" 2>/dev/null || true
  if [ -n "${url:-}" ]; then publish "" || true; fi
  rm -f "$log"
}
trap stop EXIT
trap 'exit 0' INT TERM

godot --headless --path . --import >/dev/null 2>&1
godot --headless --path . res://server/server.tscn -- --port="$port" &
server_pid=$!

cloudflared tunnel --no-autoupdate --url "http://127.0.0.1:$port" >"$log" 2>&1 &
tunnel_pid=$!

for _ in $(seq 30); do
  url=$(grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' "$log" | head -n 1 || true)
  if [ -n "$url" ]; then break; fi
  sleep 1
done
if [ -z "$url" ]; then
  echo "Туннель не поднялся:"
  cat "$log"
  exit 1
fi

url="wss://${url#https://}"
publish "$url"
echo "Сервер доступен: $url"
echo "Клиенты найдут его сами примерно через минуту."
wait -n "$server_pid" "$tunnel_pid" || true
echo "Сервер или туннель завершился."
