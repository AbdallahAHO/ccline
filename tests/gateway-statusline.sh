#!/usr/bin/env bash
set -eu
renderer=${1:-$(cd "$(dirname "$0")/../bin" && pwd)/statusline.sh}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export HOME="$work/home" TMPDIR="$work/tmp" PATH="$work/bin:$PATH"
export CCLINE_ROUTE=gateway CCLINE_QUOTA_BINDING=fixture-a CCLINE_QUOTA_FILE="$work/windows.json"
mkdir -p "$HOME" "$TMPDIR" "$work/bin"
for tool in curl security secret-tool; do
  printf '#!/bin/sh\necho called >> "$TMPDIR/forbidden"\nexit 1\n' > "$work/bin/$tool"
  chmod +x "$work/bin/$tool"
done
now=$(date +%s)
jq -n --argjson now "$now" '{binding:"fixture-a",observed_at:$now,windows:[{seconds:604800,used_percent:32,reset_at:($now+86400)},{seconds:18000,used_percent:0,reset_at:($now+60)}]}' > "$CCLINE_QUOTA_FILE"
render() {
  jq -n --arg id "$1" --arg display "$2" --arg dir "$HOME" '{model:{id:$id,display_name:$display},workspace:{current_dir:$dir,project_dir:$dir},cost:{total_cost_usd:42},rate_limits:{five_hour:{used_percentage:99}}}' |
    bash "$renderer" | sed $'s/\033\\[[0-9;]*m//g'
}
contains() { [[ "$out" == *"$1"* ]] || { printf 'missing %s in %s\n' "$1" "$out" >&2; exit 1; }; }
absent() { [[ "$out" != *"$1"* ]] || { printf 'unexpected %s in %s\n' "$1" "$out" >&2; exit 1; }; }
out=$(render gpt-6.2-astra 'GPT-6.2 Astra'); contains 'Codex: GPT-6.2 Astra'; contains '0% used'; contains '32% used'; contains resets; contains ctx; absent '99%'; absent '$42'
out=$(render claude-fable-5-dd-los-1.6-tpg 'Fable 5'); contains 'Codex: gpt-6.1-sol'; absent Astra
out=$(render claude-fable-5-dd-2k-imik 'Fable 5'); contains kimi-k2; absent 'Codex:'; absent '% used'
out=$(render other Fable); contains Gateway; absent Fable; absent '% used'
out=$(CCLINE_QUOTA_BINDING=fixture-b render gpt-6-luna Luna); absent '% used'
jq '.observed_at -= 1000' "$CCLINE_QUOTA_FILE" > "$work/stale"; out=$(CCLINE_QUOTA_FILE="$work/stale" render gpt-6-luna Luna); absent '% used'
jq '.windows[0].reset_at=1' "$CCLINE_QUOTA_FILE" > "$work/partial"; out=$(CCLINE_QUOTA_FILE="$work/partial" render gpt-6-luna Luna); contains '0% used'; absent weekly
jq '.windows[0].used_percent=null | .windows[1].seconds=3600' "$CCLINE_QUOTA_FILE" > "$work/invalid"; out=$(CCLINE_QUOTA_FILE="$work/invalid" render gpt-6-luna Luna); absent '% used'
out=$(CCLINE_QUOTA_FILE="$work/missing" render gpt-6-luna Luna); absent '% used'; contains ctx
native="$TMPDIR/claude-$(id -u)"; test ! -e "$native" || { echo 'gateway touched native cache' >&2; exit 1; }
mkdir -p "$native"; printf '%s' '{"seven_day":{"utilization":47},"five_hour":{"utilization":71}}' > "$native/statusline-usage-cache.json"
out=$(render gpt-6-luna Luna); absent '47%'; absent '71%'; absent '99%'
out=$(CCLINE_ROUTE='' render claude-opus 'Opus 4.7'); contains O4.7; contains '$42'; contains '99%'; absent 'Codex:'
test ! -e "$TMPDIR/forbidden"
printf 'Gateway model switching, account isolation, windows and native regression: passed\n'
