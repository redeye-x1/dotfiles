#!/bin/bash
# Blocks destructive git commands from Claude. Based on Matt Pocock's
# git-guardrails skill. Pushes are not checked; CLAUDE.md governs them.

INPUT=$(cat)
COMMAND=$(echo "$INPUT" | jq -r '.tool_input.command // empty')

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

exit 0
