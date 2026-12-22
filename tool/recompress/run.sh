#!/usr/bin/env bash
# One-off (22/12/2026): shrink old oversized listing photos to the 1600px pipeline size.
# Photos are read from the public production URLs, recompressed here, and handed to the
# temporary Edge Function passy-recompress-images, which backs up the original and
# stores the new file at the same path. Remove this folder and its workflow afterwards.
set -euo pipefail
PHASE="$(cat tool/recompress/phase)"
SRC=https://yfqvfkmbvaaujheiivuz.supabase.co/storage/v1/object/public/listing-images
if [ "$PHASE" = staging ]; then
  HOST=https://efhxwiqbbmtctwjzunpw.supabase.co; LIST=tool/recompress/test.txt
else
  HOST=https://yfqvfkmbvaaujheiivuz.supabase.co; LIST=tool/recompress/list.txt
fi
FN="$HOST/functions/v1/passy-recompress-images"
CHECK="$HOST/storage/v1/object/public/listing-images"
mkdir -p work
written=0; before_total=0; after_total=0; failed=0
while read -r p; do
  [ -z "$p" ] && continue
  f="work/$(echo "$p" | tr / _)"
  curl -sf "$SRC/$p" -o "$f.orig"
  convert "$f.orig" -auto-orient -resize '1600x1600>' -strip -sampling-factor 4:2:0 -interlace JPEG -quality 80 "jpg:$f.new"
  dims="$(identify -format '%wx%h' "$f.orig[0]") -> $(identify -format '%wx%h' "$f.new")"
  token="$(curl -sf -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=passy-recompress" | jq -r .value)"
  r="$(curl -s -X POST -H "x-gh-oidc: $token" -H "Content-Type: image/jpeg" --data-binary "@$f.new" "$FN?path=$p")"
  echo "$p | $dims | $r"
  if [ "$(echo "$r" | jq -r '.written // false')" = true ]; then
    live="$(curl -sf "$CHECK/$p?v=$(date +%s%N)" | wc -c)"
    want="$(stat -c %s "$f.new")"
    if [ "$live" = "$want" ]; then echo "   live OK ($live bytes)"; written=$((written+1)); before_total=$((before_total+$(echo "$r" | jq .before))); after_total=$((after_total+want)); else echo "   live MISMATCH live=$live want=$want"; failed=$((failed+1)); fi
  elif [ "$(echo "$r" | jq -r '.ok // false')" != true ]; then failed=$((failed+1)); fi
done < "$LIST"
echo "SUMMARY phase=$PHASE written=$written failed=$failed before=$before_total after=$after_total"
[ "$failed" = 0 ]
