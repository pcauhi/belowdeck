#!/usr/bin/env bash
# Tests for check-leaks.sh in throwaway repositories. Fake secrets are assembled at run time so this file stays clean.
set -uo pipefail
CHECK="$(cd "$(dirname "$0")" && pwd)/check-leaks.sh"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
FAIL=0; N=0
AT='@'; SAFE="1+dev${AT}users.noreply.github.com"; REAL="someone${AT}mailprovider.com"

repo() { rm -rf "$TMP/r"; git init -q "$TMP/r"; cd "$TMP/r"; : > "$TMP/terms"; say 'hello' a.txt; }
say() { printf '%s\n' "$1" > "$2"; git add "$2"; git -c user.name=dev -c user.email="${3:-$SAFE}" commit -qm "${4:-change}"; }
expect() { # expect <pass|fail> <name> [args]
  local want=$1 name=$2; shift 2; N=$((N + 1))
  if BELOWDECK_PRIVATE_TERMS="$TMP/terms" bash "$CHECK" "$@" > "$TMP/out" 2>&1; then got=pass; else got=fail; fi
  [[ $got == "$want" ]] || { echo "not ok: $name (wanted $want)"; cat "$TMP/out"; FAIL=1; }
}

repo; expect pass "a clean tree"
repo; say "-----BEGIN OPENSSH PRIVATE ""KEY-----" k; expect fail "a private key"
repo; say "token ghp_$(printf 'a%.0s' {1..36})" t; expect fail "a GitHub token"
repo; say "ssh 100.101"".102.103" h; expect fail "a tailnet address"
repo; say "host box.tail1234.ts"".net" h; expect fail "a tailnet name"
repo; say "write to $REAL" m; expect fail "a real email address"
repo; say "write to you${AT}example.com and see icon${AT}2x.png" m; expect pass "placeholder addresses"
repo; say "the Zebra server" s; echo zebra > "$TMP/terms"; expect fail "a private word, any case"
repo; say "zebrafish" s; echo zebra > "$TMP/terms"; expect pass "a private word inside a longer word"
repo; echo zebra > zebra.md; git add zebra.md; git -c user.name=dev -c user.email=$SAFE commit -qm add; echo zebra > "$TMP/terms"; expect fail "a private word in a file name"

repo; base=$(git rev-parse HEAD); echo zebra > "$TMP/terms"; say "the zebra" s; say "gone" s
expect pass "tree after removal"; expect fail "a private word left in history" --commits "$base..HEAD"
repo; base=$(git rev-parse HEAD); echo zebra > "$TMP/terms"; say x x "$SAFE" "fix for zebra"; expect fail "a private word in a commit message" --commits "$base..HEAD"
repo; base=$(git rev-parse HEAD); echo zebra > "$TMP/terms"; say x x "$REAL"; expect fail "a real address as author" --commits "$base..HEAD"
repo; base=$(git rev-parse HEAD); echo zebra > "$TMP/terms"; say fine x; expect pass "a clean commit range" --commits "$base..HEAD"
repo; rm "$TMP/terms"; expect fail "a required word list that is missing" --require-terms

# The hook, through a real push.
HERE=$(dirname "$CHECK")
repo; git init -q --bare "$TMP/remote.git"; rm -rf "$TMP/r/scripts"; mkdir scripts .githooks
cp "$CHECK" scripts/; cp "$HERE/../.githooks/pre-push" .githooks/
git config core.hooksPath .githooks; git remote add up "$TMP/remote.git"; echo zebra > "$TMP/terms"
push() { BELOWDECK_PRIVATE_TERMS="$TMP/terms" git push -q up HEAD:refs/heads/$1 > "$TMP/out" 2>&1; }
N=$((N + 1)); push main || { echo "not ok: clean push of a new branch"; cat "$TMP/out"; FAIL=1; }
say "the zebra" s; N=$((N + 1)); push main && { echo "not ok: push with a private word went through"; FAIL=1; }
N=$((N + 1)); push other && { echo "not ok: new branch with a private word went through"; FAIL=1; }

echo "$N checks, $([[ $FAIL == 0 ]] && echo all passed || echo FAILURES)"; exit $FAIL
