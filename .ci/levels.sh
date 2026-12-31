#!/bin/bash
# Volume keys pressed at uneven moments, filmed, to see that the notch stays in the middle. $1: folder, $2: a name for the pictures
. .ci/setup.sh
cat > /tmp/keys.swift <<'C'
import AppKit
for burst in 0..<4 { for i in 0..<(3 + burst * 3) {
    for s in [0xA00, 0xB00] { NSEvent.otherEvent(with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(s)), timestamp: 0, windowNumber: 0, context: nil, subtype: 8, data1: ((i + burst) % 2) << 16 | s, data2: -1)?.cgEvent?.post(tap: .cghidEventTap) }
    usleep(useconds_t(90_000 + i * 17_000)) }
    usleep(1_900_000) }
C
swiftc /tmp/keys.swift -o /tmp/keys 2>&1 | grep error:
cat > /tmp/middle.swift <<'C'
import AVFoundation
import AppKit
// How far the black shape's middle is from the screen's, in every frame of a film, and a page of the worst frames.
let a = CommandLine.arguments, asset = AVURLAsset(url: URL(fileURLWithPath: a[1])), film = AVAssetImageGenerator(asset: asset)
film.requestedTimeToleranceBefore = .zero; film.requestedTimeToleranceAfter = .zero
var all: [(Double, Double, CGImage)] = [], t = 0.0
while t < asset.duration.seconds - 0.1 { defer { t += 0.034 }
    guard let shot = try? film.copyCGImage(at: CMTime(seconds: t, preferredTimescale: 600), actualTime: nil) else { continue }
    let w = shot.width, y = shot.height * 45 / 900, rep = NSBitmapImageRep(cgImage: shot.cropping(to: CGRect(x: 0, y: y, width: w, height: 1))!)
    let dark = (0..<w).filter { let c = rep.colorAt(x: $0, y: 0)!; return c.redComponent + c.greenComponent + c.blueComponent < 0.03 }
    if dark.count > w / 20 { all.append((t, (Double(dark.first! + dark.last!) / 2 / Double(w) - 0.5) * 1000, shot)) } }
let worst = all.max { abs($0.1) < abs($1.1) }
print("notch middle: \(all.count) frames with it open, worst \(worst.map { Int(abs($0.1)) } ?? -1) thousandths of the screen off")
let pick = all.sorted { abs($0.1) > abs($1.1) }.prefix(12), page = CGContext(data: nil, width: 1920, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
for (i, p) in pick.enumerated() { let s = p.2.cropping(to: CGRect(x: 0, y: 0, width: p.2.width, height: p.2.width / 3))!; page.draw(s, in: CGRect(x: i % 4 * 480, y: 320 - i / 4 * 160, width: 480, height: 160)) }
try! NSBitmapImageRep(cgImage: page.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.7])!.write(to: URL(fileURLWithPath: a[2]))
C
swiftc /tmp/middle.swift -o /tmp/middle 2>&1 | grep error:
defaults write $id sky Day; defaults write $id snow Never; defaults write $id rain Never; osascript -e "set volume output volume 40"
[ -n "$3" ] && app=$3
rm -f /tmp/levels.mov; start; (sleep 1.5; /tmp/keys) & screencapture -x -v -V 16 /tmp/levels.mov 2>> "$log"
echo "$2 $(/tmp/middle /tmp/levels.mov "$out/run-levels-$2.jpg")" >> "$log"; stop "levels $2"
grep "$2 notch middle" "$log" | grep -Eq "worst ([0-9]|1[0-9]) " || echo "the notch WAS NOT in the middle ($2)" >> "$log"
