#!/usr/bin/env bash
set -euo pipefail

# --- Docker socket: match the host socket's group so `docker` works without sudo ---
# usermod updates /etc/group, then we re-exec through sudo so the new group is picked up.
if [ -S /var/run/docker.sock ] && [ -z "${DEVBOX_GROUPS_DONE:-}" ]; then
    SOCK_GID="$(stat -c %g /var/run/docker.sock)"
    if [ "$SOCK_GID" != 0 ] && ! id -G | tr ' ' '\n' | grep -qx "$SOCK_GID"; then
        GROUP_NAME="$(getent group "$SOCK_GID" | cut -d: -f1 || true)"
        if [ -z "$GROUP_NAME" ]; then
            GROUP_NAME=hostdocker
            sudo -n groupadd -g "$SOCK_GID" "$GROUP_NAME" || true
        fi
        if sudo -n usermod -aG "$GROUP_NAME" "$(id -un)"; then
            export DEVBOX_GROUPS_DONE=1
            exec sudo -n -E -u "$(id -un)" -H "$0" "$@"
        fi
        echo "warning: could not add user to docker socket group (is sudo available?)" >&2
    fi
fi

# --- Re-own home dirs/volumes that Docker created as root or that predate a HOST_UID/GID change ---
mkdir -p "$HOME/.copilot" "$HOME/.cache" "$HOME/.local/state" "$HOME/.config" 2>/dev/null || true
for d in .local .cache .config .copilot .npm-global .cargo .zsh-history; do
    p="$HOME/$d"
    if [ -d "$p" ] && find "$p" -maxdepth 3 ! -user "$(id -u)" -print -quit | grep -q .; then
        sudo -n chown -R "$(id -u):$(id -g)" "$p" || true
    fi
done

# --- SSH: copy the read-only host mount into ~/.ssh with correct permissions ---
if [ -d "$HOME/.ssh-host" ]; then
    mkdir -p "$HOME/.ssh"
    cp -rL "$HOME/.ssh-host/." "$HOME/.ssh/" 2>/dev/null || true
    chmod 700 "$HOME/.ssh"
    find "$HOME/.ssh" -type f -exec chmod 600 {} +
    find "$HOME/.ssh" -type f -name '*.pub' -exec chmod 644 {} +
fi
# Optional extra ssh config snippet from the compose file (SSH_EXTRA_CONFIG)
if [ -n "${SSH_EXTRA_CONFIG:-}" ]; then
    mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
    printf '%b\n' "$SSH_EXTRA_CONFIG" >> "$HOME/.ssh/config"
    chmod 600 "$HOME/.ssh/config"
fi

# --- Git identity ---
[ -n "${GIT_USER_NAME:-}" ]  && git config --global user.name  "$GIT_USER_NAME"
[ -n "${GIT_USER_EMAIL:-}" ] && git config --global user.email "$GIT_USER_EMAIL"
git config --global --add safe.directory '*'

# --- code-server defaults ---
# Machine settings are refreshed from the image on every start; your own
# User/settings.json (persisted in the volume) always takes precedence.
MACHINE_DIR="$HOME/.local/share/code-server/Machine"
mkdir -p "$MACHINE_DIR"
cp "$HOME/.default-vscode-settings.json" "$MACHINE_DIR/settings.json"

# Clipboard bridge extension (installed here too so existing code-server volumes get it)
code-server --install-extension /opt/clipbridge.vsix >/dev/null 2>&1 || true

# PASSWORD / HASHED_PASSWORD are read by code-server from the environment
# CS_CERT=true serves HTTPS with a self-signed cert (needed for the browser clipboard over plain IPs).
# --cert has an optional value, so it must come after the folder argument
CERT_ARGS=()
[ "${CS_CERT:-false}" = "true" ] && CERT_ARGS=(--cert)
# The docker daemon is the host's, so host paths must also exist here (as symlinks to the mounts).
# Needs absolute WORKSPACE / EXTRA_MOUNT in .env. The `docker` wrapper in zshrc maps $PWD to them.
link_host_path() {
  case "$1" in /*) ;; *) return 0 ;; esac
  p="${1%/}"
  [ -e "$p" ] && return 0
  sudo mkdir -p "$(dirname "$p")" && sudo ln -sfn "$2" "$p" || true
}
link_host_path "${HOST_WORKSPACE:-}" /workspace
link_host_path "${HOST_EXTRA:-}" /workspace/extra

exec code-server \
    --bind-addr 0.0.0.0:8080 \
    --auth "${CS_AUTH:-password}" \
    --disable-telemetry \
    "${@:-/workspace}" \
    "${CERT_ARGS[@]}"
