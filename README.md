# linux-setup

One script that turns a fresh **Linux Mint 22 / Ubuntu 24.04** install into a ready-to-use dev machine: apps, CLIs, Node/Go, Postgres in Docker, and saved editor/launcher settings.

## Quick start

```bash
git clone https://github.com/Mootaz12/linux-setup.git
cd linux-setup
./install.sh
```

Run it as your normal user, not with `sudo`: it asks for your password once and keeps it alive while it runs.

## What it asks

1. **Checklist of all steps**, everything ticked. <kbd>Space</kbd> ticks/unticks, <kbd>Enter</kbd> confirms.
2. **Node questions** (only if `node` is ticked), pre-filled so <kbd>Enter</kbd> keeps the default:
   - versions to install: `26 24 22`
   - default version: `26`
   - global npm packages: `@nestjs/cli pnpm`
3. **Summary** of your answers. Nothing is installed before you choose *Yes*. <kbd>Esc</kbd> / *Cancel* on any screen exits.

## Usage

| Command | What it does |
|---|---|
| `./install.sh` | Asks what to install, then installs it |
| `./install.sh docker node go` | Installs only the named steps (still asks the Node questions) |
| `./install.sh --defaults` | No questions: installs everything with the defaults (also works with step names) |
| `./install.sh --list` | Prints the step names |
| `./install.sh --save-configs` | Copies the current PC's settings into `dotfiles/` |
| `./install.sh --help` | Shows the usage |

The pre-filled answers live in the `defaults` block at the top of `install.sh`.

## Steps

| Step | Installs |
|---|---|
| `base` | curl, jq, xdotool and other basics (needed by most steps) |
| `git` | git, git-flow, GitHub CLI (from GitHub's apt repo) |
| `direnv` | per-folder environment variables, hooked into `~/.bashrc` |
| `docker` | Docker Engine + compose plugin; adds you to the `docker` group |
| `chrome` | Google Chrome |
| `vscode` | VS Code |
| `zed` | Zed editor (official installer, into `~/.local`) |
| `ghostty` | Ghostty terminal (`mkasberg/ghostty-ubuntu` PPA) |
| `flameshot` | screenshots |
| `simplescreenrecorder` | screen recording |
| `ulauncher` | Ulauncher v5 + its extensions, each pinned to a commit, with their `fzf` / `fd` / `tabulate` dependencies |
| `node` | nvm, the chosen Node versions, the default version, global npm packages |
| `go` | latest Go in `~/.local/opt/go`, added to `PATH` |
| `postgres` | PostgreSQL 17 in Docker, see below |
| `ffmpeg` | an `ffmpeg` command that runs in Docker, see below |
| `postman` | Postman in `/opt/Postman` + menu entry |
| `claude` | Claude Code |
| `whatsapp` | WhatsApp Web as its own app window in the menu (needs `chrome`) |
| `aws` | AWS CLI v2 in `~/.local` |
| `terraform` | Terraform (HashiCorp apt repo) |
| `dbeaver` | DBeaver Community |
| `termius` | Termius SSH client |
| `scrcpy` | scrcpy + adb (Android) |
| `configs` | restores the settings in `dotfiles/` + installs the VS Code extensions |
| `autostart` | starts Ulauncher at login |

## Postgres

`docker-compose.postgres.yml` runs `postgres:17` with:

| | |
|---|---|
| Host / port | `localhost:5432` |
| User / password / database | `postgres` / `postgres` / `postgres` |
| Data | Docker volume `postgres_data` |
| Restart | automatically, whenever Docker starts |

Local development only: change the password before exposing it anywhere.

```bash
psql -h localhost -U postgres
```

## ffmpeg

`ffmpeg` runs from the `linuxserver/ffmpeg` image through a small wrapper in `~/.local/bin`, so you use it like the normal command:

```bash
ffmpeg -i input.mp4 output.webm
```

Input and output files must be inside the folder you run it from.

## Saved settings (`dotfiles/`)

| App | Files |
|---|---|
| Ghostty | `config` |
| Zed | `settings.json`, `keymap.json` |
| Flameshot | `flameshot.ini` (screenshots go to `~/Pictures/Screenshots`) |
| Ulauncher | settings, shortcuts, extension list and preferences |
| VS Code | `settings.json`, `extensions.txt` |

Restoring keeps any existing file as `<file>.bak`. To refresh them from a PC you already set up:

```bash
./install.sh --save-configs
git diff        # check what changed before committing
```

## Behaviour

- **Safe to re-run:** each step skips what is already installed.
- **A failing step doesn't stop the others:** the summary lists failures and the command to re-run only those.

## After installing

- Log out and back in, so `docker` works without `sudo` and the new `PATH` entries load.
- Sign in: `gh auth login`, `claude`, `aws configure`.
- Open WhatsApp Web from the menu and scan the QR code.
