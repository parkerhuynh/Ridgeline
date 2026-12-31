import NaturalLanguage
import RidgelineCore
import SwiftUI
import Translation
import UniformTypeIdentifiers

// MARK: One line to type

/// Quick capture, or an answer to a message.
struct AskLine: View {
    let question: Notch.Question, tint: Color, done: () -> Void
    @State private var words = ""
    @State private var busy = false
    @FocusState private var typing: Bool
    var body: some View {
        HStack(spacing: 14) {
            TextField(question.hint, text: $words, prompt: Text(question.hint).foregroundColor(quiet)).textFieldStyle(.plain).font(.system(size: 16)).focused($typing).onSubmit(send)
            Button(question.button, action: send).buttonStyle(Pill(fill: tint, ink: ink)).disabled(busy || words.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(.horizontal, 24).onAppear { typing = true }
    }
    private func send() {
        let line = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !busy, !line.isEmpty else { return }
        busy = true
        Task { await question.send(line); done() }
    }
}

// MARK: Dropping something on the notch

/// Two halves while you drag: hold on to it, or AirDrop it.
struct DropHalves: View {
    let air: Bool, tint: Color
    var body: some View {
        HStack(spacing: 12) {
            half("tray.and.arrow.down", "Keep or convert", !air)
            half("wave.3.right.circle", "AirDrop", air)
        }
        .padding(EdgeInsets(top: 10, leading: 18, bottom: 18, trailing: 18))
    }
    private func half(_ icon: String, _ name: String, _ on: Bool) -> some View {
        VStack(spacing: 8) { Image(systemName: icon).font(.system(size: 26, weight: .light)); Text(name).fontWeight(.medium) }
            .foregroundStyle(on ? ink : bright).frame(maxWidth: .infinity, maxHeight: .infinity).background(RoundedRectangle(cornerRadius: 16).fill(on ? tint : .white.opacity(0.08)))
    }
}

struct NotchDrop: DropDelegate {
    let notch: Notch
    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: [.fileURL]) }
    func dropEntered(info: DropInfo) { move(info) }
    func dropUpdated(info: DropInfo) -> DropProposal? { move(info); return DropProposal(operation: .copy) }
    func dropExited(info: DropInfo) { notch.drag(nil) }
    private func move(_ info: DropInfo) { notch.drag(notch.open == nil && info.location.x > notch.size.width / 2 ? .air : .keep) }
    func performDrop(info: DropInfo) -> Bool {
        let air = notch.open == nil && info.location.x > notch.size.width / 2, items = info.itemProviders(for: [.fileURL])
        notch.drag(nil)
        Task { @MainActor in
            var files: [URL] = []
            for item in items { if let file = await withCheckedContinuation({ (go: CheckedContinuation<URL?, Never>) in _ = item.loadObject(ofClass: URL.self) { url, _ in go.resume(returning: url) } }) { files.append(file) } }
            guard !files.isEmpty else { return }
            if air { airDrop(files) } else { notch.hold(files); notch.show(.files) }
        }
        return true
    }
}

@MainActor func airDrop(_ items: [Any]) {
    guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: items) else { return NSSound.beep() }
    NSApp.activate(ignoringOtherApps: true) // or its window opens behind your app
    service.perform(withItems: items)
}

// MARK: Weather

struct WeatherCard: View {
    @ObservedObject var model: Model
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let peek = model.peek {
                HStack(spacing: 14) {
                    Image(systemName: Self.icon(peek.code)).font(.system(size: 30, weight: .light)).foregroundStyle(tint).frame(width: 40)
                    Text(model.degrees(peek.now)).font(.system(size: 42, weight: .light)).monospacedDigit()
                }
                Text(peek.news()?.words ?? Self.words(peek.code)).fontWeight(.medium)
                if let low = model.weather?.lows.first, let high = model.weather?.highs.first { Text("Feels like \(model.degrees(low)) to \(model.degrees(high)) today").foregroundStyle(quiet) }
                if let set = model.weather?.sunset, set > Date() { Text("Sunset \(set.formatted(date: .omitted, time: .shortened))").foregroundStyle(quiet) }
            } else { Text("Turn on location or type your city in Settings > Sky").foregroundStyle(quiet).fixedSize(horizontal: false, vertical: true) }
        }
    }
    static func icon(_ code: Int) -> String { isSnow(code) ? "cloud.snow" : rain(code).thunder ? "cloud.bolt.rain" : rain(code).falling ? "cloud.rain" : code == 0 ? "sun.max" : code < 3 ? "cloud.sun" : code == 45 || code == 48 ? "cloud.fog" : "cloud" }
    static func words(_ code: Int) -> String { isSnow(code) ? "Snow" : rain(code).thunder ? "Thunderstorms" : rain(code).falling ? "Rain" : code == 0 ? "Clear" : code < 3 ? "Some cloud" : code == 45 || code == 48 ? "Fog" : "Cloudy" }
}

// MARK: Translate

struct TranslatePanel: View {
    let start: String, tint: Color
    var body: some View {
        if #available(macOS 15, *) { Translator(words: start, tint: tint) } else { Text("Translating on this Mac needs macOS 15 or newer").foregroundStyle(quiet) }
    }
}

/// Apple's own translation. The words stay on this Mac, and macOS asks before it downloads a language.
@available(macOS 15, *) private struct Translator: View {
    @State var words: String
    let tint: Color
    @AppStorage("translateTo") private var to = "es"
    @State private var languages: [String] = []
    @State private var plan: TranslationSession.Configuration?
    @State private var answer = ""
    @State private var said = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 26) {
                TextEditor(text: $words).font(.system(size: 16)).lineSpacing(4).scrollContentBackground(.hidden).focused($typing).overlay(alignment: .topLeading) { if words.isEmpty { Text("Type or paste something").font(.system(size: 16)).foregroundStyle(quiet).padding(.leading, 5).allowsHitTesting(false) } }
                ScrollView { Text(answer.isEmpty ? said : answer).font(.system(size: 16)).lineSpacing(4).foregroundStyle(answer.isEmpty ? quiet : bright).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .topLeading) }
            }
            HStack(spacing: 10) {
                Picker("Into", selection: $to) { ForEach(languages, id: \.self) { Text(name($0)).tag($0) } }.fixedSize()
                Spacer()
                Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(answer, forType: .string) }.buttonStyle(Pill()).disabled(answer.isEmpty)
                Button("Translate", action: go).buttonStyle(Pill(fill: tint, ink: ink)).disabled(words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear { typing = true; if !words.isEmpty { go() } }
        .onChange(of: to) { go() }
        .task { languages = await LanguageAvailability().supportedLanguages.map(\.minimalIdentifier).sorted { name($0) < name($1) } }
        .translationTask(plan) { session in
            do { answer = try await session.translate(words).targetText; said = "" } catch { answer = ""; said = "That couldn't be translated. The language may need downloading in System Settings > General > Language & Region." }
        }
    }
    private func name(_ code: String) -> String { Locale.current.localizedString(forIdentifier: code) ?? code }
    private func go() {
        guard !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        let from = NLLanguageRecognizer.dominantLanguage(for: words)?.rawValue
        guard from.flatMap({ Locale.Language(identifier: $0).languageCode }) != Locale.Language(identifier: to).languageCode else { answer = ""; return said = "That's already \(name(to))" }
        answer = ""
        said = "Translating…"
        let next = TranslationSession.Configuration(source: from.map(Locale.Language.init(identifier:)), target: Locale.Language(identifier: to))
        if plan == next { plan?.invalidate() } else { plan = next }
    }
}

// MARK: To and from your phone

/// What you're looking at, sent to your phone by AirDrop. Beside it, the code for sending things back.
struct PhonePanel: View {
    @ObservedObject var notch: Notch
    let tint: Color
    @State private var page: URL?
    var body: some View {
        HStack(spacing: 30) {
            VStack(spacing: 0) {
                row("safari", "This page", page?.absoluteString ?? "Open one in Safari, Chrome, Arc, Brave or Edge", page.map { [$0] })
                row("list.clipboard", "What you copied", copied.words, copied.items)
                row("pencil", "This note", Notes.current.isEmpty ? "Your scratchpad is empty" : Notes.current.replacingOccurrences(of: "\n", with: " "), Notes.current.isEmpty ? nil : saved("Note.txt", Data(Notes.current.utf8)).map { [$0] })
                row("tent", "Files in the notch", notch.files.isEmpty ? "Drop some on the notch first" : notch.files.map(\.lastPathComponent).joined(separator: ", "), notch.files.isEmpty ? nil : notch.files)
            }
            PhoneCode(phone: notch.phone, tint: tint)
        }
        .task { page = await Blocker.page() }
    }
    private func row(_ icon: String, _ name: String, _ words: String, _ items: [Any]?) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(items == nil ? quiet : tint).frame(width: 30)
            VStack(alignment: .leading, spacing: 1) { Text(name).fontWeight(.semibold); Text(words).foregroundStyle(quiet).lineLimit(1).truncationMode(.middle) }
            Spacer(minLength: 0)
            Button("AirDrop") { if let items { airDrop(items) } }.buttonStyle(Pill()).disabled(items == nil).opacity(items == nil ? 0.4 : 1).accessibilityLabel("AirDrop \(name.lowercased())")
        }
        .frame(height: 54)
    }
    private var copied: (words: String, items: [Any]?) {
        let board = NSPasteboard.general
        if board.types?.contains(where: Clips.secret.contains) == true { return ("A password stays on this Mac", nil) }
        if let files = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !files.isEmpty { return (files.map(\.lastPathComponent).joined(separator: ", "), files) }
        if let text = board.string(forType: .string), !text.isEmpty {
            if let link = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), ["http", "https"].contains(link.scheme) { return (text, [link]) }
            return (text.replacingOccurrences(of: "\n", with: " "), saved("Copied.txt", Data(text.utf8)).map { [$0] })
        }
        if let data = board.data(forType: .png) ?? board.data(forType: .tiff).flatMap({ NSBitmapImageRep(data: $0)?.representation(using: .png, properties: [:]) }) { return ("A picture", saved("Copied.png", data).map { [$0] }) }
        return ("Nothing yet", nil)
    }
    /// AirDrop takes files and links, so words go as a small text file.
    private func saved(_ name: String, _ data: Data) -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("handoff"), file = folder.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? data.write(to: file, options: .atomic)) == nil ? nil : file
    }
}
