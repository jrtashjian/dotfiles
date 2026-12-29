#!/bin/bash

# Exit immediately if a command exits with a non-zero status
set -eEo pipefail

export DOTFILES_PATH="$HOME/.local/share/jrtashjian-dotfiles"
DOTFILES_REPO="jrtashjian/dotfiles"

# Check if we're already in the dotfiles repo
if ! ([ "$PWD" = "$DOTFILES_PATH" ] && git rev-parse --git-dir >/dev/null 2>&1); then
    # Clone or pull the dotfiles repo
    if [ -d "$DOTFILES_PATH" ]; then
        echo -e "\nPulling latest changes in dotfiles repo."
        cd "$DOTFILES_PATH"
        git pull >/dev/null
    else
        echo -e "\nCloning dotfiles from: https://github.com/${DOTFILES_REPO}.git"
        git clone "https://github.com/${DOTFILES_REPO}.git" "$DOTFILES_PATH" >/dev/null
    fi
fi

# Detect OS. Omarchy identifies itself as ID=omarchy in /etc/os-release
# (ID_LIKE=arch) and changes how everything below is installed, so it is
# detected before plain Arch.
detect_os() {
    case "$(uname -s)" in
        Darwin)
            echo "macos"
            ;;
        Linux)
            if [ ! -r /etc/os-release ]; then
                echo "Error: /etc/os-release not found. Unsupported Linux distribution." >&2
                exit 1
            fi

            # shellcheck disable=SC1091
            . /etc/os-release

            case "${ID:-}" in
                omarchy)
                    echo "omarchy"
                    ;;
                arch)
                    echo "arch"
                    ;;
                debian|ubuntu)
                    echo "debian"
                    ;;
                *)
                    echo "Error: Unsupported Linux distribution '${ID:-unknown}'." >&2
                    exit 1
                    ;;
            esac
            ;;
        *)
            echo "Error: Unsupported operating system '$(uname -s)'." >&2
            exit 1
            ;;
    esac
}

os=$(detect_os)

# Replace the target with a symlink. An existing file or directory is deleted.
create_symlink() {
    local target="$1"
    local source="$2"
    if [ -L "$target" ] && [ "$(readlink "$target")" = "$source" ]; then
        echo "Symlink $target already exists and is correct."
        return
    fi
    mkdir -p "$(dirname "$target")"
    rm -rf "$target"
    ln -snf "$source" "$target"
    echo "Created symlink $target -> $source"
}

# Helper function to parse source:target pair and return requested part
parse_pair() {
    local pair="$1"
    local part="$2"
    IFS=':' read -r source target <<< "$pair"
    case "$part" in
        source) echo "$source" ;;
        target) echo "$target" ;;
        *) echo "Invalid part: $part" >&2; return 1 ;;
    esac
}

# Ensure config directory exists
if [ ! -d "$DOTFILES_PATH/config" ]; then
    echo "Error: $DOTFILES_PATH/config does not exist."
    exit 1
fi

# Symlink whole config directories into ~/.config
link_config_dirs() {
    local folder_name
    for folder_name in ghostty git nvim opencode; do
        create_symlink "$HOME/.config/$folder_name" "$DOTFILES_PATH/config/$folder_name"
    done
}

# Fill ~/.gitconfig.local. On Omarchy, copy from ~/.config/git/config first.
# Ask for any missing name, email, or signing key.
ensure_git_identity() {
    local file="$HOME/.gitconfig.local"
    local old_config="$HOME/.config/git/config"
    local name="" email="" signingkey=""

    if [ -f "$file" ]; then
        name=$(git config --file "$file" --get user.name || true)
        email=$(git config --file "$file" --get user.email || true)
        signingkey=$(git config --file "$file" --get user.signingkey || true)
    elif [ "$os" = "omarchy" ] && [ -f "$old_config" ] && [ ! -L "$HOME/.config/git" ]; then
        name=$(git config --file "$old_config" --get user.name || true)
        email=$(git config --file "$old_config" --get user.email || true)
        signingkey=$(git config --file "$old_config" --get user.signingkey || true)
        if [ -n "$name$email$signingkey" ]; then
            echo "Migrated git identity from ~/.config/git/config"
        fi
    fi

    [ "$name" = "AUTHORNAME" ] && name=""
    [ "$email" = "AUTHOREMAIL" ] && email=""
    [ "$signingkey" = "SIGNINGKEY" ] && signingkey=""

    if [ -z "$name" ] || [ -z "$email" ] || [ -z "$signingkey" ]; then
        if [ -t 0 ]; then
            echo "Missing git name, email, or signing key. The key is the public key from 1Password."
            if [ -z "$name" ]; then
                read -r -p "Name: " name || true
            fi
            if [ -z "$email" ]; then
                read -r -p "Email: " email || true
            fi
            if [ -z "$signingkey" ]; then
                read -r -p "SSH signing public key: " signingkey || true
            fi
        fi
    fi

    [ -n "$name" ] && git config --file "$file" user.name "$name"
    [ -n "$email" ] && git config --file "$file" user.email "$email"
    [ -n "$signingkey" ] && git config --file "$file" user.signingkey "$signingkey"

    if [ -z "$name" ] || [ -z "$email" ] || [ -z "$signingkey" ]; then
        echo "Warning: git identity is still incomplete. Commits will fail until it is filled in." >&2
    fi
}

# Symlink individual files
symlink_files() {
    local pairs=(
        "$DOTFILES_PATH/config/starship.toml:$HOME/.config/starship.toml"
        "$DOTFILES_PATH/config/git/ssh-sign:$HOME/.local/bin/git-ssh-sign"
    )
    if [ "$os" = "omarchy" ]; then
        # bash is Omarchy's shell; this .bashrc carries Omarchy's preamble
        # (aliases, functions, starship, mise activation) plus personal additions
        pairs+=("$DOTFILES_PATH/config/bash/.bashrc:$HOME/.bashrc")
    else
        pairs+=(
            "$DOTFILES_PATH/config/zsh/.zshrc:$HOME/.zshrc"
            "$DOTFILES_PATH/config/zsh/.aliases:$HOME/.aliases"
        )
    fi

    local pair source target
    for pair in "${pairs[@]}"; do
        source=$(parse_pair "$pair" "source")
        target=$(parse_pair "$pair" "target")
        create_symlink "$target" "$source"
    done
}

# Copy files that should only be created if they don't exist
copy_files_if_missing() {
    local pairs=(
        "$DOTFILES_PATH/config/git/.gitconfig.local.example:$HOME/.gitconfig.local"
    )

    local pair source target
    for pair in "${pairs[@]}"; do
        source=$(parse_pair "$pair" "source")
        target=$(parse_pair "$pair" "target")
        if [ ! -f "$target" ]; then
            cp "$source" "$target"
            echo "Copied $(basename "$source") to $target"
        fi
    done
}

# Install the Fira Code Nerd Font if not already present
install_nerd_font() {
    if ! fc-list :family | grep -i "firacode nerd font" >/dev/null 2>&1; then
        echo "Installing Fira Code Nerd Font..."
        mkdir /tmp/firacode
        curl -L https://github.com/ryanoasis/nerd-fonts/releases/download/v3.4.0/FiraCode.zip -o /tmp/firacode/firacode.zip
        unzip /tmp/firacode/firacode.zip -d /tmp/firacode
        sudo mkdir -p "$HOME/.local/share/fonts"
        sudo mv /tmp/firacode/*.ttf "$HOME/.local/share/fonts/"
        rm -rf /tmp/firacode
    fi
}

# Install packages for non-Omarchy systems
install_packages() {
    local os="$1"
    echo "Installing packages for $os..."

    case "$os" in
        macos)
            if ! command -v brew >/dev/null 2>&1; then
                echo "Installing Homebrew..."
                /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
            fi
            brew install git zsh tmux neovim ghostty font-fira-code-nerd-font jq gh ripgrep fd php composer tree-sitter-cli
            ;;
        debian)
            # obtain sudo privileges upfront
            sudo -v || { echo "Error: This script requires sudo privileges." >&2; exit 1; }

            # Setup GitHub CLI repository
            sudo mkdir -p -m 755 /etc/apt/keyrings
            curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg | sudo gpg --dearmor -o /etc/apt/keyrings/githubcli-archive-keyring.gpg
            sudo chmod go+r /etc/apt/keyrings/githubcli-archive-keyring.gpg
            echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/githubcli-archive-keyring.gpg] https://cli.github.com/packages stable main" | sudo tee /etc/apt/sources.list.d/github-cli.list > /dev/null

            sudo apt update -qqq
            sudo apt install -y git zsh tmux gh jq ripgrep fd-find wl-clipboard php-cli composer

            # Install latest version of Neovim
            curl -LO https://github.com/neovim/neovim/releases/latest/download/nvim-linux-x86_64.tar.gz
            sudo rm -rf /opt/nvim-linux-x86_64
            sudo tar -C /opt -xzf nvim-linux-x86_64.tar.gz
            rm nvim-linux-x86_64.tar.gz

            install_nerd_font
            ;;
        arch)
            sudo pacman -S --needed git zsh tmux neovim ghostty ttf-fira-code jq github-cli ripgrep fd wl-clipboard php composer

            install_nerd_font
            ;;
        *)
            echo "Error: No package installation defined for '$os'." >&2
            exit 1
            ;;
    esac

    # Install Starship on all non-Omarchy platforms (Omarchy ships it)
    if ! command -v starship >/dev/null 2>&1; then
        echo "Installing Starship..."
        /bin/sh -c "$(curl -fsSL https://starship.rs/install.sh)" -- --yes
    fi

    # Set zsh as the login shell for the current user (Omarchy stays on bash)
    if [ "$SHELL" != "/bin/zsh" ]; then
        echo "Setting zsh as the default shell..."
        sudo chsh -s /bin/zsh "$USER"
    fi
}

# Install NVM, the latest Node.js LTS, and global npm packages
install_node() {
    export NVM_DIR="$HOME/.nvm"

    if [ ! -s "$NVM_DIR/nvm.sh" ]; then
        echo "Installing NVM..."
        # PROFILE=/dev/null skips modifying shell profiles; .zshrc already sources NVM
        curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.8/install.sh | PROFILE=/dev/null bash
    fi

    # Load NVM into the current shell
    # shellcheck disable=SC1091
    \. "$NVM_DIR/nvm.sh"

    echo "Installing latest Node.js LTS..."
    nvm install --lts
    nvm alias default 'lts/*'
    nvm use default

    echo "Installing global npm packages..."
    npm install -g chrome-devtools-mcp @playwright/mcp
}

# Install OpenCode if not already installed
install_opencode() {
    if ! command -v opencode >/dev/null 2>&1 && [ ! -x "$HOME/.opencode/bin/opencode" ]; then
        echo "Installing OpenCode..."
        # --no-modify-path avoids duplicate PATH edits; .zshrc already adds ~/.opencode/bin
        curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
    fi
}

# Install software the Omarchy way, through the omarchy CLI, so packages,
# fonts, tools, and agents are tracked and kept current by `omarchy update`.
install_omarchy() {
    echo "Setting up Omarchy..."

    # Ghostty as the default terminal. A default config is only copied when
    # ~/.config/ghostty doesn't exist yet, and the symlinks below replace it
    # with this repo's config, which imports Omarchy's generated theme colors.
    omarchy install terminal ghostty

    # neovim first: `omarchy default editor` does not return if nvim is missing.
    omarchy pkg add neovim github-cli jq ripgrep fd wl-clipboard ttf-firacode-nerd

    omarchy default editor nvim

    # --select sets the default and returns. Without it, OpenCode launches and bootstrap stops.
    # A symlink here would make the commands below write into this repo.
    if [ -L "$HOME/.config/opencode" ]; then
        rm "$HOME/.config/opencode"
    fi
    omarchy install ai cli opencode
    omarchy default agent --select opencode

    # FiraCode Nerd Font as the system monospace font
    omarchy font set "FiraCode Nerd Font"

    # Node.js and PHP through mise, Omarchy's tool manager. `omarchy update`
    # keeps mise tools current, and mise reads .nvmrc files natively, so no NVM.
    if [ -z "$(mise current node 2>/dev/null)" ]; then
        omarchy install dev-env node
    fi
    if [ -z "$(mise current php 2>/dev/null)" ]; then
        omarchy install dev-env php
    fi

    # Global npm packages: MCP servers for OpenCode
    mise x -- npm install -g chrome-devtools-mcp @playwright/mcp
}

# Allow the OpenCode mobile app to pair over the network
allow_opencode_port() {
    if command -v ufw >/dev/null 2>&1; then
        echo "Allowing OpenCode port 49374/tcp..."
        sudo ufw allow 49374/tcp comment 'opencode'
    else
        echo "ufw not found; skipping OpenCode firewall rule."
    fi
}

# Main setup
# ~/.agents is this repo's config/agents, so Omarchy's agent setup does not replace it.
create_symlink "$HOME/.agents" "$DOTFILES_PATH/config/agents"
if [ "$os" = "omarchy" ] && command -v omarchy-agent-skills-link >/dev/null 2>&1; then
    omarchy-agent-skills-link
fi

if [ "$os" = "omarchy" ]; then
    install_omarchy
    ensure_git_identity
    link_config_dirs
    symlink_files
    copy_files_if_missing
    allow_opencode_port
else
    link_config_dirs
    symlink_files
    install_packages "$os"
    ensure_git_identity
    copy_files_if_missing
    install_node
    install_opencode
    allow_opencode_port
fi
