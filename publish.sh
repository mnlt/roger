#!/bin/bash
# The version just released, out: the page's download, and what every Roger looks at for new versions. ./publish.sh (prepares) · ./publish.sh go (and uploads)
set -e; cd "$(dirname "$0")"
V=$(grep -o 'MARKETING_VERSION: "[^"]*"' project.yml | cut -d'"' -f2); B=$(grep -o 'CURRENT_PROJECT_VERSION: "[^"]*"' project.yml | cut -d'"' -f2); DMG="build/dist/Roger $V.dmg"
[ -f "$DMG" ] || { echo "no $DMG: ./release.sh first"; exit 1; }
spctl -a -t open --context context:primary-signature "$DMG"
SIGN=$(find build/dd-dist ~/Library/Developer/Xcode/DerivedData -name sign_update -path '*artifacts/sparkle/Sparkle/bin/*' | head -1)
ED=$("$SIGN" --account roger "$DMG")   # sparkle:edSignature="…" length="…"
rm -f web/Roger-*.dmg; cp "$DMG" "web/Roger-$V.dmg"; cp "$DMG" web/Roger.dmg
cat > web/appcast.xml <<X
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><title>Roger</title><item>
  <title>$V</title><pubDate>$(LC_ALL=C date -R)</pubDate><sparkle:version>$B</sparkle:version><sparkle:shortVersionString>$V</sparkle:shortVersionString><sparkle:minimumSystemVersion>26.0</sparkle:minimumSystemVersion>
  <enclosure url="https://roger-mac.vercel.app/Roger-$V.dmg" type="application/octet-stream" $ED/>
</item></channel></rss>
X
xmllint --noout web/appcast.xml; echo "ready: $V ($B)"
[ "$1" = go ] || exit 0
cd web; vercel deploy --prod --yes
for f in "Roger-$V.dmg" appcast.xml; do curl -sfL "https://roger-mac.vercel.app/$f" | cmp - "$f" && echo "$f: up, the same"; done
