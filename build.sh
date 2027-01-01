#!/bin/zsh
# Builds build/Notchlux.app and runs its checks.
#   --install  also copies it to your Applications folder
#   --fast     quick build for testing, with the made-up content used for the README pictures
#   --zip      also makes build/Notchlux.zip, signed without anyone's name, for a release
set -e
cd "$(dirname "$0")"
VERSION=1.0.0
APP="build/Notchlux.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/icon.iconset
MODE=(-O -whole-module-optimization -num-threads 8); [[ " $* " == *" --fast "* ]] && MODE=(-D TESTING -Onone -whole-module-optimization -num-threads 8)
( [ -f build/icon.icns ] || { swift scripts/icon.swift build/icon.iconset && iconutil -c icns build/icon.iconset -o build/icon.icns; } ) & ICON=$!
swiftc $MODE -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 -file-prefix-map "$PWD=." Sources/*.swift -o "$APP/Contents/MacOS/Notchlux"
wait $ICON
cp build/icon.icns Resources/* "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.sri-kkay.notchlux</string>
<key>CFBundleName</key><string>Notchlux</string>
<key>CFBundleExecutable</key><string>Notchlux</string>
<key>CFBundleIconFile</key><string>icon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>io.github.sri-kkay.notchlux</string><key>CFBundleURLSchemes</key><array><string>notchlux</string></array></dict></array>
<key>NSAppleEventsUsageDescription</key><string>Shows and controls your music, and closes distracting websites while you focus.</string>
<key>NSMicrophoneUsageDescription</key><string>Turns what you say into a note while you hold the notch. No audio is saved.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Turns what you say into a note, on this Mac.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Shows your next events in the calendar widget.</string>
<key>NSDocumentsFolderUsageDescription</key><string>Shows previews of files you put on the shelf.</string>
<key>NSDesktopFolderUsageDescription</key><string>Shows previews of files you put on the shelf.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Shows previews of files you put on the shelf.</string>
</dict></plist>
P
# Your own Apple Development identity keeps permissions across rebuilds. It carries your email, so a shared zip never uses it.
ID=-; [[ " $* " == *" --zip "* ]] || ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
codesign --force --sign "${ID:--}" "$APP"
"$APP/Contents/MacOS/Notchlux" --check
if [[ " $* " == *" --zip "* ]]; then rm -f build/Notchlux.zip; ditto -c -k --norsrc --keepParent "$APP" build/Notchlux.zip; shasum -a 256 build/Notchlux.zip; fi
if [[ " $* " == *" --install "* ]]; then ditto "$APP" /Applications/Notchlux.app; echo "Installed in Applications. Open it from there."; fi
