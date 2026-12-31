import AVFoundation
import Speech

/// Turns any sound into words while it plays, with Apple's models on this Mac. Give it sound from one thread at a time.
@available(macOS 26, *) final class Hearing: @unchecked Sendable {
    private let analyzer: SpeechAnalyzer, format: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation, reading: Task<Void, Never>
    private var converter: AVAudioConverter?, silent = 0.0

    /// Everything it can understand, in no order.
    static func languages() async -> [Locale] {
        let new = SpeechTranscriber.isAvailable ? await SpeechTranscriber.supportedLocales : [], old = await DictationTranscriber.supportedLocales
        return new + old.filter { one in !new.contains { $0.identifier(.bcp47) == one.identifier(.bcp47) } }
    }

    enum Trouble: Error { case language, sound }

    /// Downloads the language the first time and says how far along it is. `heard` gets words, and whether they're settled or may still change.
    init(_ wanted: Locale, loading: @escaping @MainActor (Double) -> Void, heard: @escaping @MainActor (String, Bool) -> Void, failed: @escaping @MainActor (Error) -> Void) async throws {
        // Dictation's older model covers Macs and languages the new one doesn't.
        let module: any SpeechModule, listen: @Sendable () async throws -> Void
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: wanted) {
            let new = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
            module = new
            listen = { for try await one in new.results { await heard(String(one.text.characters), one.isFinal) } }
        } else if let locale = await DictationTranscriber.supportedLocale(equivalentTo: wanted) {
            let old = DictationTranscriber(locale: locale, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: [])
            module = old
            listen = { for try await one in old.results { await heard(String(one.text.characters), one.isFinal) } }
        } else { throw Trouble.language }

        // macOS lets an app hold on to only a few languages at once.
        let kept = await AssetInventory.reservedLocales
        if kept.count >= AssetInventory.maximumReservedLocales, !kept.contains(where: { $0.identifier(.bcp47) == wanted.identifier(.bcp47) }), let old = kept.first { _ = await AssetInventory.release(reservedLocale: old) }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            await loading(0)
            let watch = Task { while !Task.isCancelled { try await Task.sleep(for: .seconds(0.5)); await loading(request.progress.fractionCompleted) } }
            defer { watch.cancel() }
            try await request.downloadAndInstall()
        }
        guard let best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else { throw Trouble.sound }
        let (inputs, feed) = AsyncStream.makeStream(of: AnalyzerInput.self, bufferingPolicy: .bufferingNewest(400)) // about half a minute, if the Mac can't keep up
        (format, self.feed) = (best, feed)
        analyzer = SpeechAnalyzer(modules: [module])
        reading = Task { do { try await listen() } catch { if !Task.isCancelled { await failed(error) } } }
        try await analyzer.start(inputSequence: inputs)
    }

    func add(_ sound: AVAudioPCMBuffer) {
        guard sound.frameLength > 0 else { return }
        // Nothing is worked out while nothing plays, so an idle Mac stays idle.
        if Self.isSilent(sound) {
            let before = silent
            silent += Double(sound.frameLength) / sound.format.sampleRate
            if silent > 1.5 {
                if before <= 1.5 { Task { [analyzer] in try? await analyzer.finalize(through: nil) } } // settles the last words
                return
            }
        } else { silent = 0 }
        if converter?.inputFormat != sound.format { converter = AVAudioConverter(from: sound.format, to: format); converter?.primeMethod = .none }
        guard let converter, let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(sound.frameLength) * format.sampleRate / sound.format.sampleRate) + 64) else { return }
        var given = false
        converter.convert(to: out, error: nil) { _, status in
            status.pointee = given ? .noDataNow : .haveData
            defer { given = true }
            return given ? nil : sound
        }
        if out.frameLength > 0 { feed.yield(AnalyzerInput(buffer: out)) }
    }

    private static func isSilent(_ sound: AVAudioPCMBuffer) -> Bool {
        guard let data = sound.floatChannelData else { return false }
        let step = sound.stride, wide = Int(sound.format.channelCount)
        for channel in 0..<wide { for i in 0..<Int(sound.frameLength) where abs(data[channel][i * step]) > 0.0008 { return false } }
        return true
    }

    func stop() {
        feed.finish()
        reading.cancel()
        Task { [analyzer] in await analyzer.cancelAndFinishNow() }
    }
}
