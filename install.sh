#!/usr/bin/env bash
# =============================================================================
#  Dev machine setup for Linux Mint 22 / Ubuntu 24.04 (noble)
# =============================================================================
#  Usage:
#    ./install.sh                  asks what to install, then installs it
#    ./install.sh docker node go   installs only the steps you name
#    ./install.sh --defaults       no questions: installs everything with the
#                                  defaults below (also works with step names)
#    ./install.sh --list           prints the step names
#    ./install.sh --save-configs   copies THIS PC's current settings into dotfiles/
#                                  (run it on the old PC before moving)
#
#  The questions: a checklist of all steps (Space ticks/unticks, Enter
#  confirms), then the Node versions if Node is ticked, then a final summary
#  to confirm. Every answer comes pre-filled, so Enter keeps the default.
#
#  Safe to re-run: each step skips whatever is already installed.
#  A failing step does not stop the others; failures are listed at the end.
#  Run it as your normal user, NOT with sudo. It asks for your password once.
# =============================================================================

# No "set -e" here: each step runs in its own subshell with "set -e" instead,
# so one broken download doesn't abort the whole setup.
set -uo pipefail

# ----------------------------------------------------------------- defaults --
# Pre-filled answers for the questions (used as-is with --defaults).
NODE_VERSIONS="26 24 22"             # Node versions installed with nvm
NODE_DEFAULT=26                      # the version new terminals use
NPM_GLOBALS="@nestjs/cli pnpm"       # global npm packages for the default version
FFMPEG_IMAGE=linuxserver/ffmpeg      # Docker image behind the "ffmpeg" command

SETUP_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
DOTFILES="$SETUP_DIR/dotfiles"
COMPOSE_FILE="$SETUP_DIR/docker-compose.postgres.yml"

# Mint has its own version numbers; third-party repos need the Ubuntu ones.
. /etc/os-release
CODENAME=${UBUNTU_CODENAME:-$VERSION_CODENAME}   # e.g. "noble"
ARCH=$(dpkg --print-architecture)                # e.g. "amd64"

# Every step, in install order. Each name matches a "step_<name>" function.
STEPS=(base git direnv docker chrome vscode zed ghostty flameshot
       simplescreenrecorder ulauncher node go postgres ffmpeg postman
       claude whatsapp aws terraform dbeaver termius scrcpy configs autostart)

# The text shown next to each step in the checklist.
declare -A STEP_DESC=(
  [base]="curl, jq, xdotool and other basics (needed by most steps)"
  [git]="git, git-flow, GitHub CLI"
  [direnv]="per-folder environment variables"
  [docker]="Docker Engine + compose"
  [chrome]="Google Chrome"
  [vscode]="VS Code"
  [zed]="Zed editor"
  [ghostty]="Ghostty terminal"
  [flameshot]="screenshots"
  [simplescreenrecorder]="screen recording"
  [ulauncher]="app launcher + its extensions"
  [node]="Node.js via nvm (versions asked next)"
  [go]="Go, latest version"
  [postgres]="PostgreSQL 17 in Docker"
  [ffmpeg]="ffmpeg command running in Docker"
  [postman]="Postman"
  [claude]="Claude Code"
  [whatsapp]="WhatsApp Web as a menu app (needs chrome)"
  [aws]="AWS CLI v2"
  [terraform]="Terraform"
  [dbeaver]="DBeaver database GUI"
  [termius]="Termius SSH client"
  [scrcpy]="scrcpy + adb (Android)"
  [configs]="restore saved settings + VS Code extensions"
  [autostart]="start Ulauncher at login"
)

# ------------------------------------------------------------------ helpers --
GREEN=$'\e[32m'; RED=$'\e[31m'; YELLOW=$'\e[33m'; BOLD=$'\e[1m'; RESET=$'\e[0m'

title() { printf '\n%s==> %s%s\n' "$BOLD" "$1" "$RESET"; }
info()  { printf '    %s\n' "$1"; }
skip()  { printf '    %salready installed, skipping%s\n' "$YELLOW" "$RESET"; }

# have <command>: true if the command exists on PATH
have() { command -v "$1" >/dev/null 2>&1; }

# Downloads go into a throwaway folder that is deleted when the script exits.
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

apt_install() {
  sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
}

# install_deb <url>: download a .deb file and install it (apt pulls its deps)
install_deb() {
  local file="$TMP/$(basename "$1" | tr -c 'A-Za-z0-9._-' _).deb"
  curl -fL --progress-bar -o "$file" "$1"
  apt_install "$file"
}

# add_apt_repo <name> <key url> <repo line>
#   Saves the repo's signing key to /etc/apt/keyrings/<name>.gpg and the repo
#   to /etc/apt/sources.list.d/<name>.list. In <repo line>, write KEYRING
#   where the key path goes. Handles both text (armored) and binary keys.
add_apt_repo() {
  local name=$1 key_url=$2 line=$3 keyring="/etc/apt/keyrings/$1.gpg"
  sudo install -d -m 0755 /etc/apt/keyrings
  curl -fsSL "$key_url" -o "$TMP/$name.key"
  if grep -q 'BEGIN PGP' "$TMP/$name.key"; then
    sudo gpg --dearmor --yes -o "$keyring" "$TMP/$name.key"
  else
    sudo cp "$TMP/$name.key" "$keyring"
  fi
  sudo chmod 0644 "$keyring"
  echo "${line//KEYRING/$keyring}" | sudo tee "/etc/apt/sources.list.d/$name.list" >/dev/null
  sudo apt-get update
}

# add_line_once <file> <line>: append a line to a file unless it's already there
add_line_once() {
  touch "$1"
  grep -qxF "$2" "$1" || echo "$2" >> "$1"
}

# docker_cmd ...: run docker; uses sudo when your user isn't in the docker
# group yet (true until you log out and back in after the docker step)
docker_cmd() {
  if docker info >/dev/null 2>&1; then docker "$@"; else sudo docker "$@"; fi
}

# restore <source in dotfiles> <destination>: copy a config file into place.
# If a different file is already there, it is kept as <destination>.bak
restore() {
  local src="$DOTFILES/$1" dst=$2
  [[ -e "$src" ]] || { info "missing in dotfiles: $1"; return 0; }
  mkdir -p "$(dirname "$dst")"
  if [[ -e "$dst" ]] && ! diff -rq "$src" "$dst" >/dev/null 2>&1; then
    rm -rf "$dst.bak"; mv "$dst" "$dst.bak"; info "backed up old $dst -> $dst.bak"
  fi
  cp -r "$src" "$dst"
  info "restored $dst"
}

# ==================================================================== steps ==

# Basic tools the other steps rely on.
step_base() {
  sudo apt-get update
  apt_install curl wget gpg ca-certificates software-properties-common \
              unzip build-essential jq xclip xdotool vim htop tree
}

# git, git-flow (branch workflow) and the GitHub CLI from GitHub's own repo
# (Ubuntu's gh package is too old for some commands).
step_git() {
  apt_install git git-flow
  if have gh; then skip; return; fi
  add_apt_repo github-cli https://cli.github.com/packages/githubcli-archive-keyring.gpg \
    "deb [arch=$ARCH signed-by=KEYRING] https://cli.github.com/packages stable main"
  apt_install gh
  info "log in later with: gh auth login"
}

# direnv: loads a folder's .envrc when you cd into it.
step_direnv() {
  have direnv || apt_install direnv
  add_line_once ~/.bashrc 'eval "$(direnv hook bash)"'
}

# Docker Engine + compose plugin from Docker's official repo.
step_docker() {
  if ! have docker; then
    add_apt_repo docker https://download.docker.com/linux/ubuntu/gpg \
      "deb [arch=$ARCH signed-by=KEYRING] https://download.docker.com/linux/ubuntu $CODENAME stable"
    apt_install docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
  else
    skip
  fi
  # Lets you run docker without sudo (takes effect after logging out and in).
  sudo usermod -aG docker "$USER"
}

# Google Chrome. The .deb also adds Google's repo, so apt keeps it updated.
step_chrome() {
  if have google-chrome; then skip; return; fi
  install_deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
}

# VS Code. The .deb also adds Microsoft's repo for updates.
# Extensions and settings are restored by the "configs" step.
step_vscode() {
  if have code; then skip; return; fi
  echo "code code/add-microsoft-repo boolean true" | sudo debconf-set-selections
  install_deb "https://update.code.visualstudio.com/latest/linux-deb-x64/stable"
}

# Zed editor, via its official installer (goes into ~/.local, no sudo needed).
step_zed() {
  if have zed || [[ -x ~/.local/bin/zed ]]; then skip; return; fi
  curl -fsSL https://zed.dev/install.sh | sh
}

# Ghostty terminal, from the community Ubuntu PPA (no official .deb exists).
step_ghostty() {
  if have ghostty; then skip; return; fi
  sudo add-apt-repository -y ppa:mkasberg/ghostty-ubuntu
  sudo apt-get update
  apt_install ghostty
}

# Screenshot tool.
step_flameshot() {
  if have flameshot; then skip; return; fi
  apt_install flameshot
}

# Screen recorder.
step_simplescreenrecorder() {
  if have simplescreenrecorder; then skip; return; fi
  apt_install simplescreenrecorder
}

# Ulauncher (app launcher, v5) + the extensions you use.
# Each extension is cloned at the commit pinned in
# dotfiles/ulauncher/extensions.json, so updates can't change its behaviour.
step_ulauncher() {
  if ! have ulauncher; then
    sudo add-apt-repository -y ppa:agornostal/ulauncher
    sudo apt-get update
    apt_install ulauncher
  else
    skip
  fi

  # Extension dependencies:
  #   fzf + fd   -> the fzf file-search extension
  #   tabulate   -> the string-utils extension
  apt_install fzf fd-find python3-tabulate
  mkdir -p ~/.local/bin
  ln -sf "$(command -v fdfind)" ~/.local/bin/fd   # Ubuntu names the binary "fdfind"

  local ext_dir=~/.local/share/ulauncher/extensions id url commit
  mkdir -p "$ext_dir"
  while IFS=$'\t' read -r id url commit; do
    if [[ -d "$ext_dir/$id" ]]; then info "extension $id already there"; continue; fi
    info "installing extension $id"
    git clone -q "$url" "$ext_dir/$id"
    git -C "$ext_dir/$id" checkout -q "$commit"
  done < <(jq -r '.[] | [.id, .url, .last_commit] | @tsv' "$DOTFILES/ulauncher/extensions.json")
}

# Node.js through nvm, so you can switch versions per project ("nvm use 20").
step_node() {
  export NVM_DIR="$HOME/.nvm"
  if [[ ! -s "$NVM_DIR/nvm.sh" ]]; then
    local tag
    tag=$(curl -fsSL https://api.github.com/repos/nvm-sh/nvm/releases/latest | jq -r .tag_name)
    # The nvm installer also adds its loader lines to ~/.bashrc.
    curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$tag/install.sh" | bash
  fi
  # nvm breaks under "set -eu", so turn both off and check each command instead.
  set +eu
  . "$NVM_DIR/nvm.sh"
  local v
  for v in $NODE_VERSIONS; do
    [[ "$v" == "$NODE_DEFAULT" ]] && continue
    nvm install "$v"                      || return 1
  done
  # Installed last so it's the active version when the globals go in.
  nvm install "$NODE_DEFAULT"             || return 1
  nvm alias default "$NODE_DEFAULT"       || return 1
  # Global packages belong to one Node version; these go into the default.
  if [[ -n "$NPM_GLOBALS" ]]; then
    npm install -g $NPM_GLOBALS           || return 1
  fi
  set -eu
}

# Go, latest release, unpacked into ~/.local/opt/go-<version> with a
# ~/.local/opt/go link pointing at it (upgrading = new folder + move the link).
step_go() {
  if have go || [[ -x ~/.local/opt/go/bin/go ]]; then skip; else
    local version
    version=$(curl -fsSL 'https://go.dev/VERSION?m=text' | head -1)   # e.g. go1.27.4
    info "downloading $version"
    curl -fL --progress-bar -o "$TMP/go.tgz" "https://go.dev/dl/$version.linux-$ARCH.tar.gz"
    mkdir -p ~/.local/opt
    tar -xzf "$TMP/go.tgz" -C "$TMP"
    rm -rf ~/.local/opt/"go-v${version#go}"
    mv "$TMP/go" ~/.local/opt/"go-v${version#go}"
    ln -sfn ~/.local/opt/"go-v${version#go}" ~/.local/opt/go
  fi
  # go itself, plus tools installed with "go install" (they land in ~/go/bin).
  add_line_once ~/.bashrc 'export PATH=$PATH:$HOME/.local/opt/go/bin:$HOME/go/bin'
}

# PostgreSQL 17 in Docker, using docker-compose.postgres.yml next to this script
# (user/password/db: postgres, port 5432, data kept in a Docker volume,
# restarts automatically with Docker).
step_postgres() {
  [[ -f "$COMPOSE_FILE" ]] || { echo "compose file not found: $COMPOSE_FILE"; return 1; }
  docker_cmd compose -f "$COMPOSE_FILE" up -d
  # psql on the host, handy for quick queries: psql -h localhost -U postgres
  apt_install postgresql-client
}

# ffmpeg from Docker instead of apt. A small "ffmpeg" wrapper in ~/.local/bin
# runs the container on the current folder, so you use it like the normal
# command:  ffmpeg -i input.mp4 output.webm
# Limitation: input/output files must be inside the folder you run it from.
step_ffmpeg() {
  docker_cmd pull "$FFMPEG_IMAGE"
  mkdir -p ~/.local/bin
  cat > ~/.local/bin/ffmpeg <<EOF
#!/usr/bin/env bash
# ffmpeg running in Docker ($FFMPEG_IMAGE); works on files in the current folder.
exec docker run --rm -i -u "\$(id -u):\$(id -g)" -v "\$PWD:\$PWD" -w "\$PWD" $FFMPEG_IMAGE "\$@"
EOF
  chmod +x ~/.local/bin/ffmpeg
}

# Postman, from its official tarball into /opt/Postman, plus a menu entry.
step_postman() {
  if have postman; then skip; return; fi
  curl -fL --progress-bar -o "$TMP/postman.tgz" https://dl.pstmn.io/download/latest/linux_64
  sudo rm -rf /opt/Postman
  sudo tar -xzf "$TMP/postman.tgz" -C /opt
  sudo ln -sf /opt/Postman/app/Postman /usr/bin/postman
  sudo tee /usr/share/applications/postman.desktop >/dev/null <<'EOF'
[Desktop Entry]
Type=Application
Name=Postman
Exec=/opt/Postman/app/Postman %U
Icon=/opt/Postman/app/resources/app/assets/icon.png
Terminal=false
Categories=Development;
EOF
}

# Claude Code, via the official installer (lands in ~/.local/bin/claude).
step_claude() {
  if have claude || [[ -x ~/.local/bin/claude ]]; then skip; return; fi
  curl -fsSL https://claude.ai/install.sh | bash
  info "log in later by running: claude"
}

# WhatsApp Web as its own window in the app menu (a Chrome "app" window).
step_whatsapp() {
  have google-chrome || { echo "needs Chrome: run the chrome step first"; return 1; }
  local icon=~/.local/share/icons/whatsapp-web.png
  mkdir -p ~/.local/share/applications ~/.local/share/icons
  cp "$DOTFILES/whatsapp/whatsapp.png" "$icon"
  cat > ~/.local/share/applications/whatsapp-web.desktop <<EOF
[Desktop Entry]
Type=Application
Name=WhatsApp Web
Exec=google-chrome --app=https://web.whatsapp.com
Icon=$icon
Terminal=false
Categories=Network;Chat;
EOF
}

# AWS CLI v2, installed into your home folder (no sudo), command in ~/.local/bin.
step_aws() {
  if have aws || [[ -x ~/.local/bin/aws ]]; then skip; return; fi
  curl -fL --progress-bar -o "$TMP/awscli.zip" "https://awscli.amazonaws.com/awscli-exe-linux-$(uname -m).zip"
  unzip -q "$TMP/awscli.zip" -d "$TMP"
  "$TMP/aws/install" -i ~/.local/share/aws-cli -b ~/.local/bin
  info "configure later with: aws configure"
}

# Terraform from HashiCorp's repo.
step_terraform() {
  if have terraform; then skip; return; fi
  add_apt_repo hashicorp https://apt.releases.hashicorp.com/gpg \
    "deb [arch=$ARCH signed-by=KEYRING] https://apt.releases.hashicorp.com $CODENAME main"
  apt_install terraform
}

# DBeaver Community (database GUI).
step_dbeaver() {
  if have dbeaver; then skip; return; fi
  install_deb https://dbeaver.io/files/dbeaver-ce_latest_amd64.deb
}

# Termius (SSH client).
step_termius() {
  if dpkg -s termius-app >/dev/null 2>&1; then skip; return; fi
  install_deb https://www.termius.com/download/linux/Termius.deb
}

# scrcpy (mirror/control an Android phone) + adb (Android debug bridge).
step_scrcpy() {
  apt_install scrcpy adb
}

# Puts your saved settings back (from dotfiles/, made with --save-configs):
# Ghostty, Zed, Flameshot, Ulauncher, VS Code (settings + extensions).
step_configs() {
  restore ghostty/config               ~/.config/ghostty/config
  restore zed/settings.json            ~/.config/zed/settings.json
  restore zed/keymap.json              ~/.config/zed/keymap.json
  restore flameshot/flameshot.ini      ~/.config/flameshot/flameshot.ini
  # Replace the __HOME__ placeholder with this machine's home folder.
  sed -i "s#__HOME__#$HOME#g" ~/.config/flameshot/flameshot.ini
  mkdir -p ~/Pictures/Screenshots
  restore ulauncher/settings.json      ~/.config/ulauncher/settings.json
  restore ulauncher/shortcuts.json     ~/.config/ulauncher/shortcuts.json
  restore ulauncher/extensions.json    ~/.config/ulauncher/extensions.json
  restore ulauncher/ext_preferences    ~/.config/ulauncher/ext_preferences
  restore vscode/settings.json         ~/.config/Code/User/settings.json
  [[ -f "$DOTFILES/vscode/keybindings.json" ]] && \
    restore vscode/keybindings.json    ~/.config/Code/User/keybindings.json

  if have code && [[ -f "$DOTFILES/vscode/extensions.txt" ]]; then
    info "installing VS Code extensions"
    local ext
    while read -r ext; do
      [[ -n "$ext" ]] && code --install-extension "$ext" --force >/dev/null
    done < "$DOTFILES/vscode/extensions.txt"
  fi
}

# Starts Ulauncher (hidden, in the background) when you log in.
step_autostart() {
  mkdir -p ~/.config/autostart
  cp "$DOTFILES/autostart/ulauncher.desktop" ~/.config/autostart/
}

# ============================================================ save configs ==
# Run on the OLD PC: copies its current settings into dotfiles/ so the
# "configs" step can restore them on the new one.
save_configs() {
  title "Saving this PC's settings into $DOTFILES"
  mkdir -p "$DOTFILES"/{ghostty,zed,flameshot,ulauncher/ext_preferences,vscode,autostart}
  cp ~/.config/ghostty/config                          "$DOTFILES/ghostty/"
  cp ~/.config/zed/{settings,keymap}.json              "$DOTFILES/zed/"
  cp ~/.config/flameshot/flameshot.ini                 "$DOTFILES/flameshot/"
  cp ~/.config/ulauncher/{settings,shortcuts,extensions}.json "$DOTFILES/ulauncher/"
  # Only the preferences of extensions that are still installed.
  local id
  for id in $(jq -r 'keys[]' ~/.config/ulauncher/extensions.json); do
    cp ~/.config/ulauncher/ext_preferences/"$id".db "$DOTFILES/ulauncher/ext_preferences/" 2>/dev/null
  done
  cp ~/.config/Code/User/settings.json                 "$DOTFILES/vscode/"
  [[ -f ~/.config/Code/User/keybindings.json ]] && cp ~/.config/Code/User/keybindings.json "$DOTFILES/vscode/"
  code --list-extensions >                             "$DOTFILES/vscode/extensions.txt"
  cp ~/.config/autostart/ulauncher.desktop                   "$DOTFILES/autostart/"
  # Paths are saved without a home folder: __HOME__ and ~ get filled in on restore.
  sed -i "s#^savePath=.*#savePath=__HOME__/Pictures/Screenshots#" "$DOTFILES/flameshot/flameshot.ini"
  sed -i "s#$HOME/#~/#g" "$DOTFILES/ghostty/config"
  info "done"
}

# =============================================================== questions ==
# The dialogs are drawn with whiptail. Its answer comes out on stderr, so
# "3>&1 1>&2 2>&3" swaps the streams to capture it. Cancel/Esc exits.

# ask <question> <pre-filled answer>: prints what the user typed
ask() {
  whiptail --title "Dev setup" --inputbox "$1" 10 70 "$2" 3>&1 1>&2 2>&3
}

# Checklist of every step, all ticked; fills SELECTED with the ticked ones.
ask_steps() {
  local items=() s out
  for s in "${STEPS[@]}"; do items+=("$s" "${STEP_DESC[$s]}" ON); done
  out=$(whiptail --title "Dev setup" --separate-output \
          --checklist "What should be installed?\nSpace = tick/untick, Enter = confirm" \
          32 90 24 "${items[@]}" 3>&1 1>&2 2>&3) || { echo "Cancelled."; exit 0; }
  [[ -n "$out" ]] || { echo "Nothing selected."; exit 0; }
  mapfile -t SELECTED <<< "$out"
}

ask_node() {
  NODE_VERSIONS=$(ask "Node versions to install (separated by spaces):" "$NODE_VERSIONS") || exit 0
  NODE_DEFAULT=$(ask "Default Node version (used by new terminals):" "$NODE_DEFAULT") || exit 0
  NPM_GLOBALS=$(ask "Global npm packages for Node $NODE_DEFAULT (empty = none):" "$NPM_GLOBALS") || exit 0
}

# Last screen: shows every answer, nothing is installed before "Yes".
confirm_start() {
  local text="Steps: ${SELECTED[*]}"
  if [[ " ${SELECTED[*]} " == *" node "* ]]; then
    text+="\n\nNode: $NODE_VERSIONS (default $NODE_DEFAULT)\nnpm globals: ${NPM_GLOBALS:-none}"
  fi
  whiptail --title "Dev setup" --yesno "$text\n\nStart installing?" 20 80 || { echo "Cancelled."; exit 0; }
}

# ===================================================================== main ==
case "${1:-}" in
  --list)         printf '%s\n' "${STEPS[@]}"; exit 0 ;;
  --save-configs) save_configs; exit 0 ;;
  -h|--help)      sed -n '2,/^$/p' "$0"; exit 0 ;;
esac

if [[ $EUID -eq 0 ]]; then
  echo "Run this as your normal user (it calls sudo itself)."; exit 1
fi

# Questions are skipped with --defaults, or when there's no terminal to ask in.
ASK=true
if [[ "${1:-}" == "--defaults" ]]; then ASK=false; shift; fi
[[ -t 0 && -t 1 ]] || ASK=false
if $ASK && ! have whiptail; then
  echo "whiptail (used for the questions) is missing, installing it first."
  sudo apt-get install -y whiptail || exit 1
fi

# Which steps to run: the ones named on the command line, the ones ticked in
# the checklist, or (with --defaults) all of them.
if (( $# > 0 )); then
  SELECTED=("$@")
elif $ASK; then
  ask_steps
else
  SELECTED=("${STEPS[@]}")
fi
for s in "${SELECTED[@]}"; do
  declare -F "step_$s" >/dev/null || { echo "Unknown step: $s (see --list)"; exit 1; }
done

if $ASK; then
  [[ " ${SELECTED[*]} " == *" node "* ]] && ask_node
  confirm_start
fi

# Ask for the sudo password once, then keep it fresh in the background.
sudo -v || exit 1
while true; do sudo -n true; sleep 50; kill -0 "$$" 2>/dev/null || exit; done 2>/dev/null &

# Make tools installed during this run (~/.local/bin, Go) usable by later steps.
export PATH="$HOME/.local/bin:$HOME/.local/opt/go/bin:$PATH"

OK=(); FAILED=()
for s in "${SELECTED[@]}"; do
  title "$s"
  ( set -e; "step_$s" )      # subshell: "set -e" stops only this step on error
  if (( $? == 0 )); then OK+=("$s"); else FAILED+=("$s"); fi
done

# ------------------------------------------------------------------ summary --
title "Summary"
printf '    %sOK:%s     %s\n' "$GREEN" "$RESET" "${OK[*]:-none}"
printf '    %sFAILED:%s %s\n' "$RED" "$RESET" "${FAILED[*]:-none}"
(( ${#FAILED[@]} )) && info "re-run only those with: $0 ${FAILED[*]}"

cat <<'EOF'

    Next:
      - Log out and back in (docker without sudo, new PATH entries).
      - gh auth login, claude, aws configure: sign in to each.
      - Open WhatsApp Web from the menu and scan the QR code.
EOF
(( ${#FAILED[@]} == 0 ))
