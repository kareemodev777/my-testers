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
  set +e   # one failed adb call (a phone briefly offline) must not end this persona's run
  IDX=${2%%:*}; PERSONA=${2#*:}; RUN_DIR=$3
  PORT=$((5560 + 2 * IDX)); export ANDROID_SERIAL="emulator-$PORT"
  # The agent's working copy lives outside this git repo: inside it, the agent can take the
  # repo's root for its own and look for its brief there
  W="${TMPDIR:-/tmp}/mat-work/$(basename "$RUN_DIR")/$PERSONA"; LOG="$RUN_DIR/$PERSONA.log"
  rm -rf "$W"; echo "$W" > "$RUN_DIR/$PERSONA.workdir"   # for scripts/live.py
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
  fi
  # 4 GB of user data is plenty for one app (the default 12 GB does not fit a full disk), 4 GB of RAM
  CFG="$HOME/.android/avd/$AVD.avd/config.ini"
  for kv in disk.dataPartition.size=4G hw.ramSize=4096 hw.keyboard=no; do
    grep -v "^${kv%%=*}[ =]" "$CFG" > "$CFG.tmp"; echo "$kv" >> "$CFG.tmp"; mv "$CFG.tmp" "$CFG"
  done
  # A phone left over on this port (its run ended, the emulator did not) would clash with this one
  for old in $(pgrep -f "qemu-system.*-port $PORT( |$)"); do kill "$old" 2>/dev/null; sleep 3; kill -9 "$old" 2>/dev/null; done
  echo "[$PERSONA] starting the emulator ($PROFILE, port $PORT)"
  emulator -avd "$AVD" -port "$PORT" -no-snapshot -wipe-data -no-boot-anim -noaudio -gpu host >"$RUN_DIR/$PERSONA.emulator.log" 2>&1 &
  EMU=$!
  # The emulator can die before it shows up in adb (no disk space, no memory): never wait forever
  for _ in $(seq 1 90); do
    adb get-state >/dev/null 2>&1 && break
    kill -0 "$EMU" 2>/dev/null || { echo "[$PERSONA] the emulator stopped: $(grep -m1 -E 'FATAL|ERROR' "$RUN_DIR/$PERSONA.emulator.log" | cut -c1-200)"; exit 0; }
    sleep 2
  done
  adb wait-for-device
  # A new emulator's first boot takes minutes: wait for the package and settings services too,
  # and never hand the agent a phone that is not up
  READY=""
  for _ in $(seq 1 300); do
    adb get-state 2>/dev/null | grep -q device || adb reconnect offline >/dev/null 2>&1
    if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] &&
       adb shell pm path android 2>/dev/null | grep -q package: &&
       adb shell settings get global device_name >/dev/null 2>&1; then READY=1; break; fi
    sleep 2
  done
  [ -n "$READY" ] || { echo "[$PERSONA] the emulator did not finish booting in 10 minutes: skipped"; adb emu kill >/dev/null 2>&1; exit 0; }
  # The persona's language, with a full reboot: run_agent.sh then sees it set and skips its
  # restart in place, which leaves these emulators' package manager half up
  if [ "$(adb shell getprop persist.sys.locale | tr -d '\r')" != "$LOCALE" ]; then
    adb root >/dev/null 2>&1; sleep 3; adb wait-for-device
    adb shell setprop persist.sys.locale "$LOCALE"; adb reboot; sleep 5; adb wait-for-device
    READY=""
    for _ in $(seq 1 150); do
      if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ] &&
         adb shell pm path android 2>/dev/null | grep -q package:; then READY=1; break; fi
      sleep 2
    done
    [ -n "$READY" ] || { echo "[$PERSONA] the emulator did not come back after setting the language: skipped"; adb emu kill >/dev/null 2>&1; exit 0; }
  fi
  sleep 15   # the launcher and the input services settle after boot_completed
  # Screen on, unlocked, and kept on: a reboot leaves it off, and the agent's first screenshot is black
  adb shell input keyevent KEYCODE_WAKEUP; adb shell wm dismiss-keyguard >/dev/null 2>&1
  adb shell svc power stayon true; adb shell settings put system screen_off_timeout 2147483647
  adb shell settings put secure lockscreen.disabled 1 >/dev/null 2>&1 || true
  # Several emulators run at once: the agent's adb only knows its own phone (ANDROID_SERIAL
  # targets it; `adb devices` would list the others and make it doubt which one is its own)
  mkdir -p "$W/.adb-one"
  cat > "$W/.adb-one/adb" <<EOF
#!/bin/sh
if [ "\$1" = devices ]; then printf 'List of devices attached\n%s\tdevice\n\n' "$ANDROID_SERIAL"; exit 0; fi
exec "$ANDROID_HOME/platform-tools/adb" "\$@"
EOF
  chmod +x "$W/.adb-one/adb"
  for s in window_animation_scale transition_animation_scale animator_duration_scale; do adb shell settings put global $s 0; done
  echo "[$PERSONA] agent running (log: $LOG)"
  ( cd "$W" && PATH="$W/.adb-one:$PATH" PERSONA="$PERSONA" APP_ID=io.madarx.concierge BRIEF="$BRIEF" MODEL="$MODEL" \
      BLOCK_HOSTS="" RECORD_VIDEO=false MAP=none TESTER_ACCOUNTS="$(cat "$ACCOUNTS")" \
      CLAUDE_EXTRA_ARGS="--setting-sources project --strict-mcp-config" \
      bash scripts/android/run_agent.sh ) >"$LOG" 2>&1 || echo "[$PERSONA] run_agent exited $?"
  mkdir -p "$RUN_DIR/results-$PERSONA"
  cp -R "$W/results" "$RUN_DIR/results-$PERSONA/" 2>/dev/null || true
  rm -f "$W/login.md"
  adb emu kill >/dev/null 2>&1; sleep 5
  for pid in $(pgrep -f "qemu-system.*-port $PORT( |$)") $EMU; do kill "$pid" 2>/dev/null; done
  sleep 2; for pid in $(pgrep -f "qemu-system.*-port $PORT( |$)"); do kill -9 "$pid" 2>/dev/null; done
  echo "[$PERSONA] done: $(tail -1 "$LOG")"
  exit 0
fi

# --- the run ------------------------------------------------------------------------------
. "$ROOT/scripts/butler_features.sh"
TARGET=${1:?usage: local_run.sh <feature|all|persona,persona...> [model] [parallel]}
if [ "$TARGET" = all ]; then   # every feature brief, one after the other (about 44 phones)
  for f in $BUTLER_FEATURES; do bash "$0" "$f" "${2:-sonnet}" "${3:-2}" || echo "$f: failed, going on"; done
  exit 0
fi
export MODEL=${2:-sonnet}; PARALLEL=${3:-3}
export APK=${APK:-$ROOT/../madarX/madarx-concierge/apps/mobile/build/app/outputs/flutter-apk/app-debug.apk}
export ACCOUNTS=${ACCOUNTS:-$HOME/.mobile-agent-testers/butler-qa-accounts.json}
if P=$(personas_for "$TARGET"); then export BRIEF="briefs/butler/$TARGET.md"
else P=$TARGET; export BRIEF=${BRIEF:-briefs/butler/roles-tour.md}; fi
[ -f "$APK" ] || { echo "No APK at $APK. Build it: cd apps/mobile && flutter build apk --debug --target-platform android-arm64 --dart-define=API_BASE_URL=https://butler.madarx.io --dart-define=VAULT_LOCK=false"; exit 1; }
[ -f "$ACCOUNTS" ] || { echo "No test logins at $ACCOUNTS"; exit 1; }
[ -d "$ANDROID_HOME/system-images/android-35/google_apis/arm64-v8a" ] || { echo "Missing emulator image: sdkmanager \"$IMAGE\""; exit 1; }
command -v claude >/dev/null || { echo "Claude Code is not on PATH"; exit 1; }
# Each phone needs about 5 GB of disk while it runs (4 GB of data and the app): run fewer at once when space is short
FREE_GB=$(df -g "$HOME/.android" 2>/dev/null | awk 'NR==2 {print $4}')
if [ -n "$FREE_GB" ]; then
  FIT=$(( (FREE_GB - 3) / 5 ))
  [ "$FIT" -ge 1 ] || { echo "Only ${FREE_GB} GB free on disk: an emulator needs about 5 GB. Free some space first."; exit 1; }
  [ "$PARALLEL" -le "$FIT" ] || { echo "Only ${FREE_GB} GB free on disk: $FIT phone(s) at a time instead of $PARALLEL"; PARALLEL=$FIT; }
fi

RUN_DIR="$ROOT/runs/local-$(date +%Y%m%d-%H%M%S)"; mkdir -p "$RUN_DIR"
echo "$BRIEF" > "$RUN_DIR/brief.txt"   # for scripts/live.py
echo "Brief $BRIEF, model $MODEL, $PARALLEL phone(s) at a time. Results: $RUN_DIR"
i=0; for p in $(echo "$P" | tr ',' ' '); do echo "$i:$p"; i=$((i + 1)); done |
  xargs -P "$PARALLEL" -I{} bash "$0" --worker {} "$RUN_DIR" || true
# A persona that left no report (its phone dropped out, the model API failed) gets one more try, alone
for p in $(echo "$P" | tr ',' ' '); do
  [ -f "$RUN_DIR/results-$p/results/$p/findings.json" ] && continue
  echo "[$p] no report: one more try"
  # keep the failed attempt beside the retry, so why it stopped can still be read
  [ -d "$RUN_DIR/results-$p" ] && mv "$RUN_DIR/results-$p" "$RUN_DIR/failed-try-$p"
  W1=$(cat "$RUN_DIR/$p.workdir" 2>/dev/null); [ -n "$W1" ] && [ -d "$W1/results" ] && cp -R "$W1/results" "$RUN_DIR/failed-try-$p/" 2>/dev/null
  [ -f "$RUN_DIR/$p.log" ] && mv "$RUN_DIR/$p.log" "$RUN_DIR/failed-try-$p.log"
  bash "$0" --worker "10:$p" "$RUN_DIR"   # alone: port 5580, free once the others are done
done
rm -rf "${TMPDIR:-/tmp}/mat-work/$(basename "$RUN_DIR")"
python3 "$ROOT/scripts/summarize.py" "$RUN_DIR" > "$RUN_DIR/SUMMARY.md" && echo "Summary: $RUN_DIR/SUMMARY.md"
echo "Map of the screens: python3 scripts/dashboard.py $RUN_DIR"
