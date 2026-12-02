FROM ubuntu:24.04

ARG TARGETARCH
ARG USERNAME=dev
ARG HOST_UID=1000
ARG HOST_GID=1000
# Your nvim config lives in a subdirectory of this repo
ARG NVIM_CONFIG_REPO=https://github.com/drlipton/dotfiles
ARG NVIM_CONFIG_SUBDIR=nvim
ARG NODE_MAJOR=22

ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8 \
    TERM=xterm-256color \
    COLORTERM=truecolor

# ---- System packages & general dev tools ------------------------------------
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates curl wget gnupg locales tzdata \
        git openssh-client rsync unzip zip xz-utils tar \
        zsh tmux fzf ripgrep fd-find bat jq htop tree less file sudo \
        build-essential pkg-config cmake clang clangd gdb \
        python3 python3-pip python3-venv python-is-python3 pipx \
        xclip dnsutils iputils-ping netcat-openbsd \
    && locale-gen en_US.UTF-8 \
    && ln -s /usr/bin/fdfind /usr/local/bin/fd \
    && ln -s /usr/bin/batcat /usr/local/bin/bat \
    && rm -rf /var/lib/apt/lists/*

# ---- Node.js (needed by Mason/LSPs, copilot.lua, pyright, ...) ---------------
RUN curl -fsSL https://deb.nodesource.com/setup_${NODE_MAJOR}.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && npm install -g tree-sitter-cli neovim \
    && rm -rf /var/lib/apt/lists/*

# ---- Docker CLI + compose/buildx (talks to the host daemon via the mounted socket) ----
RUN install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://download.docker.com/linux/ubuntu/gpg -o /etc/apt/keyrings/docker.asc \
    && echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/ubuntu noble stable" > /etc/apt/sources.list.d/docker.list \
    && apt-get update && apt-get install -y --no-install-recommends docker-ce-cli docker-compose-plugin docker-buildx-plugin \
    && rm -rf /var/lib/apt/lists/*

# ---- Clipboard bridge: VS Code web can't deliver OSC 52 to the real clipboard, so an extension
# (server side) exposes it on a unix socket; clipc/clipp are the clients used by nvim/tmux/shell.
COPY clipbridge /tmp/clipbridge
RUN install -m 0755 /tmp/clipbridge/bin/clipc /tmp/clipbridge/bin/clipp /usr/local/bin/ \
    && cd /tmp/clipbridge \
    && npx --yes @vscode/vsce package --allow-missing-repository --skip-license --no-dependencies -o /opt/clipbridge.vsix \
    && rm -rf /tmp/clipbridge ~/.npm

# ---- Go ---------------------------------------------------------------------
RUN GOVER="$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -n1)" \
    && curl -fsSL "https://go.dev/dl/${GOVER}.linux-${TARGETARCH}.tar.gz" | tar -C /usr/local -xz

# ---- Latest stable Neovim (prebuilt) ----------------------------------------
RUN case "${TARGETARCH}" in amd64) NV=nvim-linux-x86_64;; arm64) NV=nvim-linux-arm64;; esac \
    && curl -fsSL "https://github.com/neovim/neovim/releases/latest/download/${NV}.tar.gz" | tar -C /opt -xz \
    && ln -s /opt/${NV}/bin/nvim /usr/local/bin/nvim

# ---- fastfetch + code-server + lazygit --------------------------------------
RUN case "${TARGETARCH}" in amd64) FA=amd64; LA=x86_64;; arm64) FA=aarch64; LA=arm64;; esac \
    && curl -fsSL -o /tmp/fastfetch.deb \
        "https://github.com/fastfetch-cli/fastfetch/releases/latest/download/fastfetch-linux-${FA}.deb" \
    && apt-get install -y /tmp/fastfetch.deb \
    && LG="$(curl -fsSL https://api.github.com/repos/jesseduffield/lazygit/releases/latest | jq -r .tag_name | tr -d v)" \
    && curl -fsSL "https://github.com/jesseduffield/lazygit/releases/latest/download/lazygit_${LG}_Linux_${LA}.tar.gz" \
        | tar -C /usr/local/bin -xz lazygit \
    && curl -fsSL https://code-server.dev/install.sh | sh \
    && rm -rf /tmp/fastfetch.deb /var/lib/apt/lists/*

# ---- Nerd Font served by code-server itself (browser has no access to container fonts) --
# MesloLGS NF is the font powerlevel10k is designed for; local() lets an installed copy win.
RUN D=/usr/lib/code-server/lib/vscode/out/vs/code/browser/workbench \
    && mkdir -p $D/fonts \
    && B=https://github.com/romkatv/powerlevel10k-media/raw/master \
    && curl -fsSL -o "$D/fonts/MesloLGS-Regular.ttf"     "$B/MesloLGS%20NF%20Regular.ttf" \
    && curl -fsSL -o "$D/fonts/MesloLGS-Bold.ttf"        "$B/MesloLGS%20NF%20Bold.ttf" \
    && curl -fsSL -o "$D/fonts/MesloLGS-Italic.ttf"      "$B/MesloLGS%20NF%20Italic.ttf" \
    && curl -fsSL -o "$D/fonts/MesloLGS-BoldItalic.ttf"  "$B/MesloLGS%20NF%20Bold%20Italic.ttf" \
    && for s in "Regular normal 400" "Bold normal 700" "Italic italic 400" "BoldItalic italic 700"; do \
         set -- $s; \
         printf "@font-face{font-family:'MesloLGS NF';src:local('MesloLGS NF %s'),url('fonts/MesloLGS-%s.ttf') format('truetype');font-style:%s;font-weight:%s;font-display:block}\n" "$1" "$1" "$2" "$3" >> $D/workbench.css; \
       done

# ---- pokemon-colorscripts (used by the fastfetch greeting) ------------------
RUN git clone --depth 1 https://gitlab.com/phoneybadger/pokemon-colorscripts.git /tmp/pcs \
    && cd /tmp/pcs && ./install.sh \
    && rm -rf /tmp/pcs

# ---- Non-root user (Ubuntu 24.04 ships an 'ubuntu' user at uid 1000) --------
RUN userdel -r ubuntu 2>/dev/null || true; groupdel ubuntu 2>/dev/null || true; \
    groupadd -g ${HOST_GID} ${USERNAME} \
    && useradd -m -u ${HOST_UID} -g ${HOST_GID} -s /usr/bin/zsh ${USERNAME} \
    && echo "${USERNAME} ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/${USERNAME} \
    && chmod 0440 /etc/sudoers.d/${USERNAME} \
    && mkdir -p /workspace && chown ${USERNAME}:${USERNAME} /workspace

USER ${USERNAME}
ENV HOME=/home/${USERNAME} \
    SHELL=/usr/bin/zsh
WORKDIR /home/${USERNAME}
# Pre-create volume mount points so named volumes are owned by the user
RUN mkdir -p ~/.local/share/code-server ~/.local/share/nvim ~/.local/state ~/.cache ~/.copilot ~/.config/gh ~/.config/github-copilot ~/.npm-global ~/.cargo/registry ~/.zsh-history \
    && npm config set prefix ~/.npm-global
ENV PATH=/home/${USERNAME}/.npm-global/bin:/home/${USERNAME}/.cargo/bin:/home/${USERNAME}/.local/bin:/usr/local/go/bin:/home/${USERNAME}/go/bin:${PATH}

# ---- Rust & Python tooling (per-user) ---------------------------------------
RUN curl -fsSL https://sh.rustup.rs | sh -s -- -y --profile default -c rust-analyzer \
    && curl -LsSf https://astral.sh/uv/install.sh | sh

# ---- zsh: oh-my-zsh + powerlevel10k -----------------------------------------
RUN RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)" "" --unattended \
    && git clone --depth 1 https://github.com/romkatv/powerlevel10k.git ~/.oh-my-zsh/custom/themes/powerlevel10k
COPY --chown=${USERNAME}:${USERNAME} config/zshrc /home/${USERNAME}/.zshrc
COPY --chown=${USERNAME}:${USERNAME} config/zshenv /home/${USERNAME}/.zshenv
COPY --chown=${USERNAME}:${USERNAME} config/p10k.zsh /home/${USERNAME}/.p10k.zsh
COPY --chown=${USERNAME}:${USERNAME} config/dir_colors /home/${USERNAME}/.dir_colors

# ---- tmux: tpm + plugins pinned as in your tmux.conf ------------------------
RUN mkdir -p ~/.tmux/plugins \
    && git clone --depth 1 https://github.com/tmux-plugins/tpm ~/.tmux/plugins/tpm \
    && git clone --depth 1 https://github.com/tmux-plugins/tmux-sensible ~/.tmux/plugins/tmux-sensible \
    && git clone --depth 1 --branch v0.3.0 https://github.com/catppuccin/tmux ~/.tmux/plugins/tmux
COPY --chown=${USERNAME}:${USERNAME} config/tmux.conf /home/${USERNAME}/.tmux.conf

# ---- Neovim config + plugin pre-install -------------------------------------
RUN git clone --depth 1 ${NVIM_CONFIG_REPO} /tmp/nvimcfg \
    && mkdir -p ~/.config && cp -r /tmp/nvimcfg/${NVIM_CONFIG_SUBDIR} ~/.config/nvim && rm -rf /tmp/nvimcfg
# Route yank/paste through the clipboard bridge (overrides the OSC 52 setup)
COPY --chown=${USERNAME}:${USERNAME} config/nvim-clipboard.lua /home/${USERNAME}/.config/nvim/plugin/zz-clipbridge.lua
# Pre-install plugins (vim.pack), treesitter parsers and Mason LSPs.
# Best effort: a failure here (e.g. offline build) just means they install on first launch
COPY --chown=${USERNAME}:${USERNAME} config/nvim-warmup.lua /tmp/nvim-warmup.lua
RUN timeout 1200 nvim --headless -c "luafile /tmp/nvim-warmup.lua" -c qa || true; rm -f /tmp/nvim-warmup.lua

# ---- code-server: Catppuccin theme + icons + defaults -----------------------
RUN code-server --install-extension Catppuccin.catppuccin-vsc \
    && code-server --install-extension Catppuccin.catppuccin-vsc-icons \
    && code-server --install-extension rust-lang.rust-analyzer \
    && code-server --install-extension ms-python.python \
    && code-server --install-extension golang.go \
    && code-server --install-extension vscodevim.vim \
    && code-server --install-extension tamasfe.even-better-toml \
    && code-server --install-extension redhat.vscode-yaml \
    && code-server --install-extension ms-azuretools.vscode-docker
COPY --chown=${USERNAME}:${USERNAME} config/vscode-settings.json /home/${USERNAME}/.default-vscode-settings.json
COPY --chown=${USERNAME}:${USERNAME} --chmod=755 entrypoint.sh /usr/local/bin/entrypoint.sh

WORKDIR /workspace
EXPOSE 8080
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
