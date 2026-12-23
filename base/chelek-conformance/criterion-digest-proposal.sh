#!/bin/sh
# The release digest of the chelek.proposal/1 criterion
# (docs/chelek-proposal-v1.md s8.5): sha256 over the lines
# "<sha256 of file>  <name>\n" for the source files of proposal-py in this
# fixed order. Run from anywhere; python3 only.
# One guard, tooling: the digest this script prints is the one the law's
# naming section names (where it names one); a wrong tree prints nothing.
set -e
DIR="$(cd "$(dirname "$0")/proposal-py" && pwd)"
LAW="$(dirname "$0")/../docs/chelek-proposal-v1.md"
if [ ! -f "$LAW" ]; then
  echo "law text $LAW is not beside this script's tree" >&2
  exit 1
fi
LISTING=""
for f in chp.py chplaw.py chpcanon.py chphash.py; do
  H=$(python3 -c "import hashlib,sys; print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest())" "$DIR/$f")
  LISTING="$LISTING$H  $f
"
done
OUT=$(printf '%s' "$LISTING" | python3 -c "import hashlib,sys; print('0x'+hashlib.sha256(sys.stdin.buffer.read()).hexdigest())")
NAMED=$(sed -n '/^\*\*8.5 /,/^---/p' "$LAW" | grep -oE '0x[0-9a-f]{64}' | head -1)
if [ -n "$NAMED" ] && [ "$NAMED" != "$OUT" ]; then
  echo "computed $OUT is not the digest $LAW s8.5 names ($NAMED)" >&2
  exit 1
fi
echo "$OUT"
