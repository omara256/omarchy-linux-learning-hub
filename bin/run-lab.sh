#!/usr/bin/env bash
# Omarchy Linux Learning Hub - Terminal Lab Runner
# Launches the chosen practice command inside an isolated sandbox (default)
# or in the user's working directory, with an interactive shell.

set -euo pipefail

MODE="sandbox"
WORKDIR=""
POSITIONAL=()

while [ $# -gt 0 ]; do
  case "$1" in
    --sandbox|-s)
      MODE="sandbox"
      shift
      ;;
    --cwd|-w)
      MODE="cwd"
      shift
      ;;
    --workdir)
      if [ $# -lt 2 ]; then
        echo "Error: --workdir requires a directory path." >&2
        exit 1
      fi
      MODE="cwd"
      WORKDIR="$2"
      shift 2
      ;;
    --mode)
      if [ $# -lt 2 ]; then
        echo "Error: --mode requires 'sandbox' or 'cwd'." >&2
        exit 1
      fi
      MODE="$2"
      shift 2
      ;;
    --)
      shift
      while [ $# -gt 0 ]; do
        POSITIONAL+=("$1")
        shift
      done
      ;;
    *)
      POSITIONAL+=("$1")
      shift
      ;;
  esac
done

TITLE="${POSITIONAL[0]:-"Linux Learning Practice"}"
CMD="${POSITIONAL[1]:-"uptime"}"
if [ ${#POSITIONAL[@]} -ge 3 ] && [ -n "${POSITIONAL[2]}" ]; then
  MODE="${POSITIONAL[2]}"
fi
if [ ${#POSITIONAL[@]} -ge 4 ] && [ -n "${POSITIONAL[3]}" ]; then
  WORKDIR="${POSITIONAL[3]}"
fi

if [ "$MODE" != "sandbox" ] && [ "$MODE" != "cwd" ]; then
  echo "Invalid lab mode '$MODE'. Expected 'sandbox' or 'cwd'." >&2
  exit 1
fi

if [ "$MODE" = "sandbox" ]; then
  if ! command -v bwrap >/dev/null 2>&1; then
    ERR_MSG="Sandbox mode requires bubblewrap (bwrap), which is not installed. Install 'bubblewrap' or use --cwd mode."
    echo "Error: $ERR_MSG" >&2
    command -v notify-send >/dev/null 2>&1 && notify-send -u critical -a "Linux Learning Hub" "Sandbox Unavailable" "$ERR_MSG" || true
    exit 1
  fi
fi

if [ "$MODE" = "cwd" ]; then
  WORKDIR="${WORKDIR:-$PWD}"
  if [ ! -d "$WORKDIR" ]; then
    WORKDIR="$HOME"
  fi
fi

# Detect installed terminal
TERMINAL_BIN=""
if [ -n "${TERMINAL:-}" ] && command -v "$TERMINAL" >/dev/null 2>&1; then
  TERMINAL_BIN="$TERMINAL"
fi

if [ -z "$TERMINAL_BIN" ]; then
  for term in foot alacritty kitty ghostty xterm; do
    if command -v "$term" >/dev/null 2>&1; then
      TERMINAL_BIN="$term"
      break
    fi
  done
fi

if [ -z "$TERMINAL_BIN" ]; then
  TERMINAL_BIN="foot"
fi

# Create a temporary runner script; it cleans up itself (and any sandbox dir) on exit
RUNNER_SCRIPT=$(mktemp /tmp/omarchy-learn-lab-XXXXXX.sh)
cat << 'EOF' > "$RUNNER_SCRIPT"
#!/usr/bin/env bash

TITLE="$1"
CMD="$2"
MODE="${3:-sandbox}"
WORKDIR="${4:-$PWD}"
SELF_SCRIPT="$0"

REAL_HOME="$HOME"
SANDBOX_DIR=""
RC_FILE=""

cleanup() {
  trap - EXIT HUP INT TERM
  if [ -n "$SANDBOX_DIR" ] && [ -d "$SANDBOX_DIR" ]; then
    rm -rf "$SANDBOX_DIR"
  fi
  if [ -n "$RC_FILE" ] && [ -f "$RC_FILE" ]; then
    rm -f "$RC_FILE"
  fi
  rm -f "$SELF_SCRIPT"
}
trap cleanup EXIT HUP INT TERM

SANDBOX_HOME="/home/sandbox"
SANDBOX_HOST_UID=$(id -u)
SANDBOX_HOST_GID=$(id -g)

if [ "$MODE" = "sandbox" ]; then
  if ! command -v bwrap >/dev/null 2>&1; then
    echo "Error: bubblewrap (bwrap) is required for isolated sandbox mode." >&2
    exit 1
  fi
  SANDBOX_DIR=$(mktemp -d /tmp/omarchy-learn-sandbox-XXXXXX)
  SANDBOX_HOME_DIR="$SANDBOX_DIR/home"
  SANDBOX_ETC_DIR="$SANDBOX_DIR/etc"
  SANDBOX_LOG_DIR="$SANDBOX_DIR/varlog"
  mkdir -p "$SANDBOX_HOME_DIR" "$SANDBOX_ETC_DIR" "$SANDBOX_LOG_DIR"

  # Clean, self-contained shell startup file (never copies host ~/.bashrc)
  cat << 'SBASHRC' > "$SANDBOX_HOME_DIR/.bashrc"
# Clean Omarchy Learning Lab Sandbox .bashrc
[[ $- != *i* ]] && return

shopt -s histappend checkwinsize
HISTCONTROL=ignoreboth
HISTSIZE=1000
HISTFILESIZE=2000

alias ls='ls --color=auto'
alias ll='ls -la'
alias la='ls -A'
alias grep='grep --color=auto'
SBASHRC

  # Synthetic /etc and /var/log files so lessons never inspect host accounts, mounts, or logs
  cat << PASSWD_EOF > "$SANDBOX_ETC_DIR/passwd"
root:x:0:0:root:/root:/bin/bash
nobody:x:65534:65534:nobody:/:/usr/bin/nologin
sandbox:x:${SANDBOX_HOST_UID}:${SANDBOX_HOST_GID}:Sandbox Learner:${SANDBOX_HOME}:/bin/bash
PASSWD_EOF
  cat << GROUP_EOF > "$SANDBOX_ETC_DIR/group"
root:x:0:
nobody:x:65534:
sandbox:x:${SANDBOX_HOST_GID}:
GROUP_EOF
  printf '127.0.0.1\tlocalhost omarchy-lab\n::1\t\tlocalhost omarchy-lab\n' > "$SANDBOX_ETC_DIR/hosts"
  printf '# Sandbox resolver (network isolated)\nnameserver 127.0.0.53\n' > "$SANDBOX_ETC_DIR/resolv.conf"
  printf '# Sample /etc/fstab (sandbox)\nUUID=00000000-0000-0000-0000-000000000000\t/\text4\tdefaults,noatime\t0 1\n' > "$SANDBOX_ETC_DIR/fstab"
  cat << 'SAMPLELOG' > "$SANDBOX_LOG_DIR/pacman.log"
[2026-12-01T09:00:00+0000] [PACMAN] Running 'pacman -Syu'
[2026-12-01T09:00:05+0000] [ALPM] upgraded linux (6.11.1-arch1 -> 6.11.2-arch1)
[2026-12-01T09:01:12+0000] [PACMAN] Running 'pacman -S bubblewrap'
SAMPLELOG
  cat << 'SAMPLEAUTH' > "$SANDBOX_LOG_DIR/sample.log"
Dec 07 12:00:01 omarchy-lab systemd[1]: Started Omarchy practice lab.
Dec 07 12:00:02 omarchy-lab sshd[42]: Failed password for invalid user guest from 192.0.2.10 port 51234 ssh2
Dec 07 12:00:03 omarchy-lab kernel: error: sample diagnostic message for grep practice
SAMPLEAUTH

  RC_FILE="$SANDBOX_HOME_DIR/.lab_rc"
else
  RC_FILE=$(mktemp /tmp/omarchy-learn-rc-XXXXXX.sh)
  export OMARCHY_LAB_TITLE="$TITLE"
  export OMARCHY_LAB_CMD="$CMD"
  export OMARCHY_LAB_MODE="$MODE"
  export OMARCHY_LAB_WORKDIR="$WORKDIR"
  export OMARCHY_LAB_SANDBOX_DIR=""
  export OMARCHY_LAB_REAL_HOME="$REAL_HOME"
fi

cat << 'RCEOF' > "$RC_FILE"
if [ "$OMARCHY_LAB_MODE" = "sandbox" ]; then
  [ -f "$HOME/.bashrc" ] && source "$HOME/.bashrc" 2>/dev/null || true
  export HISTFILE="$HOME/.bash_history"
  cd "$HOME"
  _omarchy_lab_sandbox_prompt() {
    if [[ "${PS1:-}" != *"[sandbox]"* ]]; then
      PS1='[sandbox] \u@\h:\w\$ '
    fi
  }
  _omarchy_lab_sandbox_prompt
  if [[ "$(declare -p PROMPT_COMMAND 2>/dev/null || true)" == "declare -a"* ]]; then
    PROMPT_COMMAND+=(_omarchy_lab_sandbox_prompt)
  elif [ -n "${PROMPT_COMMAND:-}" ]; then
    PROMPT_COMMAND="${PROMPT_COMMAND%;}; _omarchy_lab_sandbox_prompt"
  else
    PROMPT_COMMAND="_omarchy_lab_sandbox_prompt"
  fi
  MODE_LABEL=$'\033[1;32m🛡️  SANDBOX\033[0m \033[0;90m(isolated bwrap namespace — minimal runtime, no host data/net/sudo, auto-cleaned)\033[0m'
else
  [ -f "$OMARCHY_LAB_REAL_HOME/.bashrc" ] && source "$OMARCHY_LAB_REAL_HOME/.bashrc" 2>/dev/null || true

  # Keep progress & desktop config pointing to real user dirs in working-dir mode
  export OMARCHY_LEARN_HOME="$OMARCHY_LAB_REAL_HOME"
  export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$OMARCHY_LAB_REAL_HOME/.config}"
  export XDG_DATA_HOME="${XDG_DATA_HOME:-$OMARCHY_LAB_REAL_HOME/.local/share}"
  export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$OMARCHY_LAB_REAL_HOME/.cache}"

  cd "$OMARCHY_LAB_WORKDIR" 2>/dev/null || cd "$OMARCHY_LAB_REAL_HOME"
  MODE_LABEL=$'\033[1;33m📁 WORKING DIRECTORY\033[0m \033[0;90m('"$PWD"$')\033[0m'
fi

printf '\033[1;36m==============================================================\033[0m\n'
printf '\033[1;33m  🐧 Omarchy Linux Learning Lab\033[0m\n'
printf '\033[1;37m  Topic:\033[0m \033[1;34m%s\033[0m\n' "$OMARCHY_LAB_TITLE"
printf '\033[1;37m  Mode: \033[0m %s\n' "$MODE_LABEL"
printf '\033[1;36m==============================================================\033[0m\n'
printf '\033[1;32m  ➜ Suggested Command:\033[0m \033[1;37m%s\033[0m\n\n' "$OMARCHY_LAB_CMD"

printf '\033[0;90mExecuting command in %s environment...\033[0m\n\n' "$OMARCHY_LAB_MODE"
eval "$OMARCHY_LAB_CMD" || true

printf '\n\033[1;36m--------------------------------------------------------------\033[0m\n'
printf '\033[0;92m✔ Practice command completed.\033[0m\n'
printf '\033[0;90mInteractive bash shell is ready (Up arrow recalls command). Exit when done.\033[0m\n'
printf '\033[1;36m--------------------------------------------------------------\033[0m\n\n'

history -s "$OMARCHY_LAB_CMD" 2>/dev/null || true
RCEOF

if [ "$MODE" = "sandbox" ]; then
  # Mount only minimal runtime paths and synthetic lesson files (never full / bind)
  BWRAP_ARGS=(
    --ro-bind /usr /usr
  )
  for d in bin sbin lib lib64; do
    if [ -L "/$d" ]; then
      BWRAP_ARGS+=(--symlink "$(readlink "/$d")" "/$d")
    elif [ -d "/$d" ]; then
      BWRAP_ARGS+=(--ro-bind "/$d" "/$d")
    fi
  done

  BWRAP_ARGS+=(
    --dev /dev
    --proc /proc
    --dir /etc
  )
  for ef in ld.so.cache ld.so.conf ld.so.conf.d nsswitch.conf localtime os-release issue services protocols terminfo ca-certificates; do
    if [ -e "/etc/$ef" ]; then
      BWRAP_ARGS+=(--ro-bind "/etc/$ef" "/etc/$ef")
    fi
  done
  if [ -d /etc/ssl ]; then
    BWRAP_ARGS+=(--dir /etc/ssl)
    for sf in openssl.cnf certs cert.pem; do
      if [ -e "/etc/ssl/$sf" ]; then
        BWRAP_ARGS+=(--ro-bind "/etc/ssl/$sf" "/etc/ssl/$sf")
      fi
    done
  fi
  if [ -e /etc/pam.d/system-auth ]; then
    BWRAP_ARGS+=(--dir /etc/pam.d --ro-bind /etc/pam.d/system-auth /etc/pam.d/system-auth)
  fi

  BWRAP_ARGS+=(
    --symlink /proc/self/mounts /etc/mtab
    --ro-bind "$SANDBOX_ETC_DIR/passwd" /etc/passwd
    --ro-bind "$SANDBOX_ETC_DIR/group" /etc/group
    --ro-bind "$SANDBOX_ETC_DIR/hosts" /etc/hosts
    --ro-bind "$SANDBOX_ETC_DIR/resolv.conf" /etc/resolv.conf
    --ro-bind "$SANDBOX_ETC_DIR/fstab" /etc/fstab
    --dir /var
    --dir /var/log
    --ro-bind "$SANDBOX_LOG_DIR/pacman.log" /var/log/pacman.log
    --ro-bind "$SANDBOX_LOG_DIR/sample.log" /var/log/sample.log
    --tmpfs /var/tmp
    --chmod 1777 /var/tmp
    --tmpfs /run
    --tmpfs /tmp
    --chmod 1777 /tmp
    --dir /mnt
    --dir /media
    --dir /opt
    --dir /srv
    --dir /root
    --dir /home
    --dir "$SANDBOX_HOME"
    --bind "$SANDBOX_HOME_DIR" "$SANDBOX_HOME"
    --chdir "$SANDBOX_HOME"
    --unshare-all
    --hostname omarchy-lab
    --cap-drop ALL
    --die-with-parent
    --clearenv
    --setenv PATH "/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"
    --setenv TERM "${TERM:-xterm-256color}"
    --setenv LANG "${LANG:-C.UTF-8}"
    --setenv USER "sandbox"
    --setenv LOGNAME "sandbox"
    --setenv SHELL "/bin/bash"
    --setenv HOME "$SANDBOX_HOME"
    --setenv HISTFILE "$SANDBOX_HOME/.bash_history"
    --setenv XDG_CONFIG_HOME "$SANDBOX_HOME/.config"
    --setenv XDG_DATA_HOME "$SANDBOX_HOME/.local/share"
    --setenv XDG_CACHE_HOME "$SANDBOX_HOME/.cache"
    --setenv OMARCHY_LAB_TITLE "$TITLE"
    --setenv OMARCHY_LAB_CMD "$CMD"
    --setenv OMARCHY_LAB_MODE "$MODE"
    --setenv OMARCHY_LAB_SANDBOX_DIR "$SANDBOX_HOME"
  )
  [ -n "${COLORTERM:-}" ] && BWRAP_ARGS+=(--setenv COLORTERM "$COLORTERM")
  [ -n "${LC_ALL:-}" ] && BWRAP_ARGS+=(--setenv LC_ALL "$LC_ALL")

  bwrap "${BWRAP_ARGS[@]}" bash --rcfile "$SANDBOX_HOME/.lab_rc" -i
else
  bash --rcfile "$RC_FILE" -i
fi
EOF

chmod +x "$RUNNER_SCRIPT"

# Launch detached in terminal
case "$TERMINAL_BIN" in
  foot)
    foot --title="Linux Learning Lab - $TITLE" bash "$RUNNER_SCRIPT" "$TITLE" "$CMD" "$MODE" "$WORKDIR" &
    ;;
  kitty)
    kitty --title "Linux Learning Lab - $TITLE" bash "$RUNNER_SCRIPT" "$TITLE" "$CMD" "$MODE" "$WORKDIR" &
    ;;
  alacritty)
    alacritty --title "Linux Learning Lab - $TITLE" -e bash "$RUNNER_SCRIPT" "$TITLE" "$CMD" "$MODE" "$WORKDIR" &
    ;;
  ghostty)
    ghostty --title="Linux Learning Lab - $TITLE" -e bash "$RUNNER_SCRIPT" "$TITLE" "$CMD" "$MODE" "$WORKDIR" &
    ;;
  *)
    "$TERMINAL_BIN" -e bash "$RUNNER_SCRIPT" "$TITLE" "$CMD" "$MODE" "$WORKDIR" &
    ;;
esac
