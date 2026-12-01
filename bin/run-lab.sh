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

if [ "$MODE" = "sandbox" ]; then
  SANDBOX_DIR=$(mktemp -d /tmp/omarchy-learn-sandbox-XXXXXX)
  if [ -f "$REAL_HOME/.bashrc" ]; then
    cp "$REAL_HOME/.bashrc" "$SANDBOX_DIR/.bashrc" 2>/dev/null || printf '# Sandbox .bashrc\n' > "$SANDBOX_DIR/.bashrc"
  else
    printf '# Sandbox .bashrc\n' > "$SANDBOX_DIR/.bashrc"
  fi
  RC_FILE="$SANDBOX_DIR/.lab_rc"
else
  RC_FILE=$(mktemp /tmp/omarchy-learn-rc-XXXXXX.sh)
fi

export OMARCHY_LAB_TITLE="$TITLE"
export OMARCHY_LAB_CMD="$CMD"
export OMARCHY_LAB_MODE="$MODE"
export OMARCHY_LAB_WORKDIR="$WORKDIR"
export OMARCHY_LAB_SANDBOX_DIR="$SANDBOX_DIR"
export OMARCHY_LAB_REAL_HOME="$REAL_HOME"

cat << 'RCEOF' > "$RC_FILE"
[ -f "$OMARCHY_LAB_REAL_HOME/.bashrc" ] && source "$OMARCHY_LAB_REAL_HOME/.bashrc" 2>/dev/null || true

# Keep progress & desktop config pointing to real user dirs even in sandbox mode
export OMARCHY_LEARN_HOME="$OMARCHY_LAB_REAL_HOME"
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-$OMARCHY_LAB_REAL_HOME/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-$OMARCHY_LAB_REAL_HOME/.local/share}"
export XDG_CACHE_HOME="${XDG_CACHE_HOME:-$OMARCHY_LAB_REAL_HOME/.cache}"

if [ "$OMARCHY_LAB_MODE" = "sandbox" ]; then
  export HOME="$OMARCHY_LAB_SANDBOX_DIR"
  export HISTFILE="$OMARCHY_LAB_SANDBOX_DIR/.bash_history"
  cd "$OMARCHY_LAB_SANDBOX_DIR"
  _omarchy_lab_sandbox_prompt() {
    if [[ "${PS1:-}" != *"[sandbox]"* ]]; then
      PS1="[sandbox] ${PS1:-\w \$ }"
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
  MODE_LABEL="\033[1;32m🛡️  SANDBOX\033[0m \033[0;90m($OMARCHY_LAB_SANDBOX_DIR — auto-cleaned on exit)\033[0m"
else
  cd "$OMARCHY_LAB_WORKDIR" 2>/dev/null || cd "$OMARCHY_LAB_REAL_HOME"
  MODE_LABEL="\033[1;33m📁 WORKING DIRECTORY\033[0m \033[0;90m($PWD)\033[0m"
fi

echo -e "\033[1;36m==============================================================\033[0m"
echo -e "\033[1;33m  🐧 Omarchy Linux Learning Lab\033[0m"
echo -e "\033[1;37m  Topic:\033[0m \033[1;34m$OMARCHY_LAB_TITLE\033[0m"
echo -e "\033[1;37m  Mode: \033[0m $MODE_LABEL"
echo -e "\033[1;36m==============================================================\033[0m"
echo -e "\033[1;32m  ➜ Suggested Command:\033[0m \033[1;37m$OMARCHY_LAB_CMD\033[0m\n"

echo -e "\033[0;90mExecuting command in $OMARCHY_LAB_MODE environment...\033[0m\n"
eval "$OMARCHY_LAB_CMD" || true

echo -e "\n\033[1;36m--------------------------------------------------------------\033[0m"
echo -e "\033[0;92m✔ Practice command completed.\033[0m"
echo -e "\033[0;90mInteractive bash shell is ready (Up arrow recalls command). Exit when done.\033[0m"
echo -e "\033[1;36m--------------------------------------------------------------\033[0m\n"

history -s "$OMARCHY_LAB_CMD" 2>/dev/null || true
RCEOF

bash --rcfile "$RC_FILE" -i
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
