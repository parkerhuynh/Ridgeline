import Foundation
import Network
import RidgelineCore
import Security

/// Looks in your Gmail for deadlines. It opens the inbox read-only, so nothing is ever changed or marked as read.
actor Gmail {
    enum Problem: Error { case refused, unreachable, odd
        var words: String {
            switch self {
            case .refused: "Google didn't take that address and app password."
            case .unreachable: "Gmail couldn't be reached. Ridgeline will try again."
            case .odd: "Gmail answered in a way Ridgeline doesn't know."
            }
        }
    }
    struct Letter { let id: String, uid: Int, sent: Date, subject: String, from: String, words: String }

    private let line: NWConnection, queue = DispatchQueue(label: "gmail")
    private var count = 0, waiting = Data()

    /// `test` is a made-up server on this Mac, for the build's own check.
    private init(test: UInt16?) {
        line = test.map { NWConnection(host: "127.0.0.1", port: .init(rawValue: $0)!, using: .tcp) } ?? NWConnection(host: "imap.gmail.com", port: 993, using: .tls)
    }

    /// New letters that talk about a deadline, after the last one seen. `era` changes if Gmail ever numbers its letters again.
    static func look(address: String, password: String, after last: (era: Int, uid: Int)?, test: UInt16? = nil) async throws -> (letters: [Letter], era: Int, uid: Int) {
        let gmail = Gmail(test: test)
        let late = Task { try await Task.sleep(for: .seconds(60)); gmail.line.cancel() } // a stuck line lets go
        defer { late.cancel(); gmail.line.cancel() }
        return try await gmail.look(address, password, last)
    }

    private func look(_ address: String, _ password: String, _ last: (era: Int, uid: Int)?) async throws -> (letters: [Letter], era: Int, uid: Int) {
        guard (address + password).allSatisfy({ $0.isASCII && !$0.isNewline && $0 != "\"" && $0 != "\\" }) else { throw Problem.refused }
        line.start(queue: queue)
        // Only Google saying no to the password counts as refused, so a bad moment never signs anyone out.
        do { _ = try await ask("LOGIN \"\(address)\" \"\(password)\"") } catch Said.no(let why) { throw why.contains("AUTHENTICATIONFAILED") || why.contains("ALERT") ? Problem.refused : Problem.unreachable }
        do {
            let box = try await ask("EXAMINE INBOX")
            func number(_ name: String) -> Int? { box.lazy.compactMap { l in l.words.range(of: "\(name) \\d+", options: .regularExpression).flatMap { Int(l.words[$0].dropFirst(name.count + 1)) } }.first }
            guard let era = number("UIDVALIDITY"), let next = number("UIDNEXT") else { throw Problem.odd }
            let seen = last.flatMap { $0.era == era ? $0.uid : nil } ?? 0
            guard next > seen + 1 else { return ([], era, seen) }
            let hunt = "newer_than:30d -category:promotions -category:social (due OR deadline OR submit OR rsvp OR \\\"turn in\\\" OR \\\"hand in\\\" OR \\\"no later than\\\" OR register OR pay OR complete OR respond)"
            let found = try await ask("UID SEARCH UID \(seen + 1):* X-GM-RAW \"\(hunt)\"").filter { $0.words.uppercased().hasPrefix("* SEARCH") }
                .flatMap { $0.words.split(separator: " ").compactMap { Int($0) } }.filter { $0 > seen }.sorted().suffix(150)
            var letters: [Letter] = [], left = Array(found)
            while !left.isEmpty {
                let some = left.prefix(10).map(String.init).joined(separator: ",")
                left.removeFirst(min(10, left.count))
                // The first 60 KB hold the words; attachments come after them.
                letters += try await ask("UID FETCH \(some) (UID X-GM-MSGID INTERNALDATE BODY.PEEK[]<0.60000>)").compactMap(Self.letter)
            }
            _ = try? await ask("LOGOUT")
            return (letters, era, next - 1)
        } catch is Said { throw Problem.odd }
    }

    private static func letter(_ line: MailLine) -> Letter? {
        func part(_ pattern: String) -> String? { line.words.range(of: pattern, options: .regularExpression).map { String(line.words[$0]) } }
        guard let raw = line.blocks.last, let uid = part(#"\bUID \d+"#).flatMap({ Int($0.dropFirst(4)) }), let id = part(#"X-GM-MSGID \d+"#).flatMap({ UInt64($0.dropFirst(11)) }),
              let sent = part(#"INTERNALDATE "[^"]+""#).flatMap({ day.date(from: String($0.dropFirst(14).dropLast()).trimmingCharacters(in: .whitespaces)) }) else { return nil }
        let read = RidgelineCore.letter(raw)
        return Letter(id: String(id, radix: 16), uid: uid, sent: sent, subject: read.subject, from: read.from, words: read.words)
    }
    private static let day: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "d-MMM-yyyy HH:mm:ss Z"; return f }()

    // MARK: Talking to it

    private enum Said: Error { case no(String) }

    private func ask(_ words: String) async throws -> [MailLine] {
        count += 1
        let tag = "r\(count)"
        try await withCheckedThrowingContinuation { (go: CheckedContinuation<Void, Error>) in
            line.send(content: Data("\(tag) \(words)\r\n".utf8), completion: .contentProcessed { $0 == nil ? go.resume() : go.resume(throwing: Problem.unreachable) })
        }
        while true {
            if let answer = mailAnswer(waiting, tag: tag) {
                waiting = Data()
                guard answer.end.uppercased().hasPrefix("OK") else { throw Said.no(answer.end) }
                return answer.lines
            }
            waiting += try await more()
        }
    }

    private func more() async throws -> Data {
        try await withCheckedThrowingContinuation { go in
            line.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { data, _, _, _ in
                if let data, !data.isEmpty { go.resume(returning: data) } else { go.resume(throwing: Problem.unreachable) }
            }
        }
    }

    // MARK: The app password, in your keychain

    private static let item: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Ridgeline Gmail app password"]
    static func password() -> String? {
        var found: CFTypeRef?
        guard SecItemCopyMatching(item.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &found) == errSecSuccess else { return nil }
        return (found as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }
    @discardableResult static func keep(_ password: String?) -> Bool {
        SecItemDelete(item as CFDictionary)
        return password.map { SecItemAdd(item.merging([kSecValueData as String: Data($0.utf8)]) { $1 } as CFDictionary, nil) == errSecSuccess } ?? true
    }
}
