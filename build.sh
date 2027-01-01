#!/bin/zsh
# Builds build/Trapdoor.app and runs its checks.
#   --install  also copies it to your Applications folder
#   --fast     quick build for testing, with the made-up content used for the README pictures
#   --zip      also makes build/Trapdoor.zip, signed without anyone's name, for a release
set -e
cd "$(dirname "$0")"
VERSION=1.3.0
APP="build/Trapdoor.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset
MODE=(-O -whole-module-optimization -num-threads 8); [[ " $* " == *" --fast "* ]] && MODE=(-D TESTING -Onone -whole-module-optimization -num-threads 8)
( [ -f build/icon.icns ] || { swift scripts/icon.swift build/icon.iconset && iconutil -c icns build/icon.iconset -o build/icon.icns; } ) & ICON=$!
swiftc $MODE -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 -file-prefix-map "$PWD=." Sources/*.swift -o "$APP/Contents/MacOS/Trapdoor"
wait $ICON
cp build/icon.icns Resources/* "$APP/Contents/Resources/"; cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.sri-kkay.trapdoor</string>
<key>CFBundleName</key><string>Trapdoor</string>
<key>CFBundleExecutable</key><string>Trapdoor</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHumanReadableCopyright</key><string>Copyright © 2026 sri-kkay. MIT License.</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>io.github.sri-kkay.trapdoor</string><key>CFBundleURLSchemes</key><array><string>trapdoor</string></array></dict></array>
<key>NSAppleEventsUsageDescription</key><string>Shows and controls your music, and closes distracting websites while you focus.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSMicrophoneUsageDescription</key><string>Turns what you say into a note while you hold the notch. No audio is saved.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Turns what you say into a note, on this Mac.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Shows your next events in the calendar widget.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Shows your Obsidian tasks, if you connect a vault, and previews of files you put on the shelf.</string>
<key>NSDesktopFolderUsageDescription</key><string>Shows your Obsidian tasks, if you connect a vault, and previews of files you put on the shelf.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Shows previews of files you put on the shelf.</string>
</dict></plist>
P
# Your own Apple Development identity keeps permissions across rebuilds. It carries your email, so a shared zip never uses it.
ID=-; [[ " $* " == *" --zip "* ]] || ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
"$APP/Contents/MacOS/Trapdoor" --check
if [[ " $* " == *" --zip "* ]]; then rm -f build/Trapdoor.zip; ditto -c -k --norsrc --keepParent "$APP" build/Trapdoor.zip; shasum -a 256 build/Trapdoor.zip; fi
if [[ " $* " == *" --install "* ]]; then ditto "$APP" /Applications/Trapdoor.app; echo "Installed in Applications. Open it from there."; fi
