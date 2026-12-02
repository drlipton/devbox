# devbox

A containerised dev environment served in the browser via [code-server](https://github.com/coder/code-server).

Includes: zsh (oh-my-zsh + powerlevel10k + pokemon fastfetch), tmux (Catppuccin), latest Neovim
with the config from `drlipton/dotfiles`, Rust, Python (+uv), Go, Node, C/C++ toolchain,
lazygit, Docker CLI, sudo, and Catppuccin Mocha + MesloLGS Nerd Font in the web UI.

## Quick start

```bash
cp .env.example .env     # then edit it
mkdir -p workspace extra ssh   # created as you, not root (Docker would create them as root)
docker compose up -d --build
```

The first build takes about 5 minutes (it pre-installs nvim plugins, treesitter parsers and LSPs).
Open `http://localhost:48080` and log in with `PASSWORD` from `.env`.

### Reaching it from another computer

By default the port is bound to `127.0.0.1`. Use an SSH tunnel:

```bash
ssh -L 48080:localhost:48080 user@buildserver
```

Then browse to `http://localhost:48080`. Clipboard features need HTTPS or `localhost`; if you browse via `http://<ip>:port`, set `CS_CERT=true` and use `https://`.
To expose it directly, set `BIND_ADDR` in `.env` (and put TLS in front of it).

## Configuration (`.env`)

| Variable | Purpose |
| --- | --- |
| `PASSWORD` | code-server login (required) |
| `PORT`, `BIND_ADDR` | Published port (default 48080) / bind address |
| `HOST_UID`, `HOST_GID` | Match your host user so mounted files are writable |
| `CS_CERT` | `true` = HTTPS with a self-signed cert (needed for clipboard when not using `localhost`) |
| `WORKSPACE` | Host folder mounted at `/workspace` (default `./workspace`) |
| `EXTRA_MOUNT` | Extra host folder mounted at `/workspace/extra` |
| `SSH_DIR` | Folder with keys/`config`/`known_hosts`, copied read-only into `~/.ssh` at start |
| `SSH_EXTRA_CONFIG` | Extra `~/.ssh/config` entries (`\n`-separated) |
| `GIT_USER_NAME`, `GIT_USER_EMAIL` | Git identity |
| `MEM_LIMIT`, `CPUS`, `TZ` | Resource limits, timezone |

More mounts: create `compose.override.yaml` (merged automatically, git-ignored).
SSH agent forwarding and `network_mode: host` are available as commented options in `compose.yaml`.

## Notes

- **Docker socket:** mounted so `docker` works inside the container. This is effectively root on
  the host. Remove the socket line in `compose.yaml` for a fully isolated container.
- **sudo:** passwordless. For a locked-down box, add `cap_drop: [ALL]` and
  `security_opt: ["no-new-privileges:true"]` (sudo will stop working).
- **Terminal:** the default VS Code terminal profile opens zsh, then tmux session `dev` with nvim.
  Other profiles: "zsh (auto tmux)" and "zsh (no tmux)".
- **Clipboard:** VS Code's web terminal cannot deliver OSC 52 (what nvim/tmux normally use) to the real
  clipboard, so `clipbridge/` contains a small extension plus two tools: `clipc` (stdin -> browser/OS
  clipboard) and `clipp` (print the clipboard). nvim yank/paste (`y`, `p`, `"+`), tmux copy-mode (`y`)
  and the shell (`echo hi | pbcopy`, `pbpaste`) all use them, so copy/paste works both ways with
  Windows. Needs HTTPS or `localhost`, and the browser may ask once for clipboard permission.
  Reading the browser clipboard needs a secure context, so by default nvim `p` pastes nvim's own
  yanks; paste text from Windows with Ctrl+Shift+V (works everywhere). Set `CLIPBRIDGE_READ=1` to let
  `p`/`pbpaste` read the browser clipboard (HTTPS/localhost + permission).
- **Settings:** image defaults are written to code-server's Machine settings on every start;
  your own User settings (persisted in a volume) take precedence.
- **Customising:** edit files in `config/` and rebuild. The nvim config repo can be changed with
  `NVIM_CONFIG_REPO` (and `NVIM_CONFIG_SUBDIR` build arg).
- **Versions are not pinned**; builds pull the latest releases.

## Layout

```
Dockerfile        image definition
compose.yaml      service, volumes, limits
entrypoint.sh     ssh/git setup, settings, starts code-server
clipbridge/       VS Code extension + clipc/clipp tools for the browser clipboard
config/           zshrc, zshenv, p10k.zsh, dir_colors, tmux.conf, VS Code settings, nvim warmup
```

## Troubleshooting: permission denied on /workspace
`HOST_UID` / `HOST_GID` in `.env` must match the user that owns your mounted folders
(`id -u`, `id -g` on the Docker host; they are baked in at build time, so run
`docker compose up -d --build` after changing them). Make sure `.env` sets each only once.
Named volumes are re-owned automatically at start if the UID changed. Use absolute paths for
`WORKSPACE` / `EXTRA_MOUNT`, and create the folders first, otherwise Docker creates them as root.
