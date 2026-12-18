#!/bin/sh
# Builds "Claude Dictionary.app" (and a zip to share) into mac/build/.
#   ./build.sh           build only
#   ./build.sh install   build, copy to /Applications, and launch
set -eu
cd "$(dirname "$0")"

swift build -c release
APP="build/Claude Dictionary.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/ClaudeDictionary "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
codesign --force --sign - "$APP"   # ad-hoc signature: fine for your own Mac
rm -f build/ClaudeDictionary.zip
(cd build && ditto -c -k --keepParent "Claude Dictionary.app" ClaudeDictionary.zip)
echo "Built $APP and build/ClaudeDictionary.zip"

if [ "${1:-}" = "install" ]; then
  pkill -x ClaudeDictionary 2>/dev/null || true
  rm -rf "/Applications/Claude Dictionary.app"
  cp -R "$APP" /Applications/
  /System/Library/CoreServices/pbs -update   # refresh the Services menu
  open "/Applications/Claude Dictionary.app"
  echo "Installed to /Applications and launched. Look for the book icon in the menu bar."
fi
