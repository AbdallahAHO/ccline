#!/usr/bin/env bash
set -eu
renderer=${1:-$(cd "$(dirname "$0")/../bin" && pwd)/statusline.sh}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" TMPDIR="$work/tmp" PATH="$work/bin:$PATH" CCLINE_ROUTE=local
unset CLAUDE_AUTOCOMPACT_PCT_OVERRIDE CLAUDE_CODE_AUTO_COMPACT_WINDOW DISABLE_AUTO_COMPACT DISABLE_COMPACT
mkdir -p "$HOME" "$TMPDIR" "$work/bin"
for tool in curl security secret-tool; do
  printf '#!/bin/sh\necho called >> "$TMPDIR/forbidden"\nexit 1\n' > "$work/bin/$tool"
  chmod +x "$work/bin/$tool"
done
# A 131072 window compacts at 131072 - 20000 - 13000 = 98072 tokens.
render() {
  jq -n --arg dir "$HOME" --argjson used "$1" '{model:{id:"qwen4-35b-a3b",display_name:"qwen4-35b-a3b"},
    workspace:{current_dir:$dir,project_dir:$dir},cost:{total_cost_usd:3.5,total_duration_ms:900000},
    rate_limits:{five_hour:{used_percentage:99}},exceeds_200k_tokens:true,
    prompt_cache:{caching_observed:true,warm:false,recache_tokens_if_cold:47000},
    context_window:{context_window_size:131072,used_percentage:10,current_usage:{input_tokens:$used,cache_creation_input_tokens:0,cache_read_input_tokens:0}}}' |
    bash "$renderer" | sed $'s/\033\\[[0-9;]*m//g'
}
contains() { [[ "$out" == *"$1"* ]] || { printf 'missing %s in %s\n' "$1" "$out" >&2; exit 1; }; }
absent() { [[ "$out" != *"$1"* ]] || { printf 'unexpected %s in %s\n' "$1" "$out" >&2; exit 1; }; }
out=$(render 47000); contains 'Local: qwen4-35b-a3b'; contains '47k/98k'; absent '$3.50'; absent '99%'; absent '200k+'; absent 'cache'
out=$(render 85000); contains 'compact soon'
out=$(render 99000); contains 'compacting'
out=$(CLAUDE_CODE_AUTO_COMPACT_WINDOW=110000 render 47000); contains '47k/77k'
out=$(CLAUDE_AUTOCOMPACT_PCT_OVERRIDE=80 render 47000); contains '47k/89k'
test ! -e "$TMPDIR/forbidden"
test ! -e "$TMPDIR/claude-$(id -u)" || { echo 'local route touched the native usage cache' >&2; exit 1; }
printf 'Local label, real window, compaction warnings, no cost or account limits: passed\n'
