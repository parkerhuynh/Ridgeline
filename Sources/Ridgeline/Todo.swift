import RidgelineCore
import SwiftUI

/// Changes Podium's saved state. While Podium runs, its own server takes the change, so nothing it has open is overwritten. While it doesn't, the file is changed.
enum PodiumLink {
    private static let server = URL(string: "http://127.0.0.1:4317/api/state")!

    /// False when nothing was changed.
    static func save(_ edit: PodiumEdit) async -> Bool {
        do { return try await tell(edit) } catch let problem as URLError where problem.code == .cannotConnectToHost {
            let running = await MainActor.run { NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == "io.github.parkerhuynh.podium" } }
            return running ? false : write(edit)
        } catch { return false }
    }

    private static func call(_ method: String, _ body: Data? = nil) async throws -> (code: Int, state: [String: Any]) {
        var request = URLRequest(url: server, timeoutInterval: 5)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let key = try? String(contentsOf: Model.podiumFile.deletingLastPathComponent().appendingPathComponent("local-key"), encoding: .utf8)
        request.setValue(key?.trimmingCharacters(in: .whitespacesAndNewlines), forHTTPHeaderField: "X-Podium-Key")
        let (data, answer) = try await URLSession.shared.data(for: request)
        return ((answer as? HTTPURLResponse)?.statusCode ?? 0, (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:])
    }

    /// Podium numbers its saves and refuses one that started from an older number, giving back the newest to start from again.
    private static func tell(_ edit: PodiumEdit) async throws -> Bool {
        var now = try await call("GET")
        for _ in 0..<5 {
            guard now.code == 200, now.state["_rev"] is Int, let next = edit.apply(to: now.state) else { return false }
            let answer = try await call("PUT", JSONSerialization.data(withJSONObject: next))
            if answer.code == 200 { return true }
            guard answer.code == 409, let newest = answer.state["state"] as? [String: Any] else { return false }
            now = (200, newest)
        }
        return false
    }

    private static func write(_ edit: PodiumEdit) -> Bool {
        let file = Model.podiumFile
        guard let data = try? Data(contentsOf: file), let state = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], var next = edit.apply(to: state) else { return false }
        next["_rev"] = (state["_rev"] as? Int ?? 0) + 1
        let mode = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.posixPermissions]
        guard let json = try? JSONSerialization.data(withJSONObject: next, options: [.prettyPrinted, .withoutEscapingSlashes]), (try? json.write(to: file, options: .atomic)) != nil else { return false }
        if let mode { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path) }
        return true
    }
}

/// Podium's to-do list in the notch. What you do shows right away and reaches Podium a moment later.
@MainActor final class Todos: ObservableObject {
    struct Item: Identifiable, Equatable { let id: String, title: String, when: String; var done = false }
    @Published private(set) var items: [Item] = []
    @Published private(set) var undone: [(item: Item, at: Int)] = [] // what Undo brings back, newest last
    @Published private(set) var said = ""
    var changed: () -> Void = {}
    private var asked: [String: Bool] = [:] // done or not, until Podium's file says the same
    private var latest: [Podium.Todo] = [], line: Task<Void, Never>?

    var left: Int { items.filter { !$0.done }.count }

    func read(_ all: [Podium.Todo]) {
        latest = all
        for (id, done) in asked where all.contains(where: { $0.id == id }) != done { asked[id] = nil }
        var next = all.filter { asked[$0.id] != true }.map { Item(id: $0.id, title: $0.title, when: Self.when($0)) }
        for (at, item) in items.enumerated() where (item.done || asked[item.id] == false) && !next.contains(where: { $0.id == item.id }) { next.insert(item, at: min(at, next.count)) }
        guard next != items else { return }
        items = next
        changed()
    }

    func check(_ item: Item) {
        guard let at = items.firstIndex(where: { $0.id == item.id }) else { return }
        if item.done { return undo(item.id) }
        withAnimation(.easeOut(duration: 0.3)) { items[at].done = true; undone.append((item, at)); said = "" }
        send(.done(item.id, true), item.id, true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in
            guard let self, self.items.contains(where: { $0.id == item.id && $0.done }) else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.items.removeAll { $0.id == item.id } }
            self.changed()
        }
    }

    func undo(_ id: String? = nil) {
        guard let place = id.map({ id in undone.lastIndex { $0.item.id == id } }) ?? undone.indices.last else { return }
        let (item, at) = undone.remove(at: place)
        withAnimation(.easeOut(duration: 0.3)) {
            if let now = items.firstIndex(where: { $0.id == item.id }) { items[now].done = false } else { items.insert(item, at: min(at, items.count)) }
        }
        send(.done(item.id, false), item.id, false)
        changed()
    }

    /// "Chem lab friday 4pm" keeps its day and time.
    func add(_ words: String) {
        let found = captured(words.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !found.title.isEmpty else { return }
        let id = String((0..<14).map { _ in "abcdefghijklmnopqrstuvwxyz0123456789".randomElement()! }), text = DateFormatter()
        text.locale = Locale(identifier: "en_US_POSIX")
        text.dateFormat = "yyyy-MM-dd HH:mm"
        let parts = found.date.map { text.string(from: $0).split(separator: " ").map(String.init) } ?? ["", ""]
        withAnimation(.easeOut(duration: 0.3)) { items.append(Item(id: id, title: found.title, when: Self.when(.init(id: id, title: found.title, date: found.date, timed: found.date != nil)))) }
        said = ""
        send(.add(id: id, title: found.title, date: parts[0], time: parts[1]), id, false)
        changed()
    }

    /// One after another, so checking something and taking it back arrive in that order.
    private func send(_ edit: PodiumEdit, _ id: String, _ done: Bool) {
        asked[id] = done
        line = Task { [line] in
            await line?.value
            guard await !PodiumLink.save(edit) else { return }
            asked[id] = nil
            undone.removeAll { $0.item.id == id }
            items.removeAll { $0.id == id }
            said = "Podium didn't take that. Open Podium and try again"
            read(latest)
        }
    }

    private static func when(_ todo: Podium.Todo) -> String {
        guard let date = todo.date else { return "" }
        let time = todo.timed ? date.formatted(date: .omitted, time: .shortened) : "", calendar = Calendar.current
        let day = calendar.isDateInToday(date) ? (todo.timed ? "" : "Today") : calendar.isDateInTomorrow(date) ? "Tomorrow" : date < Date() ? "Late" : date < Date().addingTimeInterval(6 * 86400) ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.month(.abbreviated).day())
        return [day, time].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

struct TodoPanel: View {
    @ObservedObject var todos: Todos
    @ObservedObject var model: Model
    let tint: Color
    @State private var words = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .lastTextBaseline, spacing: 18) {
                Heading("To do")
                Spacer()
                if !todos.undone.isEmpty { Button("Undo") { todos.undo() }.buttonStyle(Plain(tint: tint, strong: true)) }
                Text(todos.left == 0 ? "All done" : "\(todos.left) left").font(.system(size: 15)).foregroundStyle(quiet).contentTransition(.numericText())
            }
            .fall(1)
            if model.podium == nil {
                Text("These come from Podium. Open it once on this Mac and they show up here.").font(.system(size: 15)).foregroundStyle(quiet).frame(height: 44).fall(2)
            } else {
                ScrollView {
                    VStack(spacing: 0) { ForEach(todos.items) { row($0).transition(.opacity.combined(with: .move(edge: .top))) } }
                }
                .scrollIndicators(.never).frame(height: 44 * CGFloat(min(todos.items.count, 4))).padding(.top, 6).fall(2)
                HStack(spacing: 14) {
                    Image(systemName: "plus").font(.system(size: 16, weight: .light)).foregroundStyle(quiet).frame(width: 24).accessibilityHidden(true)
                    TextField("Add a to-do", text: $words, prompt: Text(todos.said.isEmpty ? "Add a to-do" : todos.said).foregroundColor(todos.said.isEmpty ? quiet : tint)).textFieldStyle(.plain).font(.system(size: 17)).focused($typing).onSubmit(add)
                    if !words.trimmingCharacters(in: .whitespaces).isEmpty { Button("Add", action: add).buttonStyle(Plain(tint: tint, strong: true)) }
                }
                .frame(height: 44).contentShape(Rectangle()).onTapGesture { typing = true }.fall(3)
            }
        }
    }
    private func add() { todos.add(words); words = ""; typing = true }

    private func row(_ item: Todos.Item) -> some View {
        Button { todos.check(item) } label: {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(item.done ? tint : Color(nsColor: NSColor(hex: "#99a4b2")), lineWidth: 1.5).background(Circle().fill(item.done ? tint : .clear))
                    Path { $0.move(to: CGPoint(x: 6, y: 11.5)); $0.addLine(to: CGPoint(x: 9.7, y: 15)); $0.addLine(to: CGPoint(x: 16, y: 7.5)) }.trim(from: 0, to: item.done ? 1 : 0).stroke(ink, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                }
                .frame(width: 22, height: 22).frame(width: 24)
                Text(item.title).font(.system(size: 17)).lineLimit(1).foregroundStyle(item.done ? quiet : bright)
                    .overlay(alignment: .leading) { Rectangle().fill(quiet).frame(height: 1).scaleEffect(x: item.done ? 1 : 0, anchor: .leading) }
                Spacer(minLength: 0)
                Text(item.when).font(.system(size: 15)).foregroundStyle(item.when.hasPrefix("Late") ? tint : quiet).fixedSize()
            }
            .frame(height: 44).contentShape(Rectangle())
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(item.title).accessibilityValue(item.done ? "Done" : item.when).accessibilityAddTraits(.isToggle)
    }
}
