#!/usr/bin/env bash
set -euo pipefail

OS=""

if [[ -t 1 ]]; then
  BOLD=$'\e[1m'
  DIM=$'\e[2m'
  RED=$'\e[31m'
  GRN=$'\e[32m'
  YEL=$'\e[33m'
  BLU=$'\e[34m'
  MAG=$'\e[35m'
  CYA=$'\e[36m'
  RST=$'\e[0m'
else
  BOLD='' DIM='' RED='' GRN='' YEL='' BLU='' MAG='' CYA='' RST=''
fi


ui_header() { printf "\n${BOLD}${CYA}==>${RST} ${BOLD}%s${RST}\n" "$*"; }
ui_info()   { printf "${BLU}✧${RST} %s\n" "$*"; }
ui_ok()     { printf "${GRN}✓${RST} %s\n" "$*"; }
ui_warn()   { printf "${YEL}!${RST} %s\n" "$*"; }
ui_err()    { printf "${RED}✗${RST} %s\n" "$*" >&2; }


ui_prompt() {
  # usage: ui_prompt "Message [Y/n]"    (prints only; does not read)
  printf "${MAG}?${RST} ${BOLD}%s${RST} " "$1"
}

ui_confirm_yes() (
  # default YES on empty input
  local prompt="$1"; local ans
  if [[ ! -t 0 ]]; then return 0; fi
  ui_prompt "${prompt} ${DIM}[Y/n]${RST}"
  read -r ans
  [[ -z "$ans" || "$ans" =~ ^[Yy]$ ]]
)

ui_confirm_no() (
  # default NO on empty input
  local prompt="$1"; local ans
  if [[ ! -t 0 ]]; then return 1; fi
  ui_prompt "${prompt} ${DIM}[y/N]${RST}"
  read -r ans
  [[ "$ans" =~ ^[Yy]$ ]]
)


printf "${BOLD}${MAG}dotfiles bootstrap${RST}\n"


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
        *) ui_err "error: -o must be 'macos' or 'linux'"; usage; exit 2 ;;
      esac
      ;;
    h) usage; exit 0 ;;
    :) ui_err "error: -$OPTARG requires an argument"; usage; exit 2 ;;
    \?) ui_err "error: unknown option -$OPTARG"; usage; exit 2 ;;
  esac
done
shift $((OPTIND-1))


ui_header "Detecting operating system"

if [[ -z "${OS}" ]]; then
  case "$(uname -s)" in
    Darwin) OS="macos" ;;
    Linux)  OS="linux" ;;
    *) ui_err "error: unsupported OS: $(uname -s)"; exit 3 ;;
  esac
fi

ui_ok "OS set to '${OS}'"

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

ui_header "Ensuring Homebrew is installed and on PATH"
if ! have_brew; then ensure_brew_in_path; fi
if ! have_brew; then
  ui_info "Installing Homebrew (this may take a while)..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ensure_brew_in_path
fi
if ! have_brew; then ui_err "error: brew not found after install"; exit 4; fi
ui_ok "brew is ready"

# if we dont do this its not safe on all operating systems
brew_has() { brew list --versions "$1" >/dev/null 2>&1; }
brew_install_safe() {
  local pkg="$1"
  if brew_has "$pkg"; then
    ui_info "already installed: ${pkg}"
    return 0
  fi
  ui_info "installing: ${pkg}"
  if brew install "$@"; then
    ui_ok "installed: ${pkg}"
    return 0
  else
    local rc=$?
    ui_err "failed to install: ${pkg} (exit code ${rc})"
    return $rc
  fi
}

brew_cask_has() { brew list --cask --versions "$1" >/dev/null 2>&1; }
brew_cask_install_safe() {
  local pkg="$1"
  if [[ "$OS" == "macos" ]]; then
    if brew_cask_has "$pkg"; then
      ui_info "Already installed (cask): ${pkg}"
      return 0
    fi
    ui_info "Installing (cask): ${pkg}"
    if brew install --cask "$@"; then
      ui_ok "Installed (cask): ${pkg}"
      return 0
    else
      local rc=$?
      ui_err "Failed to install (cask): ${pkg} (exit ${rc})"
      return $rc
    fi
  else
    ui_warn "skipping cask '${pkg}', it prolly aint available on linux :("
    return 0
  fi
}

# cli tools allowed by both linux and macos
CLI_TOOLS=(
  "nvim"
  "vim"
  "eza"
  "yazi"
  "zoxide"
  "fzf"
  "tmux"
  "git"
  "stow"
  "lazygit"
  "gh"
  "curl"
  "wget"
)

ui_header "Installing CLI tools"
ui_info "Tools: ${CLI_TOOLS[*]}"
for tool in "${CLI_TOOLS[@]}"; do
    brew_install_safe $tool
done;
ui_ok "CLI tools installed"

# macos only :(
GUI_TOOLS=("firefox" "slack")

ui_header "Installing GUI tools (macOS only)"
ui_info "Casks: ${GUI_TOOLS[*]}"
for tool in "${GUI_TOOLS[@]}"; do
    brew_cask_install_safe  $tool
done;
ui_ok "GUI tool step complete"

ui_header "Updating ~/.zshrc to add the brew block"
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
    ui_warn "warning: cannot resolve brew path for zshrc; skipping brew block in ur zshrc"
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
    "if [ -x \"$BREW_BIN\" ]; then" \
    "  eval \"\$($BREW_BIN shellenv)\"" \
    "fi"
  ui_ok "updated $ZSHRC with brew shellenv block."
else
  ui_warn "skipping zshrc brew block (brew cant be resolved, you should look into this)"
fi

ui_header "Installing Oh My Zsh (omz)"
# install oh my zsh
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  RUNZSH=no CHSH=no KEEP_ZSHRC=yes \
  sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
else
  ui_info "Oh My Zsh already installed; skipping."
fi
ui_ok "omz complete"

ui_header "installing powerlevel10k (p10k)"
P10K_DIR="$HOME/powerlevel10k"
P10K_START="# >>> diego-p10k >>>"
P10K_END="# <<< diego-p10k <<<"
if [[ ! -d "$P10K_DIR" ]]; then
  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git "$P10K_DIR"
else
  ui_info "p10k already present; skipping clone."
fi
remove_block "$P10K_START" "$P10K_END" "$ZSHRC"
append_block "$P10K_START" "$P10K_END" "$ZSHRC" \
  "if [ -r \"$P10K_DIR/powerlevel10k.zsh-theme\" ]; then" \
  "  source \"$P10K_DIR/powerlevel10k.zsh-theme\"" \
  "fi"
ui_ok "p10k configured"

ui_header "installing Tmux Plugin Manager (TPM)"
# install tpm
TPM_DIR="$HOME/.tmux/plugins/tpm"
if [[ ! -d "$TPM_DIR" ]]; then
  git clone https://github.com/tmux-plugins/tpm "$TPM_DIR"
else
  ui_info "TPM already present; skipping."
fi
ui_ok "TPM ready"

ui_header "installing uv"

# install uv
curl -LsSf https://astral.sh/uv/install.sh | sh > /dev/null 2>&1
ui_ok "uv installed!"

ui_header "Stowing dotfiles"
ui_info "You will be prompted per directory. Press Enter to continue a package."

if command -v stow >/dev/null 2>&1; then
  for d in */; do
    if ui_confirm_yes "do you want to symlink the contents of '${d}' to '${HOME}?' [y/<CR>/N]"; then
      # success
      if stow -t "$HOME" -R "${d%/}"; then
        ui_ok "Stowed ${d%/}."
        continue
      fi

      ui_warn "stow conflict for ${d%/}."
      if ui_confirm_no "overwrite existing files into '${d%/}' (stow --adopt and then git reset)? [y/N] "; then
        if stow -t "$HOME" -R --adopt "${d%/}"; then
          # After adopt, restore repo contents so only the symlinks remain changed.
          if command -v git >/dev/null 2>&1 && git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
            git checkout -- "${d%/}"   # restore tracked files in that package dir
          fi
          ui_ok "successfully overwrote the contents of ${d%/}!"
        else
          ui_err "overwrite failed for ${d%/}... please resolve manually. :("
        fi
      else
        ui_info "skipping stow for ${d%/}."
      fi
    else
      ui_info "Skipped ${d%/}."
    fi
  done
  ui_ok "done stowing!!! everything is all swagadellic now!!"
else
  ui_err "stow not is not installed, we probably tried to and something weird happened, please install \`stow\`"
fi

ui_ok "All steps complete"

printf "${MAG}heads up:${RST} restart your shell for ${CYA}brew${RST} and ${CYA}p10k${RST} to take effect.\n"
printf "run ${MAG}'source ~/.zshrc'${RST}\n\n"
printf "${MAG}heads up (pt 2.):${RST} when you spin up tmux for the first time you will need to do '<C-a> I' to install all of the packages that we need.\n"
