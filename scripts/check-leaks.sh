#!/usr/bin/env bash
# Stops keys, addresses and your own private words reaching a public repository.
#   scripts/check-leaks.sh                    every tracked file
#   scripts/check-leaks.sh --commits A..B     what each commit adds: lines, file names, message, author
#   scripts/check-leaks.sh --require-terms    fail if your private word list is missing
# Your private words (names, machines, hosts), one per line, live outside the repository:
#   ${BELOWDECK_PRIVATE_TERMS:-~/.config/belowdeck/private-terms}
set -uo pipefail
cd "$(git rev-parse --show-toplevel)" || exit 2
export LC_ALL=C

RANGE="" REQUIRE=0
while [[ $# -gt 0 ]]; do
  case $1 in
    --commits) RANGE=$2; shift 2 ;;
    --require-terms) REQUIRE=1; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

TERMS=${BELOWDECK_PRIVATE_TERMS:-$HOME/.config/belowdeck/private-terms}
WORK=$(mktemp -d); trap 'rm -rf "$WORK"' EXIT
WORDS="$WORK/words"
# Each word matches unless a letter is right beside it, so "zebra2" and "zebra_box" count and "zebrafish" doesn't.
[[ -f $TERMS ]] && tr -d '\r' < "$TERMS" | grep -vE '^[[:space:]]*(#|$)' | sed -e 's/[][\.*^$()+?{}|]/\\&/g' -e 's/.*/(^|[^A-Za-z])&([^A-Za-z]|$)/' > "$WORDS"
if [[ ! -s $WORDS ]]; then
  if [[ $REQUIRE == 1 ]]; then echo "No private words found in $TERMS; refusing to go on without them." >&2; exit 1; fi
  echo "Note: your own names and hosts were not checked ($TERMS is missing or empty)."
fi

# Things nobody should publish. 100.64.0.x, example.* and noreply addresses are the placeholders that pass.
SECRETS='BEGIN [A-Z ]*PRIVATE KEY|AGE-SECRET-KE[Y]-1|gh[pousr]_[A-Za-z0-9]{36}|github_pat_[A-Za-z0-9_]{40}|sk-[A-Za-z0-9_-]{32}|sk_live_[A-Za-z0-9]{24}|ssh-(ed25519|rsa) AAAA[A-Za-z0-9+/]{40}|tskey-[a-z]+-[A-Za-z0-9]|AKIA[0-9A-Z]{16}|xox[baprs]-[A-Za-z0-9-]{20}'
TAILNET='(^|[^0-9.])100\.(6[5-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]{1,3}\.[0-9]{1,3}|(^|[^0-9.])100\.64\.[1-9][0-9]*\.[0-9]{1,3}|[a-z0-9-]+\.tail[a-z0-9-]*\.ts\.net'
EMAIL='[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}'
SAFE_EMAIL='@users\.noreply\.github\.com$|^noreply@|^git@|@([a-z0-9-]+\.)?example\.(com|org|net)$|@[0-9]x\.png$|@[a-z0-9-]+\.(service|timer|socket)$'

FOUND=0
report() { # report <what> <matching lines on stdin>
  local hits; hits=$(cat)
  [[ -z $hits ]] && return
  FOUND=1; echo "✘ $1"; printf '%s\n' "$hits" | cut -c1-200 | head -20 | sed 's/^/    /'
}
scan() { # scan <label> <file of text>
  report "$1: key or token" < <(grep -naE -e "$SECRETS" "$2")
  report "$1: private network address" < <(grep -naE -e "$TAILNET" "$2")
  report "$1: email address" < <(grep -ohaE "$EMAIL" "$2" | grep -vE "$SAFE_EMAIL" | sort -u)
  [[ -s $WORDS ]] && report "$1: your private word" < <(grep -niaE -f "$WORDS" "$2")
}

if [[ -z $RANGE ]]; then
  # file:line:text for every tracked text file, then the names themselves.
  git grep -nIE -e '' -- . > "$WORK/text"; git ls-files >> "$WORK/text"
  scan "tracked files" "$WORK/text"
else
  COMMITS=$(git rev-list $RANGE) || exit 2   # unquoted: "A..B" or "A --not --remotes=x"
  for c in $COMMITS; do
    short=${c:0:7}
    git show -m --first-parent --format= --no-color "$c" | grep -aE '^\+' > "$WORK/text"
    git show -m --first-parent --format= --name-only "$c" >> "$WORK/text"
    git log -1 --format='%an%n%cn%n%B' "$c" >> "$WORK/text"
    scan "commit $short" "$WORK/text"
    # The maintainer's commits must carry a no-reply address.
    [[ -s $WORDS ]] && report "commit $short: author or committer address" < <(git log -1 --format='%ae%n%ce' "$c" | grep -vE "$SAFE_EMAIL" | sort -u)
    git show -m --first-parent --format= --name-only --diff-filter=AM "$c" | grep -iE '\.(png|jpe?g|gif|pdf|mov|mp4|zip)$' |
      sed "s/^/  look at it yourself (not text-checked), commit $short: /"
  done
fi

[[ $FOUND == 0 ]] && { echo "No leaks found."; exit 0; }
echo "Stopped: remove the above before publishing."; exit 1
