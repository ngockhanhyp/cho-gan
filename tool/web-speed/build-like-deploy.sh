#!/usr/bin/env bash
# Builds the web app the way the deploy builds /test/, into a folder to serve locally.
# Usage: tool/web-speed/build-like-deploy.sh <source-dir> <out-dir> <site-url> <thumb-cache>
set -euo pipefail
src="$1"; out="$2"; site="$3"; cache="$4"
cd "$src"
flutter pub get >/dev/null
flutter build web --release --base-href /test/
rm -f build/web/CNAME build/web/sitemap.xml
sed -i '/<head>/a\  <meta name="robots" content="noindex, nofollow">' build/web/index.html
sha="$(git rev-parse --short=8 HEAD)"
mv build/web/main.dart.js "build/web/main.$sha.dart.js"
sed -i "s/main\.dart\.js/main.$sha.dart.js/g" build/web/flutter_bootstrap.js
sed -i "s/flutter_bootstrap\.js/flutter_bootstrap.js?v=$sha/" build/web/index.html
node tool/seo/build-seo-pages.mjs --out build/web --site "$site" --noindex --thumb-cache "$cache"
rm -rf "$out"
cp -R build/web "$out"
echo "Built $(git rev-parse --short HEAD) into $out"
ls -la "$out"/*.js | awk '{print $5, $9}'
