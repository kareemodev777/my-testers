#!/usr/bin/env bash
# Starts Butler role tests on Android: one workflow run per feature brief of briefs/butler/,
# with the role personas that feature concerns.
# Usage: bash scripts/butler_run.sh <feature|all|list> [model] [extra gh -f args...]
#   bash scripts/butler_run.sh roles-tour
#   bash scripts/butler_run.sh finance haiku
#   bash scripts/butler_run.sh all sonnet -f record_video=true
set -euo pipefail
cd "$(dirname "$0")/.."

personas_for() {
  case "$1" in
    roles-tour)        echo butler-principal,butler-family,butler-teen,butler-child,butler-hm,butler-staff,butler-office ;;
    butler-chat)       echo butler-principal,butler-family,butler-teen,butler-child,butler-hm,butler-staff ;;
    household-ops)     echo butler-principal,butler-family,butler-teen,butler-child,butler-hm,butler-staff ;;
    staff-requests)    echo butler-principal,butler-hm,butler-staff ;;
    calendar-comms)    echo butler-principal,butler-family,butler-hm ;;
    travel-bookings)   echo butler-principal,butler-family,butler-teen,butler-hm ;;
    finance)           echo butler-principal,butler-family,butler-teen,butler-hm,butler-office ;;
    family-identity)   echo butler-principal,butler-family,butler-teen ;;
    youth)             echo butler-child,butler-teen,butler-principal,butler-family ;;
    properties-issues) echo butler-principal,butler-hm,butler-staff ;;
    *) return 1 ;;
  esac
}
FEATURES="roles-tour butler-chat household-ops staff-requests calendar-comms travel-bookings finance family-identity youth properties-issues"

FEATURE=${1:-list}; MODEL=${2:-sonnet}; shift $(( $# > 2 ? 2 : $# )) || true
if [ "$FEATURE" = list ]; then
  for f in $FEATURES; do printf '%-18s %s\n' "$f" "$(personas_for "$f")"; done; exit 0
fi
[ "$FEATURE" = all ] && TODO=$FEATURES || TODO=$FEATURE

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
