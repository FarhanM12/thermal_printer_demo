#!/usr/bin/env bash
set -e
LOCK="pubspec.lock"
PUB="$HOME/.pub-cache/hosted/pub.dev"

if [ ! -f "$LOCK" ]; then
  echo "ERROR: pubspec.lock not found here. Run this from your project root (where pubspec.lock is)."
  exit 1
fi

echo "Reading packages from $LOCK..."
pkgs=$(awk '/^packages:/{flag=1;next} flag && /^  [^ ]+:/ {gsub(":","",$1); print $1} flag && /^$/{exit}' "$LOCK")

if [ -z "$pkgs" ]; then
  echo "No packages found in pubspec.lock (unexpected). Aborting."
  exit 1
fi

echo "Packages found:"
echo "$pkgs" | sed 's/^/  - /'

patched=0
skipped=0

for pkg in $pkgs; do
  matches=$(ls -d "$PUB"/"$pkg"-* 2>/dev/null || true)
  if [ -z "$matches" ]; then
    echo "[skip] $pkg -> not present in pub cache"
    ((skipped++))
    continue
  fi

  chosen=$(echo "$matches" | head -n1)

  BG="$chosen/android/build.gradle"
  MAN="$chosen/android/src/main/AndroidManifest.xml"

  if [ ! -f "$BG" ]; then
    echo "[skip] $pkg -> no android/build.gradle at $chosen"
    ((skipped++))
    continue
  fi

  if grep -q "^[[:space:]]*namespace[[:space:]]" "$BG"; then
    echo "[ok]   $pkg -> namespace already present"
    continue
  fi

  ns=""
  if [ -f "$MAN" ]; then
    ns=$(grep -oP 'package="[^"]+"' "$MAN" 2>/dev/null | head -n1 | cut -d\" -f2 || true)
  fi
  if [ -z "$ns" ]; then
    base=$(basename "$chosen")
    ns="dev.pub.$(echo "$base" | tr '[:upper:]' '[:lower:]' | tr -c '[:alnum:]' '_')"
  fi

  echo "[patch] $pkg -> inserting namespace '$ns' into $BG"
  cp "$BG" "${BG}.bak_namespace_$(date +%s)"
  perl -0777 -pe "s/android\\s*\\{\\s*/android {\\n    namespace '$ns'\\n/s" -i "$BG"
  ((patched++))
done

echo
echo "Done. Patched: $patched  Skipped: $skipped"
echo "Now run: flutter clean && flutter pub get && flutter run"
