#!/bin/bash
# Blocks destructive git commands from Claude. Based on Matt Pocock's
# git-guardrails skill. Pushes are allowed only to feature branches: Coolify
# deploys on push, so main/master, force and delete pushes stay manual.
# POSIX classes instead of \s and \b so it behaves the same with macOS grep.

INPUT=$(cat)
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty')
CWD=$(echo "$INPUT" | jq -r '.cwd // empty')
S='[[:space:]]'
E='([[:space:];&|)]|$)'

block() {
  echo "BLOCKED: '$COMMAND' $1. The user has prevented you from doing this; ask them to run it by hand." >&2
  exit 2
}

DANGEROUS_PATTERNS=(
  "git reset --hard"
  "git clean -fd"
  "git clean -f"
  "git branch -D"
  "git checkout \."
  "git restore \."
  "reset --hard"
)

for pattern in "${DANGEROUS_PATTERNS[@]}"; do
  if echo "$COMMAND" | grep -qE "$pattern"; then
    block "matches dangerous pattern '$pattern'"
  fi
done

# Any command with git and push in it is checked; false positives (the words
# in a commit message) are acceptable, misses are not.
if echo "$COMMAND" | grep -qE "(^|[^[:alnum:]])git([^[:alnum:]].*)?${S}push$E"; then
  if echo "$COMMAND" | grep -qE -- "--(force|force-with-lease|force-if-includes|mirror|all|delete|prune)|${S}-[[:alpha:]]*[fd]$E|${S}\+[^[:space:]]|${S}:[^[:space:]]"; then
    block "is a force, delete or mass push"
  fi
  if echo "$COMMAND" | grep -qE "(^|[[:space:]:/])(main|master)$E"; then
    block "pushes to main/master"
  fi

  # Branch the push runs from: `git -C dir`, else the last `cd dir`, else cwd.
  DIR=$(echo "$COMMAND" | grep -oE -- "-C$S+[^[:space:];&|]+" | tail -1 | awk '{print $2}')
  [ -z "$DIR" ] && DIR=$(echo "$COMMAND" | grep -oE "(^|[;&|]$S*)cd$S+[^[:space:];&|]+" | tail -1 | awk '{print $NF}')
  [ -z "$DIR" ] && DIR="$CWD"
  DIR=${DIR//\"/}; DIR=${DIR//\'/}
  DIR=${DIR/#\~/$HOME}; DIR=${DIR/#\$HOME/$HOME}
  case "$DIR" in /*) ;; *) DIR="$CWD/$DIR" ;; esac
  BRANCH=$(git -C "$DIR" symbolic-ref --short -q HEAD 2>/dev/null)
  [ -z "$BRANCH" ] && block "runs from a directory whose branch could not be determined"
  case "$BRANCH" in
    main|master) block "runs from branch $BRANCH" ;;
  esac
fi

exit 0
