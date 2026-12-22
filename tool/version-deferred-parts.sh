#!/usr/bin/env bash
# Gives the on-demand parts of the web build (main.dart.js_N.part.js: admin
# console, donations, ...) the same version as main.<v>.dart.js.
#
# Without this, a tab opened before a deploy asks for main.dart.js_N.part.js,
# gets the part of the NEW build and fails ("Chưa tải được"); a browser can also
# reuse a cached old part with the new main file. With versioned names an old
# tab gets a 404 instead, which the app answers by reloading once.
#
# Usage: tool/version-deferred-parts.sh build/web <version>
set -euo pipefail
dir="$1"
v="$2"
main="$dir/main.$v.dart.js"
test -f "$main"
if ! grep -q 'main\.dart\.js_[0-9][0-9]*\.part\.js' "$main"; then
  echo "::warning::No deferred part names found in $main; parts keep their names."
  exit 0
fi
sed -i "s/main\.dart\.js_\([0-9][0-9]*\)\.part\.js/main.$v.dart.js_\1.part.js/g" "$main"
for f in "$dir"/main.dart.js_*.part.js "$dir"/main.dart.js_*.part.js.map; do
  [ -e "$f" ] || continue
  base="$(basename "$f")"
  mv "$f" "$dir/${base/main.dart.js_/main.$v.dart.js_}"
done
if grep -q 'main\.dart\.js_[0-9][0-9]*\.part\.js' "$main"; then
  echo "::error::Unversioned part names remain in $main"; exit 1
fi
echo "Deferred parts versioned as main.$v.dart.js_N.part.js"
