#!/usr/bin/env bash
# build_and_inject.sh — build the DLNA dylib, inject it into 大师兄影视, re-sign, repackage.
# Run on macOS with Xcode command-line tools + Theos (for the tweak) or a plain clang.
#
# Variables you MUST set before running:
#   IPA_IN      original IPA path
#   IPA_OUT     output IPA path
#   CERT_NAME   signing certificate identity (e.g. "Apple Development: Your Name (TEAMID)")
#   PROVISION   (optional) .mobileprovision for the app bundle id

set -euo pipefail

IPA_IN="${IPA_IN:-$HOME/Desktop/9.0.1.ipa}"
IPA_OUT="${IPA_OUT:-$HOME/Desktop/9.0.1-dlna.ipa}"
CERT_NAME="${CERT_NAME:-}"
WORK="${WORK:-$(pwd)/build}"
TARGET_BUNDLE="com.dsxys.app"

echo "==> [0/5] tools check"
for t in python3 unzip zip codesign insert_dylib ldid; do
  command -v "$t" >/dev/null 2>&1 || echo "WARN: $t not found (install as needed)"
done

mkdir -p "$WORK"
cd "$WORK"

echo "==> [1/5] patch Info.plist (LAN + ATS permissions)"
python3 ../patch_ipa.py "$IPA_IN" "${WORK}/patched.ipa"

echo "==> [2/5] build DLNA dylib"
if [ -f ../Makefile ]; then
  make -C .. clean >/dev/null 2>&1 || true
  make -C ..
  DYLIB="$(find ../.theos -name 'DLNACast.dylib' | head -1)"
else
  echo "Theos Makefile not found; build with clang manually:" >&2
  echo "  clang -dynamiclib -arch arm64 -isysroot \$(xcrun --sdk iphoneos --show-sdk-path) \\" >&2
  echo "    -fobjc-arc -framework Foundation -framework UIKit -framework AVFoundation \\" >&2
  echo "    Tweak.xm DLNADevice.m DLNAManager.m DLNAHTTPRelay.m DLNAPicker.m -o DLNACast.dylib" >&2
  exit 1
fi

echo "==> [3/5] extract patched IPA"
rm -rf extracted
mkdir extracted
cd extracted
unzip -q ../patched.ipa
APP="$(find Payload -maxdepth 1 -name '*.app' -type d | head -1)"
BIN="$APP/Runner"

echo "==> [4/5] inject dylib into $BIN"
cp "$BIN" "${BIN}.bak"
insert_dylib --strip-codesig --inplace @executable_path/Frameworks/DLNACast.dylib "$BIN"
mkdir -p "$APP/Frameworks"
cp "$DYLIB" "$APP/Frameworks/DLNACast.dylib"
chmod 644 "$APP/Frameworks/DLNACast.dylib"

echo "==> [5/5] sign + repackage"
if [ -n "$CERT_NAME" ]; then
  codesign -f -s "$CERT_NAME" "$APP/Frameworks/DLNACast.dylib"
  codesign -f -s "$CERT_NAME" "$APP"
else
  ldid -S "$APP/Frameworks/DLNACast.dylib"
  ldid -S "$APP"
fi

rm -f "$IPA_OUT"
zip -qry "$IPA_OUT" Payload
echo "DONE: $IPA_OUT"
echo "Install with Sideloadly / AltStore / Xcode, then trust the certificate on the device."
