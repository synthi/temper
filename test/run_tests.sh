#!/usr/bin/env bash
# temper test runner (desktop, not norns hardware)
#
#   test/run_tests.sh [path/to/norns-git-checkout]
#
# 1. lib/dsp.lua unit tests                     (needs: lua)
# 2. script harness on the real norns params code of every core in NORNS_REFS (default:
#    v2.9.4 stable and origin/main, i.e. master 3.x; needs the norns checkout argument)
# 3. fx mod: lib/mod.lua + the mods page against the fx frameworks (needs: the norns
#    checkout, and fx mod checkouts: FX_RACK (vehka/fx v2, default ../fx-vehka-v2) and/or
#    FX_V1 (sonocircuit fork of sixolet/fx, default ../fx); missing ones are skipped)
# 4. engine compile + render + behaviour checks  (needs: sclang, scsynth, jackd, python3)
# 5. fx unit: mapping parity with lib/dsp.lua, NRT render + checks, inside the rack and v1;
#    in the rack also live (the wet-mode node's start, swap, pause and free)
#
# The SC tests boot scsynth on a JACK "dummy" driver (started here if no JACK
# server is running) and talk to it over TCP: some sandboxes drop large UDP
# packets, which silently loses SynthDefs. The fx unit's renders are NRT.
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
NORNS=${1:-}
FX_RACK=${FX_RACK:-$HERE/../fx-vehka-v2}
FX_V1=${FX_V1:-$HERE/../fx}
if [ -d "$FX_RACK" ]; then FX_RACK=$(cd "$FX_RACK" && pwd); fi
if [ -d "$FX_V1" ]; then FX_V1=$(cd "$FX_V1" && pwd); fi
WORK=$(mktemp -d)
JACK_PID=
cleanup() { if [ -n "$JACK_PID" ]; then kill "$JACK_PID" 2>/dev/null || true; fi; rm -rf "$WORK"; }
trap cleanup EXIT

echo "== dsp unit tests"
lua "$HERE/test/test_dsp.lua" "$HERE"

if [ -n "$NORNS" ]; then
  # every core the script must run on: stable and master (3.x); NORNS_REFS overrides
  for ref in ${NORNS_REFS:-v2.9.4 origin/main}; do
    if ! git -C "$NORNS" rev-parse -q --verify "$ref^{commit}" >/dev/null; then
      echo "== norns $ref: not in $NORNS (git fetch there?), skipped"
      continue
    fi
    core="$WORK/norns-${ref//\//-}"
    mkdir -p "$core"
    git -C "$NORNS" archive "$ref" lua | tar -x -C "$core"
    echo "== script harness (norns $ref core)"
    lua "$HERE/test/harness.lua" "$core" "$HERE"
    for kind in rack v1; do
      if [ "$kind" = rack ]; then fx="$FX_RACK"; want=lib/core.lua; else fx="$FX_V1"; want=lib/fx.lua; fi
      if [ -f "$fx/$want" ]; then
        echo "== fx mod ($kind, norns $ref): lib/mod.lua + mods page against $fx"
        lua "$HERE/test/mod_harness.lua" "$core" "$HERE" "$fx" "$kind" | grep -v "^pset\|clobber"
      else
        echo "== fx mod ($kind): no checkout at $fx, skipped"
      fi
    done
  done
else
  echo "== script harness skipped (pass a norns checkout to run it)"
fi

if ! command -v sclang >/dev/null; then
  echo "== engine tests skipped (sclang not installed)"
  exit 0
fi

echo "== engine compile"
mkdir -p "$WORK/classes"
cp "$HERE/lib/Engine_Temper.sc" "$HERE/lib/FxTemper.sc" "$WORK/classes/"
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
echo "== looper clicks: seams over several passes, env gate jumps (NRT)"
for args in "1 1 0 4000 tape" "2 1 0 4000 stretch" "2 0.5 0 4000 stretch-half" "0 1 0 4000 env" \
    "0 1 1 600 env-gated-short" "0 1 1 4000 env-gated" "0 1 1 20000 env-gated-long"; do
  set -- $args
  timeout 60 sclang -l "$WORK/sclang_conf.yaml" "$HERE/test/sc/test_loop_clicks.scd" "$WORK" "$1" "$2" "$3" "$4" 2>&1 | grep -q "RENDER DONE" || { echo "loop click render failed"; exit 1; }
  python3 -I "$HERE/test/sc/loop_clicks.py" "$WORK/loop_clicks.wav" "$5"
done

echo "== fx unit: mapping parity with lib/dsp.lua"
timeout 60 sclang -l "$WORK/sclang_conf.yaml" "$HERE/test/sc/test_map.scd" "$WORK/map.txt" 2>&1 | grep -q "MAP DONE" || { echo "map dump failed"; exit 1; }
lua "$HERE/test/test_map.lua" "$HERE" "$WORK/map.txt"

echo "== fx unit: NRT render + checks"
out=$(timeout 120 sclang -l "$WORK/sclang_conf.yaml" "$HERE/test/sc/test_fx.scd" "$WORK" 2>&1 || true)
echo "$out" | grep -E "^(OK|FAIL) " || true
echo "$out" | grep -q "FX CHECKS PASSED" || { echo "$out" | grep -E "ERROR" | head; exit 1; }
python3 -I "$HERE/test/sc/fx_checks.py" "$WORK/fx.wav"

# the fx frameworks' classes compiled beside ours, as on a norns with the fx mod installed
fx_conf() { # $1 = name, $2.. = class files
  local name=$1; shift
  mkdir -p "$WORK/$name"
  cp "$@" "$WORK/$name/"
  printf 'includePaths:\n  - %s\n  - %s\nexcludePaths: []\npostInlineWarnings: false\n' "$WORK/classes" "$WORK/$name" > "$WORK/conf_$name.yaml"
}
if [ -f "$FX_RACK/lib/FxUnit.sc" ]; then
  echo "== fx unit in the vehka/fx rack: native unit, wrapped def, NRT render"
  fx_conf rack "$FX_RACK"/lib/*.sc
  out=$(timeout 120 sclang -l "$WORK/conf_rack.yaml" "$HERE/test/sc/test_fx_rack.scd" "$WORK" 2>&1 || true)
  echo "$out" | grep -E "^(OK|FAIL) " || true
  echo "$out" | grep -q "FX RACK CHECKS PASSED" || { echo "$out" | grep -E "ERROR" | head; exit 1; }
  python3 -I "$HERE/test/sc/rack_checks.py" "$WORK/fx_rack.wav"
  # the wet-mode node's lifecycle needs a real server (the JACK one started above)
  echo "== fx unit in the vehka/fx rack, live: the wet-mode node follows the unit"
  out=$(QT_QPA_PLATFORM=offscreen timeout 150 sclang -l "$WORK/conf_rack.yaml" "$HERE/test/sc/test_fx_rack_live.scd" 2>&1 || true)
  grep -E "^(OK|FAIL) " <<<"$out" || true
  grep -q "LIVE CHECKS PASSED" <<<"$out" || { grep -E "ERROR|LIVE" <<<"$out" | head; exit 1; }
else
  echo "== fx unit in the vehka/fx rack: no checkout at $FX_RACK, skipped"
fi
if [ -f "$FX_V1/lib/setup.sc" ]; then
  mkdir -p "$WORK/v1_original_src"
  git -C "$FX_V1" archive upstream/main lib 2>/dev/null | tar -x -C "$WORK/v1_original_src" --strip-components=1 || true
  for v in fork original; do
    if [ "$v" = original ]; then
      ls "$WORK/v1_original_src"/*.sc >/dev/null 2>&1 || { echo "== fx unit, v1 original: no upstream/main in $FX_V1, skipped"; continue; }
      fx_conf v1_original "$WORK/v1_original_src"/*.sc
    else
      fx_conf v1_fork "$FX_V1"/lib/*.sc
    fi
    echo "== fx unit, v1 framework ($v): registration, slots, /set"
    out=$(timeout 60 sclang -l "$WORK/conf_v1_$v.yaml" "$HERE/test/sc/test_fx_v1.scd" "$v" 2>&1 || true)
    echo "$out" | grep -E "^(OK|FAIL) " || true
    echo "$out" | grep -q "FX V1 CHECKS PASSED" || { echo "$out" | grep -E "ERROR" | head; exit 1; }
  done
else
  echo "== fx unit, v1 framework: no checkout at $FX_V1, skipped"
fi
echo "== all tests passed"
