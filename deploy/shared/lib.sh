# shellcheck shell=bash disable=SC2034
# Shared by install.sh and himma (shared hosting). Sourced, not run.

APP="$(cd "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../.." && pwd)"
TOOLS="$HOME/.himma"

say()  { printf '\n\033[1;32m==> %s\033[0m\n' "$*"; }
warn() { printf '\033[1;33m!!  %s\033[0m\n' "$*"; }
die()  { printf '\033[1;31mXX  %s\033[0m\n' "$*" >&2; exit 1; }

# The site uses the PHP version chosen in hPanel, but the terminal's "php" can be older:
# take the first PHP 8.3+ (Hostinger keeps each version under /opt/alt).
find_php() {
  local p
  for p in "${PHP:-}" php /opt/alt/php85/usr/bin/php /opt/alt/php84/usr/bin/php /opt/alt/php83/usr/bin/php \
           /usr/bin/php8.5 /usr/bin/php8.4 /usr/bin/php8.3; do
    if [ -z "$p" ] || ! command -v "$p" >/dev/null 2>&1; then continue; fi
    if "$p" -r 'exit(version_compare(PHP_VERSION, "8.3.0", ">=") ? 0 : 1);' 2>/dev/null; then
      command -v "$p"
      return 0
    fi
  done
  return 1
}

PHP="$(find_php)" || die "PHP 8.3 or newer was not found. In hPanel: Advanced -> PHP Configuration -> 8.3, then run this again."

artisan() { "$PHP" "$APP/artisan" "$@"; }
env_value() { sed -n "s/^$1='\{0,1\}\([^']*\)'\{0,1\}$/\1/p" "$APP/.env" | head -1; }

# Hostinger's shell has no /dev/fd and maybe no /dev/tty: questions use the terminal itself then
tty_ok() { { : </dev/tty; } 2>/dev/null; }
has_tty() { tty_ok || [ -t 0 ]; }

# Ask on the terminal unless the answer was given as a variable
ask() {
  local var="$1" prompt="$2" default="${3:-}" secret="${4:-}" reply=""
  local opts=(-p "$prompt${default:+ [$default]}: ")
  if [ -n "${!var:-}" ]; then return; fi
  has_tty || die "No terminal to ask \"$prompt\": give $var=... before the command."
  [ -n "$secret" ] && opts=(-s -p "$prompt: ")
  if tty_ok; then read -r "${opts[@]}" reply </dev/tty; else read -r "${opts[@]}" reply; fi
  if [ -n "$secret" ]; then echo >&2; fi
  printf -v "$var" '%s' "${reply:-$default}"
}

# "https://www.Example.com/x" -> "example.com"
normalize_domain() {
  local d="$1"
  d="${d#http://}"; d="${d#https://}"; d="${d#www.}"; d="${d%%/*}"
  printf '%s' "$d" | tr '[:upper:]' '[:lower:]'
}
valid_domain() { [[ "$1" =~ ^[a-z0-9.-]+\.[a-z]{2,}$ ]]; }

# The folder a website's visitors see on this hosting
site_dir() { printf '%s/domains/%s/public_html' "$HOME" "$1"; }

# Another website lives in this folder (a hosting can hold several): a link to another app, or more than one
# file, hidden ones and cgi-bin aside. A website just added in hPanel holds one placeholder page; the install
# keeps that aside in public_html.before-himma.
holds_site() {
  local dir="$1"
  if [ -L "$dir" ]; then
    [ "$(readlink -f "$dir")" != "$(readlink -f "$APP/public")" ]
    return
  fi
  [ -d "$dir" ] || return 1
  [ "$(find "$dir" -mindepth 1 -maxdepth 1 ! -name '.*' ! -name cgi-bin | wc -l)" -gt 1 ]
}

# Replace the line KEY=... of .env with the given line (or add it). The line goes through the environment, so
# passwords with any character stay as they are; the file keeps its owner-only permissions.
set_env_line() {
  local key="$1" tmp="$APP/.env.tmp"
  LINE="$2" awk -v key="$key" '
    index($0, key "=") == 1 { if (!done) print ENVIRON["LINE"]; done = 1; next }
    { print }
    END { if (!done) print ENVIRON["LINE"] }' "$APP/.env" > "$tmp"
  cat "$tmp" > "$APP/.env"
  rm -f "$tmp"
}
