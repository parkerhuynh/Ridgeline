import CryptoKit
import Foundation

struct VoiceFile { let url: String, sha256: String }

/// Downloads files, checks their fingerprints, unpacks the archives among them and puts everything in `folder`, all or nothing. `shares` is each file's part of the progress.
@MainActor func fetch(_ list: [VoiceFile], shares: [ClosedRange<Double>], into folder: URL, progress: @escaping (Double) -> Void) async throws {
    let files = FileManager.default, parent = folder.deletingLastPathComponent()
    try files.createDirectory(at: parent, withIntermediateDirectories: true)
    // On the same disk, so the last step is all or nothing.
    let temp = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: parent, create: true)
    defer { try? files.removeItem(at: temp) }
    for (file, share) in zip(list, shares) {
        let got = try await download(file, to: temp, share: share, progress: progress)
        try await Task.detached {
            guard try fingerprint(got) == file.sha256 else { throw CocoaError(.fileReadCorruptFile) }
            guard got.pathExtension == "bz2" else { return }
            let tar = Process()
            tar.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            tar.arguments = ["-xjf", got.path, "-C", temp.path]
            try tar.run()
            tar.waitUntilExit()
            guard tar.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
            try FileManager.default.removeItem(at: got)
        }.value
    }
    if files.fileExists(atPath: folder.path) { try files.removeItem(at: folder) }
    try files.moveItem(at: temp, to: folder)
}

private func download(_ file: VoiceFile, to folder: URL, share: ClosedRange<Double>, progress: @escaping (Double) -> Void) async throws -> URL {
    let url = URL(string: file.url)!, to = folder.appending(path: url.lastPathComponent)
    var watch: NSKeyValueObservation?
    defer { watch?.invalidate() }
    return try await withCheckedThrowingContinuation { done in
        let task = URLSession(configuration: .ephemeral).downloadTask(with: url) { temp, response, error in
            done.resume(with: Result {
                guard let temp, (response as? HTTPURLResponse)?.statusCode == 200 else { throw error ?? URLError(.badServerResponse) }
                try FileManager.default.moveItem(at: temp, to: to)
                return to
            })
        }
        watch = task.progress.observe(\.fractionCompleted) { p, _ in
            let now = share.lowerBound + p.fractionCompleted * (share.upperBound - share.lowerBound)
            DispatchQueue.main.async { progress(now) }
        }
        task.resume()
    }
}

private func fingerprint(_ file: URL) throws -> String {
    let handle = try FileHandle(forReadingFrom: file)
    defer { try? handle.close() }
    var hash = SHA256()
    while let part = try handle.read(upToCount: 1 << 20), !part.isEmpty { hash.update(data: part) }
    return hash.finalize().map { String(format: "%02x", $0) }.joined()
}
