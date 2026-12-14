#!/usr/bin/env bash
# Starts Butler role tests on Android: one workflow run per feature brief of briefs/butler/,
# with the role personas that feature concerns. On this Mac instead: scripts/local_run.sh.
# Usage: bash scripts/butler_run.sh <feature|all|list> [model] [extra gh -f args...]
#   bash scripts/butler_run.sh roles-tour
#   bash scripts/butler_run.sh finance haiku
#   bash scripts/butler_run.sh all sonnet -f record_video=true
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/butler_features.sh

FEATURE=${1:-list}; MODEL=${2:-sonnet}; shift $(( $# > 2 ? 2 : $# )) || true
if [ "$FEATURE" = list ]; then
  for f in $BUTLER_FEATURES; do printf '%-18s %s\n' "$f" "$(personas_for "$f")"; done; exit 0
fi
[ "$FEATURE" = all ] && TODO=$BUTLER_FEATURES || TODO=$FEATURE

for f in $TODO; do
  P=$(personas_for "$f") || { echo "Unknown feature: $f (try: list)"; exit 1; }
  gh workflow run agent-testers.yml \
    -f source_repo=madarX/madarx-concierge -f ref=main \
    -f app_dir=apps/mobile -f app_id=io.madarx.concierge -f framework=flutter \
    -f "build_args=--dart-define=API_BASE_URL=https://butler.madarx.io --dart-define=VAULT_LOCK=false" \
    -f android_personas="$P" -f ios_personas=none \
    -f brief="briefs/butler/$f.md" -f model="$MODEL" "$@"
  echo "Started $f: $P ($MODEL)"
  sleep 2
done
echo "Follow: gh run watch    Results: bash scripts/collect.sh <run id>"
