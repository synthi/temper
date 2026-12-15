#!/usr/bin/env bash
# temper test runner (desktop, not norns hardware)
#
#   test/run_tests.sh [path/to/norns-git-checkout]
#
# 1. lib/dsp.lua unit tests                     (needs: lua)
# 2. script harness on real norns v2.9.4 params  (needs: the norns checkout argument)
# 3. engine compile + render + behaviour checks  (needs: sclang, scsynth, jackd, python3)
#
# The SC tests boot scsynth on a JACK "dummy" driver (started here if no JACK
# server is running) and talk to it over TCP: some sandboxes drop large UDP
# packets, which silently loses SynthDefs.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
NORNS=${1:-}
WORK=$(mktemp -d)
JACK_PID=
cleanup() { if [ -n "$JACK_PID" ]; then kill "$JACK_PID" 2>/dev/null || true; fi; rm -rf "$WORK"; }
trap cleanup EXIT

echo "== dsp unit tests"
lua "$HERE/test/test_dsp.lua" "$HERE"

if [ -n "$NORNS" ]; then
  echo "== script harness (norns v2.9.4 core)"
  mkdir -p "$WORK/norns"
  git -C "$NORNS" archive v2.9.4 lua | tar -x -C "$WORK/norns"
  lua "$HERE/test/harness.lua" "$WORK/norns" "$HERE"
else
  echo "== script harness skipped (pass a norns checkout to run it)"
fi

if ! command -v sclang >/dev/null; then
  echo "== engine tests skipped (sclang not installed)"
  exit 0
fi

echo "== engine compile"
mkdir -p "$WORK/classes"
cp "$HERE/lib/Engine_Temper.sc" "$WORK/classes/"
# the stub ships as .sc.txt: norns compiles every .sc under dust/, and a second
# CroneEngine class there breaks SuperCollider startup for all engines
cp "$HERE/test/sc/CroneEngineStub.sc.txt" "$WORK/classes/CroneEngineStub.sc"
printf 'includePaths:\n  - %s\nexcludePaths: []\npostInlineWarnings: true\n' "$WORK/classes" > "$WORK/sclang_conf.yaml"
export QT_QPA_PLATFORM=offscreen
echo '"COMPILED OK".postln; 0.exit;' > "$WORK/compile.scd"
out=$(timeout 120 sclang -l "$WORK/sclang_conf.yaml" "$WORK/compile.scd" 2>&1)
echo "$out" | grep -iE "^(ERROR|WARNING)" && { echo "compile problems"; exit 1; }
echo "$out" | grep -q "COMPILED OK" || { echo "$out" | tail -20; exit 1; }
echo "compiled"

if ! jack_lsp >/dev/null 2>&1; then
  jackd --no-realtime -d dummy -r 48000 -p 512 >"$WORK/jack.log" 2>&1 &
  JACK_PID=$!
  sleep 2
fi

python3 -I - "$WORK/tone.wav" <<'PY'
import wave, struct, math, sys
fr = 48000
w = wave.open(sys.argv[1], 'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(fr)
w.writeframes(b''.join(struct.pack('<h', int(8000 * math.sin(2 * math.pi * 330 * i / fr) * (1 - (i % 24000) / 24000))) for i in range(fr * 2)))
w.close()
PY

echo "== engine performance render"
log=$(timeout 150 sclang -l "$WORK/sclang_conf.yaml" "$HERE/test/sc/test_engine.scd" "$WORK" 2>&1)
echo "$log" | grep -E "ERROR|FAILURE|not understood" && { echo "server/lang errors"; exit 1; }
echo "$log" | grep -E "^T (polls|nodes after free)"
python3 -I "$HERE/test/sc/analyze.py" "$WORK/out.wav"

echo "== engine behaviour checks"
timeout 150 sclang -l "$WORK/sclang_conf.yaml" "$HERE/test/sc/test_behaviour.scd" "$WORK" 2>&1 | grep -E "^M " > "$WORK/marks.txt"
python3 -I "$HERE/test/sc/behaviour_checks.py" "$WORK/beh.wav" "$WORK/marks.txt"
echo "== all tests passed"
