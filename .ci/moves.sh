#!/bin/bash
# The things that move, filmed: the notch, the climber up close, the dock and the fireworks.
. .ci/setup.sh
cat > /tmp/frames.swift <<'C'
import AVFoundation
import AppKit
let a = CommandLine.arguments, film = AVAssetImageGenerator(asset: AVURLAsset(url: URL(fileURLWithPath: a[1]))), from = Double(a[3])!, step = Double(a[4])!, n = Int(a[5])!, part = a[6].split(separator: ",").map { Double($0)! }
film.requestedTimeToleranceBefore = .zero; film.requestedTimeToleranceAfter = .zero
var shots: [CGImage] = []
for i in 0..<n { if let shot = try? film.copyCGImage(at: CMTime(seconds: from + step * Double(i), preferredTimescale: 600), actualTime: nil) {
    let w = Double(shot.width), h = Double(shot.height); shots.append(shot.cropping(to: CGRect(x: part[0] * w, y: part[1] * h, width: part[2] * w, height: part[3] * h))!) } }
guard let one = shots.first else { print("no frames"); exit(1) }
let across = 4, W = 480, H = W * one.height / one.width, down = (shots.count + across - 1) / across
let page = CGContext(data: nil, width: W * across, height: H * down, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
page.interpolationQuality = .high
for (i, s) in shots.enumerated() { page.draw(s, in: CGRect(x: i % across * W, y: (down - 1 - i / across) * H, width: W, height: H)) }
try! NSBitmapImageRep(cgImage: page.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.7])!.write(to: URL(fileURLWithPath: a[2]))
C
swiftc /tmp/frames.swift -o /tmp/frames 2>&1 | grep error
press() { osascript -e "tell application \"System Events\" to key code $1 using {control down, option down}" 2>> "$log"; }
defaults write $id sky Night; defaults write $id snow Never; defaults write $id rain Never; mkdir -p ~/Desktop/Briefs
echo "reduce motion: $(defaults read com.apple.universalaccess reduceMotion 2>&1)" >> "$log"; defaults write com.apple.universalaccess reduceMotion -bool false 2>> "$log"; echo "now $(defaults read com.apple.universalaccess reduceMotion 2>&1)" >> "$log"
pkill -x TextEdit; pkill -x "System Settings"; pkill -x Calculator; sleep 1; /tmp/click move 0 -600
start; shot top; (sleep 1.5; press 45; sleep 2; press 45) & screencapture -x -v -V 6 /tmp/open.mov 2>> "$log"; wait %2 2>/dev/null
/tmp/frames /tmp/open.mov "$out/run-open.jpg" 1.4 0.07 28 0.2,0,0.6,0.45 >> "$log"; /tmp/frames /tmp/open.mov "$out/run-shut.jpg" 3.4 0.07 24 0.2,0,0.6,0.45 >> "$log"
eval $(osascript -e 'tell application "Finder" to get bounds of window of desktop' | awk -F', ' '{print "w="$3" h="$4}'); echo "screen $w $h" >> "$log"
/tmp/click left $((w / 2 - 70)) $((14 - h)); sleep 1.5; shot clock; /tmp/click left $((w / 2 - 70)) $((14 - h)); sleep 1; shot clock2
stop bar
start --show zoom & sleep 10.5; screencapture -x -v -V 14 /tmp/zoom.mov 2>> "$log"; pid=$(pgrep -n Ridgeline); /tmp/frames /tmp/zoom.mov "$out/run-zoom.jpg" 0 1.1 12 0,0,1,1 >> "$log"; shot zoomed; /tmp/click left $((470 * w / 1440 - w / 2)) $((620 * h / 900 - h)); sleep 0.8; shot greet; sleep 0.5; shot greet2
/tmp/click left 200 -$((h * 3 / 4)); sleep 3; shot back; stop zoom
defaults write $id appleDockBefore -dict autohide -bool false; start; sleep 3; shot dock; (for x in $(seq -300 20 300); do /tmp/click move $x -40; done) & sleep 4; top -l 2 -s 2 -pid $pid -stats cpu | tail -1 | sed 's/^/dock cpu while pointing: /' >> "$log"; wait %1 2>/dev/null; /tmp/click move 60 -40; sleep 1.5; shot dockpeak; echo "dock at $(osascript -e 'tell application "System Events" to get position of every window of process "Ridgeline"' 2>&1 | head -c 200)" >> "$log"; /tmp/click move -100 -40; sleep 0.5; /tmp/click drag $((w / 2 - 100)) $((h - 40)) $((w / 2 + 120)) $((h - 40)); sleep 1; shot dockdrag; defaults read $id dockOrder >> "$log" 2>&1; /tmp/click right 60 -40; sleep 1; shot dockmenu; osascript -e 'tell application "System Events" to key code 53'; stop dock; osascript -e 'quit app "Calculator"' -e 'quit app "TextEdit"' -e 'quit app "System Settings"'
start --season "New Year's Eve"; sleep 1; shot fireworks1; sleep 0.7; shot fireworks2; screencapture -x -v -V 8 /tmp/fw.mov; /tmp/frames /tmp/fw.mov "$out/run-fireworks.jpg" 0 0.6 12 0,0,1,0.7 >> "$log"; stop fireworks
"$app" --test >> "$log" 2>&1 & pid=$!; sleep 8
osascript -e "set volume output volume 40"
osascript -l JavaScript -e 'ObjC.import("AppKit"); for (const s of [0xA00, 0xB00]) { const e = $.NSEvent.otherEventWithTypeLocationModifierFlagsTimestampWindowNumberContextSubtypeData1Data2(14, $.NSMakePoint(0,0), s, 0, 0, $(), 8, (0 << 16) | s, -1); $.CGEventPost(0, e.CGEvent) }' >> "$log" 2>&1; osascript -e "get volume settings" >> "$log"; sleep 0.3; shot volume; stop volume
for page in Dock; do start --show settings --page "$page"; shot "settings-${page%% *}"; stop settings; done
ls "$HOME/Library/Logs/DiagnosticReports" 2>/dev/null | grep -i ridgeline | while read f; do head -c 9000 "$HOME/Library/Logs/DiagnosticReports/$f" >> "$out/crash.txt"; done; cat "$out/crash.txt" 2>/dev/null
for f in "$out"/run-*.png; do sips -Z 1100 "$f" >/dev/null; done; true
# The pictures go in the log too, for anyone who can't download the run's artifacts.
sed 's/^/APP /' "$log"; for f in "$out"/run-*.png; do sips -s format jpeg -s formatOptions 55 "$f" --out /tmp/one.jpg >/dev/null; echo "PIC $(basename "$f" .png) $(base64 -i /tmp/one.jpg | tr -d '\n')"; done; for f in "$out"/run-*.jpg; do echo "PIC $(basename "$f" .jpg) $(base64 -i "$f" | tr -d '\n')"; done; true
