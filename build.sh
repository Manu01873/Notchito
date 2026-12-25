#!/bin/sh
# Builds dist/Notchito.app.
#   ./build.sh            build
#   ./build.sh install    build, copy to /Applications and open
#   UNIVERSAL=1 ./build.sh    for Apple silicon and Intel (needs Xcode)
set -eu
cd "$(dirname "$0")"

swift run NotchChecks

set -- "${1:-}" -c release --product Notchito
action=$1
shift
[ -z "${UNIVERSAL:-}" ] || set -- "$@" --arch arm64 --arch x86_64
swift build "$@"

app=dist/Notchito.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build "$@" --show-bin-path)/Notchito" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp -R Resources/AppIcon.icns Resources/en.lproj Resources/pt.lproj "$app/Contents/Resources/"
codesign --force --sign - "$app"
echo "Built $app"

if [ "$action" = install ]; then
    if pkill -x Notchito; then sleep 1; fi
    rm -rf /Applications/Notchito.app
    cp -R "$app" /Applications/
    open /Applications/Notchito.app
    echo "Installed in /Applications and opened."
fi
