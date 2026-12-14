#!/usr/bin/env bash
# Butler role tests on this Mac, no GitHub: one visible Android emulator per role persona,
# the same agent script as the workflow (scripts/android/run_agent.sh), on your Claude login.
# Results land in runs/local-<time>/ in the layout scripts/collect.sh writes, so
# SUMMARY.md and scripts/dashboard.py work the same.
#
# Usage: bash scripts/local_run.sh <feature|persona,persona...> [model] [parallel]
#   bash scripts/local_run.sh roles-tour             # 7 roles, sonnet, 3 phones at a time
#   bash scripts/local_run.sh butler-staff haiku 1   # one role, one phone
# Env: APK (default: the Butler debug build), ACCOUNTS (default ~/.mobile-agent-testers/butler-qa-accounts.json)
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
export ANDROID_HOME="${ANDROID_HOME:-$HOME/Library/Android/sdk}"
# avdmanager needs a JDK: Flutter's, else Android Studio's (macOS's /usr/bin/java is only a stub)
if [ -z "${JAVA_HOME:-}" ]; then
  for j in "$(flutter config --list 2>/dev/null | sed -n 's/^ *jdk-dir: //p')" \
           "/Applications/Android Studio.app/Contents/jbr/Contents/Home"; do
    [ -n "$j" ] && [ -x "$j/bin/java" ] && { export JAVA_HOME="$j"; break; }
  done
fi
export PATH="$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
IMAGE="system-images;android-35;google_apis;arm64-v8a"   # google_apis (not Play Store): adb root works, so the language can be set

# --- one persona: worker mode, called by xargs below -------------------------------------
if [ "${1:-}" = --worker ]; then
  IDX=${2%%:*}; PERSONA=${2#*:}; RUN_DIR=$3
  PORT=$((5560 + 2 * IDX)); export ANDROID_SERIAL="emulator-$PORT"
  W="$RUN_DIR/work/$PERSONA"; LOG="$RUN_DIR/$PERSONA.log"
  mkdir -p "$W"
  rsync -a --exclude .git --exclude runs --exclude results --exclude login.md \
    "$ROOT/AGENT_BRIEF.md" "$ROOT/personas.json" "$ROOT/briefs" "$ROOT/scripts" "$W/"
  cp "$APK" "$W/app.apk"
  # The persona's settings, as the workflow's matrix gives them
  ROW=$(cd "$ROOT" && PERSONAS="$PERSONA" PLATFORM=android python3 scripts/matrix.py | sed 's/^android=//')
  eval "$(python3 -c '
import json,sys,shlex
r=json.loads(sys.argv[1])[0]
env={"PROFILE":r["profile"],"DEVICE":r["device"]+" (local emulator, Android 15)","FONT_SCALE":r["font_scale"],
     "THEME":r["theme"],"INCREASE_CONTRAST":r["increase_contrast"],"COLOR_FILTER":r["color_filter"],
     "NETWORK":r["network"],"LOCALE":r["locale"],"GEO":r["geo"]}
print("\n".join(f"export {k}={shlex.quote(str(v))}" for k,v in env.items()))' "$ROW")"
  AVD="mat-$PERSONA"
  if ! emulator -list-avds | grep -qx "$AVD"; then
    avdmanager list device -c | grep -qx "$PROFILE" || PROFILE=pixel_6
    echo no | avdmanager -s create avd -n "$AVD" -k "$IMAGE" -d "$PROFILE" >/dev/null
    printf 'hw.ramSize=4096\nhw.keyboard=no\n' >> "$HOME/.android/avd/$AVD.avd/config.ini"
  fi
  echo "[$PERSONA] starting the emulator ($PROFILE, port $PORT)"
  emulator -avd "$AVD" -port "$PORT" -no-snapshot -no-boot-anim -noaudio -gpu host >"$RUN_DIR/$PERSONA.emulator.log" 2>&1 &
  EMU=$!
  adb wait-for-device
  # A new emulator's first boot takes minutes: wait for the package and settings services too,
  # and never hand the agent a phone that is not up
  READY=""
  for _ in $(seq 1 300); do
    if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] &&
       adb shell pm path android 2>/dev/null | grep -q package: &&
       adb shell settings get global device_name >/dev/null 2>&1; then READY=1; break; fi
    sleep 2
  done
  [ -n "$READY" ] || { echo "[$PERSONA] the emulator did not finish booting in 10 minutes: skipped"; adb emu kill >/dev/null 2>&1; exit 0; }
  sleep 10   # the launcher and the input services settle after boot_completed
  for s in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $s 0; done
  echo "[$PERSONA] agent running (log: $LOG)"
  ( cd "$W" && PERSONA="$PERSONA" APP_ID=io.madarx.concierge BRIEF="$BRIEF" MODEL="$MODEL" \
      BLOCK_HOSTS="" RECORD_VIDEO=false MAP=none TESTER_ACCOUNTS="$(cat "$ACCOUNTS")" \
      CLAUDE_EXTRA_ARGS="--setting-sources project --strict-mcp-config" \
      bash scripts/android/run_agent.sh ) >"$LOG" 2>&1 || echo "[$PERSONA] run_agent exited $?"
  mkdir -p "$RUN_DIR/results-$PERSONA"
  cp -R "$W/results" "$RUN_DIR/results-$PERSONA/" 2>/dev/null || true
  rm -f "$W/login.md"
  adb emu kill >/dev/null 2>&1 || kill "$EMU" 2>/dev/null || true
  echo "[$PERSONA] done: $(tail -1 "$LOG")"
  exit 0
fi

# --- the run ------------------------------------------------------------------------------
. "$ROOT/scripts/butler_features.sh"
TARGET=${1:?usage: local_run.sh <feature|persona,persona...> [model] [parallel]}
export MODEL=${2:-sonnet}; PARALLEL=${3:-3}
export APK=${APK:-$ROOT/../madarX/madarx-concierge/apps/mobile/build/app/outputs/flutter-apk/app-debug.apk}
export ACCOUNTS=${ACCOUNTS:-$HOME/.mobile-agent-testers/butler-qa-accounts.json}
if P=$(personas_for "$TARGET"); then export BRIEF="briefs/butler/$TARGET.md"
else P=$TARGET; export BRIEF=${BRIEF:-briefs/butler/roles-tour.md}; fi
[ -f "$APK" ] || { echo "No APK at $APK. Build it: cd apps/mobile && flutter build apk --debug --target-platform android-arm64 --dart-define=API_BASE_URL=https://butler.madarx.io --dart-define=VAULT_LOCK=false"; exit 1; }
[ -f "$ACCOUNTS" ] || { echo "No test logins at $ACCOUNTS"; exit 1; }
[ -d "$ANDROID_HOME/system-images/android-35/google_apis/arm64-v8a" ] || { echo "Missing emulator image: sdkmanager \"$IMAGE\""; exit 1; }
command -v claude >/dev/null || { echo "Claude Code is not on PATH"; exit 1; }

RUN_DIR="$ROOT/runs/local-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$RUN_DIR"
echo "Brief $BRIEF, model $MODEL, $PARALLEL phone(s) at a time. Results: $RUN_DIR"
i=0; for p in $(echo "$P" | tr ',' ' '); do echo "$i:$p"; i=$((i + 1)); done |
  xargs -P "$PARALLEL" -I{} bash "$0" --worker {} "$RUN_DIR"
rm -rf "$RUN_DIR/work"
python3 "$ROOT/scripts/summarize.py" "$RUN_DIR" > "$RUN_DIR/SUMMARY.md" && echo "Summary: $RUN_DIR/SUMMARY.md"
echo "Map of the screens: python3 scripts/dashboard.py $RUN_DIR"
