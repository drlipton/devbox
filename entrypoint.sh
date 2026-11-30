#!/usr/bin/env bash
set -euo pipefail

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

# PASSWORD / HASHED_PASSWORD are read by code-server from the environment
exec code-server \
    --bind-addr 0.0.0.0:8080 \
    --auth "${CS_AUTH:-password}" \
    --disable-telemetry \
    "${@:-/workspace}"
