#!/bin/bash
# ./check.sh            Builds what changed, then runs every check, three at a time.
# ./check.sh rift menu  Only the checks with one of these words in their name.
# It prints one line for each. What a check said is in build/Quick/logs.
set -u
cd "$(dirname "$0")"
./build.sh --quick || exit 1
export app="$PWD/build/Quick/Cabin Studio 2.17.app/Contents/MacOS/CabinStudio" logs="$PWD/build/Quick/logs"
mkdir -p "$logs"
# The longest first, so that the last ones end together.
checks="--screens --clips-ui
--paint-check
--passage-check
--edit-check
--bench --even --project nothing
--staged-check exhibit
--staged-check glade
--staged-check carapace
--staged-check contraption
--staged-check heliograph
--screens --menu-ui
--bench --cancel
--bench --faults
--bench --parallel --project nothing
--fx-check
--rift-check
--masque-check
--chroma-check
--words-check
--screens --direct-ui
--screens --words-ui
--screens --model-ui
--screens --quantize-ui
--screens --rack-ui
--screens --home-ui
--screens --clones-ui
--test
--clone-check
--mute-check
--direct-check"
# These need the time they expect, so nothing else runs next to them.
alone="--screens --record-ui
--latency --photo"
wanted() {
  if [[ $# == 0 ]]; then cat; else grep -E "$(IFS='|'; echo "$*")"; fi
}
check() {
  name=${*//--/}; log="$logs/${name// /-}.txt"; from=$SECONDS
  "$app" "$@" > "$log" 2>&1; code=$?
  if [[ $code == 0 ]]; then echo "passed  $((SECONDS-from)) s  $name"
  else echo "FAILED  $((SECONDS-from)) s  $name: $(grep -v 'Persist\|IMK\|TSM' "$log" | tail -1)"; return 1; fi
}
export -f check
fail=0
wanted "$@" <<< "$checks" | xargs -P 3 -I {} bash -c 'check {}' || fail=1
wanted "$@" <<< "$alone" | xargs -P 1 -I {} bash -c 'check {}' || fail=1
if [[ $fail == 0 ]]; then echo "All passed in $SECONDS s"; else echo "Something failed. See $logs"; fi
exit $fail
