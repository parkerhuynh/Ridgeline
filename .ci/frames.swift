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
