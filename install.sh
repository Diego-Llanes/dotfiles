#!/usr/bin/env bash
set -euo pipefail

OS=""

usage() {
  cat <<EOF
Usage: $(basename "$0") [-o macos|linux] [-h]
  -o   override auto-detection (macos|linux)
  -h   show help
EOF
}

while getopts ':o:h' opt; do
  case "$opt" in
    o)
      case "$OPTARG" in
        linux|Linux) OS="linux" ;;
        macos|MacOS|darwin|Darwin) OS="macos" ;;
        *) echo "error: -o must be 'macos' or 'linux'" >&2; usage; exit 2 ;;
      esac
      ;;
    h) usage; exit 0 ;;
    :) echo "error: -$OPTARG requires an argument" >&2; usage; exit 2 ;;
    \?) echo "error: unknown option -$OPTARG" >&2; usage; exit 2 ;;
  esac
done
shift $((OPTIND-1))

if [[ -z "${OS}" ]]; then
  case "$(uname -s)" in
    Darwin) OS="macos" ;;
    Linux)  OS="linux" ;;
    *) echo "error: unsupported OS: $(uname -s)" >&2; exit 3 ;;
  esac
fi

have_brew() { command -v brew >/dev/null 2>&1; }

ensure_brew_in_path() {
  if [[ "$OS" == "macos" ]]; then
    if [[ -x /opt/homebrew/bin/brew ]]; then
      eval "$(/opt/homebrew/bin/brew shellenv)"
    elif [[ -x /usr/local/bin/brew ]]; then
      eval "$(/usr/local/bin/brew shellenv)"
    fi
  else
    if [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then
      eval "$(/home/linuxbrew/.linuxbrew/bin/brew shellenv)"
    fi
  fi
}

if ! have_brew; then ensure_brew_in_path; fi
if ! have_brew; then
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ensure_brew_in_path
fi
if ! have_brew; then echo "error: brew not found after install" >&2; exit 4; fi

# if we dont do this its not safe on all operating systems
brew_has() { brew list --versions "$1" >/dev/null 2>&1; }
brew_install_safe() { brew_has "$1" || brew install "$@"; }

brew_cask_has() { brew list --cask --versions "$1" >/dev/null 2>&1; }
brew_cask_install_safe() {
  if [[ "$OS" == "macos" ]]; then
    brew_cask_has "$1" || brew install --cask "$@"
  else
    echo "skipping cask '$1', it prolly aint available on linux :("
  fi
}

# cli tools allowed by both linux and macos
CLI_TOOLS=("nvim" "vim" "eza" "yazi" "zoxide" "fzf" "tmux" "git" "stow" "lazygit" "gh")
for tool in "${CLI_TOOLS[@]}"; do
    brew_install_safe $tool
done;

# macos only :(
GUI_TOOLS=("firefox" "slack")
for tool in "${GUI_TOOLS[@]}"; do
    brew_cask_install_safe  $tool
done;

# append/update zshrc block with brew
ZSHRC="${ZDOTDIR:-$HOME}/.zshrc"
START="# >>> diego-brew-shellenv >>>"
END="# <<< diego-brew-shellenv <<<"

BREW_BIN="$(command -v brew || true)"
if [[ -z "${BREW_BIN}" ]]; then
  if   [[ -x /opt/homebrew/bin/brew ]]; then BREW_BIN=/opt/homebrew/bin/brew
  elif [[ -x /usr/local/bin/brew ]]; then BREW_BIN=/usr/local/bin/brew
  elif [[ -x /home/linuxbrew/.linuxbrew/bin/brew ]]; then BREW_BIN=/home/linuxbrew/.linuxbrew/bin/brew
  else
    echo "warning: cannot resolve brew path for zshrc; skipping brew block in ur zshrc" >&2
    BREW_BIN=""
  fi
fi

mkdir -p "$(dirname "$ZSHRC")"
touch "$ZSHRC"

remove_block() {
  local start="$1" end="$2" file="$3" tmp
  tmp="$(mktemp)"
  awk -v s="$start" -v e="$end" '
    BEGIN{inblk=0}
    $0==s{inblk=1; next}
    $0==e{inblk=0; next}
    !inblk{print}
  ' "$file" > "$tmp" && mv "$tmp" "$file"
}

append_block() {
  local start="$1" end="$2" file="$3"
  shift 3
  {
    echo "$start"
    printf '%s\n' "$@"
    echo "$end"
  } >> "$file"
}

if [[ -n "$BREW_BIN" ]]; then
  remove_block "$START" "$END" "$ZSHRC"
  append_block "$START" "$END" "$ZSHRC" \
    "# Homebrew shellenv (added $(date -u +'%Y-%m-%dT%H:%M:%SZ'))" \
    "if [ -x \"$BREW_BIN\" ]; then" \
    "  eval \"\$($BREW_BIN shellenv)\"" \
    "fi"
  echo "Updated $ZSHRC with brew shellenv block."
fi

# install oh my zsh
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
  sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
else
  echo "Oh My Zsh already installed; skipping."
fi

# install p10k
P10K_DIR="$HOME/powerlevel10k"
P10K_START="# >>> diego-p10k >>>"
P10K_END="# <<< diego-p10k <<<"
if [[ ! -d "$P10K_DIR" ]]; then
  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$P10K_DIR"
else
  echo "p10k already present; skipping clone."
fi
remove_block "$P10K_START" "$P10K_END" "$ZSHRC"
append_block "$P10K_START" "$P10K_END" "$ZSHRC" \
  "if [ -r \"$P10K_DIR/powerlevel10k.zsh-theme\" ]; then" \
  "  source \"$P10K_DIR/powerlevel10k.zsh-theme\"" \
  "fi"

# install tpm
TPM_DIR="$HOME/.tmux/plugins/tpm"
if [[ ! -d "$TPM_DIR" ]]; then
  git clone https://github.com/tmux-plugins/tpm "$TPM_DIR"
else
  echo "TPM already present; skipping."
fi

# install uv
curl -LsSf https://astral.sh/uv/install.sh | sh

if command -v stow >/dev/null 2>&1; then
  for d in */; do
    read -r -p "do you want to symlink the contents of '${d}' to '${HOME}?' [y/N] (or just enter to continue) " ans
    [[ -z "$ans" || "$ans" =~ ^[Yy]$ ]] || { echo "Skipped ${d%/}."; continue; }
    # success
    if stow -t "$HOME" -R "${d%/}"; then
      echo "Stowed ${d%/}."
      continue
    fi

    echo "stow conflict for ${d%/}."
    read -r -p "overwrite existing files into '${d%/}' (stow --adopt and then git reset)? [y/N] " overwrite
    if [[ "$overwrite" =~ ^[Yy]$ ]]; then
      if stow -t "$HOME" -R --adopt "${d%/}"; then
        # After adopt, restore repo contents so only the symlinks remain changed.
        if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
          git checkout -- "${d%/}"   # restore tracked files in that package dir
        fi
        echo "successfully overwrote the contents of ${d%/}!"
      else
        echo "overwrite failed for ${d%/}... please resolve manually. :("
      fi
    else
      echo "skipping stow for ${d%/}."
    fi
  done
    echo "done stowing!!! everything is all swagadellic now!!"
else
  echo "stow not is not installed, we probably tried to and something weird happened, please install `stow`"
fi
