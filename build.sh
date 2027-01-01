#!/bin/sh
# Builds build/Ridgeline.app
set -e
cd "$(dirname "$0")"
swift run RidgelineCheck
arch=${ARCH:-$(uname -m)}
swift build -c release --arch "$arch" --product Ridgeline
app=build/Ridgeline.app
version=$(cat VERSION)
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --arch "$arch" --show-bin-path)/Ridgeline" "$app/Contents/MacOS/"
cp Resources/* NOTES.md "$app/Contents/Resources/"
# The name and note of every setting, for the search in Settings
perl -ne '$p = $1 if /^private struct (\w+)/; while (/\b(?:Switch|Choice|Amount|Shade)\("([^"\\]+)", "\w+"(?:, "([^"\\]+)")?|\bLine\(name: "([^"\\]+)"(?:, note: "([^"\\]+)")?/g) { print "$p\t", $1 // $3, "\t", $2 // $4 // "", "\n" }' \
    Sources/Ridgeline/Settings.swift > "$app/Contents/Resources/settings.tsv"
if [ -x tools/ffmpeg ]; then # made by .ci/ffmpeg.sh; without it the converter leaves out MP3, WebP and most video
    mkdir "$app/Contents/Helpers" && cp tools/ffmpeg "$app/Contents/Helpers/" && cp tools/ffmpeg-license.txt "$app/Contents/Resources/"
fi
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Ridgeline</string>
<key>CFBundleExecutable</key><string>Ridgeline</string>
<key>CFBundleIdentifier</key><string>io.github.parkerhuynh.ridgeline</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<!-- macOS otherwise keeps hundreds of megabytes the pictures were opened in, in case they are needed again -->
<key>LSEnvironment</key><dict><key>MallocLargeCache</key><string>0</string></dict>
<key>NSAppleEventsUsageDescription</key><string>Ridgeline plays songs in Spotify or Music, sends the replies you type in Messages, reads the page you share and the name of the video playing in your browser, changes what opens at login and converts files with Pages, Numbers and Keynote and shows the photo you found in Photos, when you ask. It also swaps Finder windows for its own while that is on.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSCameraUsageDescription</key><string>Ridgeline shows you in the notch's mirror. Nothing is recorded, and the camera is only on while the mirror is open.</string>
<key>NSMicrophoneUsageDescription</key><string>Ridgeline listens after you press Control Option A or hold Control Option S or the voice typing key, while it answers so you can interrupt, or for Hey Vantage or captions of the room if you turn those on. Your voice stays on this Mac.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>Ridgeline turns what you say into text on this Mac. It is never sent to Apple.</string>
<key>NSDownloadsFolderUsageDescription</key><string>Ridgeline installs apps from the DMGs you download.</string>
<key>NSFileProviderDomainUsageDescription</key><string>Ridgeline shows your Dropbox and other cloud folders in its file windows.</string>
<key>NSDesktopFolderUsageDescription</key><string>Ridgeline lights up folders on your desktop when something new is inside, and puts what you send from your phone there.</string>
<key>NSAudioCaptureUsageDescription</key><string>Ridgeline turns single apps up or down, and writes live captions when you turn them on. It records nothing.</string>
<key>NSLocationUsageDescription</key><string>Ridgeline shows the weather where you are and when to leave for your next event. Open-Meteo gets it to about a kilometer, and Apple Maps when an event has an address.</string>
<key>NSLocationWhenInUseUsageDescription</key><string>Ridgeline shows the weather where you are and when to leave for your next event. Open-Meteo gets it to about a kilometer, and Apple Maps when an event has an address.</string>
<key>NSPhotoLibraryUsageDescription</key><string>Ridgeline finds photos by what is in them. They are looked at on this Mac and never changed.</string>
<key>NSRemindersFullAccessUsageDescription</key><string>Ridgeline adds a reminder to charge something when you press Remind me at night.</string>
<key>NSNetworkVolumesUsageDescription</key><string>Ridgeline shows what is on your network drives in its file windows.</string>
<key>NSLocalNetworkUsageDescription</key><string>Ridgeline finds network drives nearby when you connect to one, and lets your phone send things here if you turn that on.</string>
<key>NSBonjourServices</key><array><string>_smb._tcp</string><string>_afpovertcp._tcp</string></array>
<key>NSBluetoothAlwaysUsageDescription</key><string>Ridgeline turns Bluetooth on and off when you ask.</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSCalendarsFullAccessUsageDescription</key><string>Ridgeline puts today's events on the mountain ridge and lists what's due and says when to leave. Your calendar stays on this Mac, except that Apple Maps gets an event's address to time the trip.</string>
</dict></plist>
PLIST
# The same certificate every time lets macOS keep your permissions between versions. GitHub gets it from .ci/key.sh.
who=-
for name in "Ridgeline Signing" "NeonMouse Signing"; do
    if [ "$who" = - ] && security find-identity -p codesigning | grep -q "$name"; then who=$name; fi
done
[ -d "$app/Contents/Helpers" ] && codesign --force --sign "$who" "$app/Contents/Helpers/ffmpeg"
codesign --force --sign "$who" "$app"
echo "Built $app $version"
