#!/usr/bin/env bash
# Install the Google Cloud CLI (gcloud), which the orchard skill uses to reach the ORCHARD
# cluster, following https://docs.cloud.google.com/sdk/docs/install-sdk:
#   1. download the archive for your platform (you choose; default 64-bit x86 Linux)
#   2. extract it (into your home directory by default, giving ~/google-cloud-sdk)
#   3. run google-cloud-sdk/install.sh (it asks whether to add gcloud to your PATH)
#   4. put gcloud on PATH for the rest of this script
#   5. run `gcloud init --console-only` to log in
# It then offers a first connection to the ORCHARD login node, which creates gcloud's ssh
# key pair. If gcloud is already installed, it skips straight to step 5.
#
# Run it yourself, not through an agent: the installer and the login are interactive.
#
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/Alex-Shen-CMU/stats-agent-setup/main/gcloud_install.sh | bash
#   bash gcloud_install.sh [options]
#
# Options:
#   --prefix PATH   directory to extract google-cloud-sdk into (default: $HOME)
#   --arch NAME     linux-x86_64 | linux-arm | linux-x86 | darwin-arm | darwin-x86_64 (skips the menu)
set -uo pipefail

PREFIX="$HOME"
ARCH=""
BASE_URL="https://dl.google.com/dl/cloudsdk/channels/rapid/downloads"
ORCHARD_SSH=(compute ssh --zone "us-central1-c" "orchard-login-001" --project "cmu-gpu-cloud" --tunnel-through-iap)

die() { echo "error: $*" >&2; exit 1; }

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix) PREFIX="${2:-}"; shift 2 ;;
    --arch) ARCH="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,21p' "${BASH_SOURCE[0]:-/dev/null}" 2>/dev/null || true; exit 0 ;;
    *) die "unknown option: $1" ;;
  esac
done

# When piped through `curl | bash`, stdin is the script itself, so prompts (and the
# interactive installer and login) read from the terminal.
(: < /dev/tty) 2>/dev/null || die "this script is interactive and needs a terminal; run it yourself, not through an agent"
TTY=/dev/tty

ask() {  # ask "prompt" default -> echoes answer
  local reply=""
  printf '%s' "$1" > "$TTY"
  read -r reply < "$TTY" || true
  echo "${reply:-$2}"
}

ask_yn() {  # ask_yn "question" y|n -> 0 for yes
  local hint="[y/n]" reply
  [ "$2" = y ] && hint="[Y/n]"
  [ "$2" = n ] && hint="[y/N]"
  while :; do
    reply="$(ask "$1 $hint: " "$2")"
    case "$reply" in
      y|Y|yes|Yes|YES) return 0 ;;
      n|N|no|No|NO) return 1 ;;
      *) echo "Please answer y or n." ;;
    esac
  done
}

archive_for() {  # archive_for arch -> archive file name
  case "$1" in
    linux-x86_64)  echo "google-cloud-cli-linux-x86_64.tar.gz" ;;
    linux-arm)     echo "google-cloud-cli-linux-arm.tar.gz" ;;
    linux-x86)     echo "google-cloud-cli-linux-x86.tar.gz" ;;
    darwin-arm)    echo "google-cloud-cli-darwin-arm.tar.gz" ;;
    darwin-x86_64) echo "google-cloud-cli-darwin-x86_64.tar.gz" ;;
    *) return 1 ;;
  esac
}

choose_arch() {
  local default=1 choice
  # Default to 64-bit x86 Linux; on a Mac, default to the matching macOS build instead.
  if [ "$(uname -s)" = Darwin ]; then
    case "$(uname -m)" in arm64|aarch64) default=4 ;; *) default=5 ;; esac
  fi
  cat > "$TTY" <<EOF
Which build of the Google Cloud CLI? (this machine: $(uname -s) $(uname -m))
  1) Linux, 64-bit x86 (x86_64)
  2) Linux, ARM (aarch64 / arm64)
  3) Linux, 32-bit x86
  4) macOS, Apple silicon (arm64)
  5) macOS, Intel (x86_64)
EOF
  choice="$(ask "Choice [1-5, default $default]: " "$default")"
  case "$choice" in
    1) ARCH=linux-x86_64 ;;
    2) ARCH=linux-arm ;;
    3) ARCH=linux-x86 ;;
    4) ARCH=darwin-arm ;;
    5) ARCH=darwin-x86_64 ;;
    *) die "invalid choice: $choice" ;;
  esac
}

# Find gcloud on PATH or in the default install location.
find_gcloud() {
  if command -v gcloud >/dev/null 2>&1; then
    command -v gcloud
  elif [ -x "$PREFIX/google-cloud-sdk/bin/gcloud" ]; then
    echo "$PREFIX/google-cloud-sdk/bin/gcloud"
  else
    return 1
  fi
}

install_sdk() {
  local file url sdk
  command -v curl >/dev/null 2>&1 || die "curl not found"
  command -v tar >/dev/null 2>&1 || die "tar not found"
  [ -d "$PREFIX" ] || die "directory does not exist: $PREFIX"
  PREFIX="$(cd "$PREFIX" && pwd)"
  sdk="$PREFIX/google-cloud-sdk"

  [ -n "$ARCH" ] || choose_arch
  file="$(archive_for "$ARCH")" || die "unknown --arch: $ARCH"
  url="$BASE_URL/$file"

  if [ -e "$sdk" ]; then
    echo "$sdk already exists."
    if ask_yn "Remove it and install a fresh copy?" n; then
      rm -rf "$sdk" || die "could not remove $sdk"
    else
      die "not overwriting $sdk; pass --prefix to install elsewhere"
    fi
  fi

  TMP_DL="$(mktemp -d)"
  trap 'rm -rf "$TMP_DL"' EXIT
  echo
  echo "1. Downloading $url"
  curl -fL --progress-bar -o "$TMP_DL/$file" "$url" || die "download failed"
  echo "2. Extracting into $PREFIX"
  tar -xf "$TMP_DL/$file" -C "$PREFIX" || die "could not extract $file"
  echo "3. Running $sdk/install.sh"
  echo "   Answer 'Y' when it asks to update your PATH, so gcloud is available in new shells."
  "$sdk/install.sh" < "$TTY" || die "google-cloud-sdk/install.sh failed"
}

echo "This script installs the Google Cloud CLI (gcloud) and logs you in, for the ORCHARD cluster."

GCLOUD="$(find_gcloud)"
if [ -n "$GCLOUD" ]; then
  echo "gcloud is already installed: $GCLOUD"
  if ask_yn "Reinstall it?" n; then
    install_sdk
    GCLOUD=""
  fi
else
  install_sdk
fi

# 4. Put gcloud on PATH for the rest of this script. The installer's PATH change only
# applies to new shells, and a script can't change its parent shell's PATH.
if [ -z "$GCLOUD" ]; then
  echo "4. Adding gcloud to PATH for this script"
  if [ -f "$PREFIX/google-cloud-sdk/path.bash.inc" ]; then
    # shellcheck disable=SC1091
    source "$PREFIX/google-cloud-sdk/path.bash.inc"
  fi
  GCLOUD="$(find_gcloud)" || die "gcloud not found after installing; check $PREFIX/google-cloud-sdk"
fi

echo
if account="$("$GCLOUD" auth list --filter=status:ACTIVE --format='value(account)' 2>/dev/null)" && [ -n "$account" ]; then
  echo "gcloud is logged in as $account."
  if ask_yn "Run 'gcloud init --console-only' anyway (to switch account or settings)?" n; then
    "$GCLOUD" init --console-only < "$TTY" || echo "gcloud init did not finish."
  fi
else
  echo "5. Running 'gcloud init --console-only'. Log in with the Google account that has ORCHARD access."
  "$GCLOUD" init --console-only < "$TTY" || echo "gcloud init did not finish; rerun 'gcloud init --console-only' later."
fi

# First connection: gcloud creates ~/.ssh/google_compute_engine and registers it.
echo
key="$HOME/.ssh/google_compute_engine"
if [ -f "$key" ]; then
  echo "gcloud's ssh key already exists ($key)."
else
  echo "The first connection to ORCHARD creates gcloud's ssh key pair ($key)."
  echo "Leave the passphrase empty when asked, so your agent can connect without typing one."
fi
if ask_yn "Connect to the ORCHARD login node now to check it works?" y; then
  if "$GCLOUD" "${ORCHARD_SSH[@]}" --command 'echo "Connected to $(hostname) as $(whoami)"' < "$TTY"; then
    orchard_ok=1
  else
    orchard_ok=0
    echo "The connection failed. If the error mentions IAP or permission, ask the ORCHARD admins"
    echo "to confirm your account has access to the cmu-gpu-cloud project."
  fi
fi

echo
echo "Done."
echo "  gcloud: $GCLOUD"
[ "${orchard_ok:-}" = 1 ] && echo "  ORCHARD: connection works"
echo "  Open a new terminal (or restart your shell) so gcloud is on your PATH there too."
echo "  To connect yourself:"
echo "    gcloud ${ORCHARD_SSH[*]}"
exit 0
