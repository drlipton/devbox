#!/usr/bin/env bash
# One-time (re-runnable) setup: creates .env, matches UID/GID, checks prerequisites, builds and starts.
# Usage: ./setup.sh [--no-start]
set -euo pipefail
cd "$(dirname "$0")"

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m!!\033[0m  %s\n' "$*" >&2; }
die()  { printf '\033[1;31mxx\033[0m  %s\n' "$*" >&2; exit 1; }

# set_env KEY VALUE: replace an existing (or commented) KEY= line, else append; keeps a single entry
set_env() {
  local k=$1 v=$2
  if grep -qE "^#? *${k}=" .env; then
    awk -v k="$k" -v v="$v" 'BEGIN{d=0} $0 ~ "^#? *"k"=" { if(!d){print k"="v; d=1}; next } {print}' .env > .env.tmp && mv .env.tmp .env
  else
    echo "${k}=${v}" >> .env
  fi
}
get_env() { grep -E "^${1}=" .env | tail -1 | cut -d= -f2- || true; }

# --- prerequisites ---
[ "$(id -u)" -ne 0 ] || die "Run as your normal user, not root (files must be owned by you)."
command -v docker >/dev/null || die "docker not found."
docker info >/dev/null 2>&1 || die "Cannot talk to the Docker daemon (is it running? are you in the docker group?)."
docker compose version >/dev/null 2>&1 || die "docker compose plugin not found."
command -v openssl >/dev/null || warn "openssl not found; will generate the password differently."

# --- .env ---
if [ ! -f .env ]; then
  src=.env.example; [ -f "$src" ] || src=env.example
  [ -f "$src" ] || die "No .env.example / env.example found."
  cp "$src" .env && chmod 600 .env
  say "Created .env from $src"
fi
chmod 600 .env

# --- password ---
pw=$(get_env PASSWORD)
if [ -z "$pw" ] || [ "$pw" = change-me ]; then
  pw=$( (openssl rand -base64 18 2>/dev/null || head -c 18 /dev/urandom | base64) | tr -d '/+=\n' | head -c 24)
  set_env PASSWORD "$pw"
  say "Generated a random PASSWORD (stored in .env): $pw"
fi

# --- UID/GID, paths ---
set_env HOST_UID "$(id -u)"
set_env HOST_GID "$(id -g)"
say "HOST_UID=$(id -u) HOST_GID=$(id -g)"

ws=$(get_env WORKSPACE); ws=${ws/#\~/$HOME}
[ -n "$ws" ] && [ "${ws#/}" != "$ws" ] || ws="$PWD/workspace"
set_env WORKSPACE "$ws"
ex=$(get_env EXTRA_MOUNT); ex=${ex/#\~/$HOME}
case "$ex" in ""|./*) ex="$PWD/${ex#./}"; [ "$ex" != "$PWD/" ] || ex="$PWD/extra" ;; esac
set_env EXTRA_MOUNT "${ex%/}"
sd=$(get_env SSH_DIR); sd=${sd/#\~/$HOME}
[ -n "$sd" ] && [ "${sd#/}" != "$sd" ] || sd="$HOME/.ssh"
set_env SSH_DIR "$sd"

# Create mount dirs as the current user (Docker would create them as root)
mkdir -p "$ws" "${ex%/}" "$sd"
for d in "$ws" "${ex%/}"; do
  [ -w "$d" ] || warn "$d is not writable by you; fix with: sudo chown -R $(id -u):$(id -g) $d"
done
[ -f "$sd/id_ed25519" ] || [ -f "$sd/id_rsa" ] || warn "No SSH private key in $sd; ssh-out from the container will not work until you add one."

# --- git identity ---
[ -n "$(get_env GIT_USER_NAME)" ]  || { n=$(git config --global user.name  2>/dev/null || true); [ -z "$n" ] || set_env GIT_USER_NAME "$n"; }
[ -n "$(get_env GIT_USER_EMAIL)" ] || { m=$(git config --global user.email 2>/dev/null || true); [ -z "$m" ] || set_env GIT_USER_EMAIL "$m"; }

# --- docker socket ---
sock=$(get_env DOCKER_SOCK); sock=${sock:-/var/run/docker.sock}
[ -S "$sock" ] && say "Docker socket gid: $(stat -c %g "$sock") (matched automatically in the container)" \
  || warn "Docker socket $sock not found; docker inside the container will not work."

# --- resource limits: cap to what the host has ---
mem_gb=$(awk '/MemTotal/ {printf "%d", $2/1024/1024}' /proc/meminfo 2>/dev/null || echo 0)
cpus=$(nproc 2>/dev/null || echo 0)
[ "$mem_gb" -le 0 ] || { m=$(get_env MEM_LIMIT); m=${m%g}; [ "${m:-0}" -le "$mem_gb" ] 2>/dev/null || { set_env MEM_LIMIT "$((mem_gb>2?mem_gb-1:mem_gb))g"; warn "MEM_LIMIT exceeded host RAM; lowered."; }; }
[ "$cpus" -le 0 ] || { c=$(get_env CPUS); [ "${c:-0}" -le "$cpus" ] 2>/dev/null || { set_env CPUS "$cpus"; warn "CPUS exceeded host cores; lowered."; }; }

# --- port check ---
port=$(get_env PORT); port=${port:-48080}
if ss -ltn 2>/dev/null | awk '{print $4}' | grep -qE "[:.]${port}$" && ! docker ps --format '{{.Names}}' | grep -qx devbox; then
  warn "Port $port is already in use on this host; change PORT in .env."
fi

docker compose config -q || die "compose.yaml / .env has errors (see above)."

[ "${1:-}" != "--no-start" ] || { say "Setup done. Start with: docker compose up -d --build"; exit 0; }

say "Building and starting (first build takes ~5 minutes)..."
docker compose up -d --build
say "Waiting for the healthcheck..."
for _ in $(seq 1 60); do
  s=$(docker inspect -f '{{.State.Health.Status}}' devbox 2>/dev/null || echo none)
  [ "$s" = healthy ] && break
  [ "$(docker inspect -f '{{.State.Status}}' devbox 2>/dev/null)" != restarting ] || { docker logs --tail 20 devbox; die "Container is restart-looping."; }
  sleep 3
done
[ "$s" = healthy ] && say "devbox is up: http://localhost:${port}  (password in .env)" \
  || { warn "Not healthy yet; check: docker logs devbox"; exit 1; }
