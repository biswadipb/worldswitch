#!/bin/bash
# Builds a universal (Apple silicon + Intel) app into build/.
set -euo pipefail
cd "$(dirname "$0")"
APP="build/Worldswitch.app"; SRC="Core.swift Installer.swift Server.swift App.swift"
rm -rf build; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset
swiftc -O -wmo -parse-as-library -target arm64-apple-macosx14.0 $SRC -o build/arm & A=$!
swiftc -O -wmo -parse-as-library -target x86_64-apple-macosx14.0 $SRC -o build/intel & B=$!
(swiftc icon.swift -o build/icon && build/icon build/icon.iconset && iconutil -c icns build/icon.iconset -o "$APP/Contents/Resources/AppIcon.icns") & C=$!
wait $A; wait $B; wait $C
lipo -create build/arm build/intel -output "$APP/Contents/MacOS/Worldswitch"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Worldswitch</string>
<key>CFBundleIdentifier</key><string>app.worldswitch</string>
<key>CFBundleName</key><string>Worldswitch</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"; codesign --verify --strict "$APP"
# Shows the block without the tile macOS adds behind icons that aren't square.
swiftc set-icon.swift -o build/set-icon
build/set-icon "$APP/Contents/Resources/AppIcon.icns" "$APP"
lipo -archs "$APP/Contents/MacOS/Worldswitch"; echo "Built $APP"
