import AppKit
import RidgelineCore
import SQLite3

/// Reads another app's database without ever changing it. macOS only allows most of these with Full Disk Access.
enum Database {
    /// Each row is what the query asked for: String, Double, Data or nil.
    static func rows(_ file: URL, _ query: String, _ words: [String] = []) -> [[Any?]] {
        var db: OpaquePointer?, ask: OpaquePointer?, found: [[Any?]] = []
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { sqlite3_close(db); return [] }
        defer { sqlite3_finalize(ask); sqlite3_close(db) }
        sqlite3_busy_timeout(db, 300)
        guard sqlite3_prepare_v2(db, query, -1, &ask, nil) == SQLITE_OK else { return [] }
        for (n, word) in words.enumerated() { sqlite3_bind_text(ask, Int32(n + 1), word, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        while sqlite3_step(ask) == SQLITE_ROW {
            found.append((0..<sqlite3_column_count(ask)).map { at in
                switch sqlite3_column_type(ask, at) {
                case SQLITE_INTEGER, SQLITE_FLOAT: sqlite3_column_double(ask, at)
                case SQLITE_TEXT: sqlite3_column_text(ask, at).map { String(cString: $0) }
                case SQLITE_BLOB: sqlite3_column_blob(ask, at).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(ask, at))) }
                default: nil
                }
            })
        }
        return found
    }
}

/// What the Mac already knows: notifications, messages, notes, calls and names. Read when needed, kept nowhere.
enum Library {
    private static let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library")
    static let notices = home.appendingPathComponent("Group Containers/group.com.apple.usernoted/db2/db")
    private static let messages = home.appendingPathComponent("Messages/chat.db"), notes = home.appendingPathComponent("Group Containers/group.com.apple.notes/NoteStore.sqlite")
    private static let calls = home.appendingPathComponent("Application Support/CallHistoryDB/CallHistory.storedata")

    /// The only way to know is to try opening something that needs it.
    static var allowed: Bool { (try? FileHandle(forReadingFrom: messages))?.closeFile() != nil || (try? FileHandle(forReadingFrom: home.appendingPathComponent("Application Support/com.apple.TCC/TCC.db")))?.closeFile() != nil }
    static func askForIt() { Task { @MainActor in Permissions.ask(.files) } }

    // MARK: Notifications

    struct Notice: Identifiable, Equatable { let id: Int, app: String, title: String, words: String, date: Date }

    static func readNotices(after id: Int = 0, limit: Int = 60) -> [Notice] {
        Database.rows(notices, "SELECT r.rec_id, a.identifier, r.data, r.delivered_date FROM record r JOIN app a ON a.app_id = r.app_id WHERE r.rec_id > \(id) ORDER BY r.rec_id DESC LIMIT \(limit)").compactMap { row in
            guard let id = row[0] as? Double, let app = row[1] as? String, let data = row[2] as? Data, let about = notice(data) else { return nil }
            return Notice(id: Int(id), app: app, title: about.title, words: about.words, date: Date(timeIntervalSinceReferenceDate: row[3] as? Double ?? 0))
        }
    }
    static func notice(_ data: Data) -> (title: String, words: String)? {
        guard let root = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any], let about = root["req"] as? [String: Any] else { return nil }
        let title = about["titl"] as? String ?? "", words = [about["subt"], about["body"]].compactMap { $0 as? String }.filter { !$0.isEmpty }.joined(separator: ": ")
        return title.isEmpty && words.isEmpty ? nil : (title, words)
    }
    /// True while a Focus is on, so nothing drops down then.
    static var focused: Bool {
        guard let data = try? Data(contentsOf: home.appendingPathComponent("DoNotDisturb/DB/Assertions.json")), let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        return (root["data"] as? [[String: Any]] ?? []).contains { !($0["storeAssertionRecords"] as? [Any] ?? []).isEmpty }
    }

    // MARK: Messages

    struct Message: Equatable { let who: String, address: String, words: String, date: Date, mine: Bool, chat: String, unread: Bool, guid: String }

    static func readMessages(limit: Int) -> [Message] {
        let names = people()
        return Database.rows(messages, """
            SELECT m.text, m.attributedBody, m.date, m.is_from_me, h.id, m.is_read, (SELECT c.display_name FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id WHERE j.message_id = m.ROWID LIMIT 1), \
            (SELECT c.chat_identifier FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id WHERE j.message_id = m.ROWID LIMIT 1), \
            (SELECT c.guid FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id WHERE j.message_id = m.ROWID LIMIT 1) \
            FROM message m LEFT JOIN handle h ON h.ROWID = m.handle_id WHERE m.associated_message_type = 0 ORDER BY m.date DESC LIMIT \(limit)
            """).compactMap { row in
            guard let words = (row[0] as? String).flatMap({ $0.isEmpty ? nil : $0 }) ?? (row[1] as? Data).flatMap(messageWords) else { return nil }
            let chat = row[7] as? String ?? "", address = row[4] as? String ?? chat, mine = row[3] as? Double == 1, group = row[6] as? String ?? ""
            let who = !group.isEmpty ? group : names[key(mine ? chat : address)] ?? (mine ? chat : address)
            return Message(who: who, address: chat.isEmpty ? address : chat, words: words.replacingOccurrences(of: "\u{FFFC}", with: "Photo"), date: Date(timeIntervalSinceReferenceDate: (row[2] as? Double ?? 0) / 1e9), mine: mine, chat: chat, unread: !mine && row[5] as? Double == 0, guid: row[8] as? String ?? "")
        }
    }
    /// What people sent you in Messages, or what you sent them, newest first.
    static func readFiles(mine: Bool, in span: DateInterval?) -> [(file: URL, name: String, who: String, date: Date)] {
        let names = people(), when = span.map { "AND m.date >= \(Int($0.start.timeIntervalSinceReferenceDate)) * 1000000000 AND m.date < \(Int($0.end.timeIntervalSinceReferenceDate)) * 1000000000" } ?? ""
        return Database.rows(messages, """
            SELECT a.filename, a.transfer_name, m.date, h.id, \
            (SELECT c.chat_identifier FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id WHERE j.message_id = m.ROWID LIMIT 1), \
            (SELECT c.display_name FROM chat_message_join j JOIN chat c ON c.ROWID = j.chat_id WHERE j.message_id = m.ROWID LIMIT 1) \
            FROM attachment a JOIN message_attachment_join x ON x.attachment_id = a.ROWID JOIN message m ON m.ROWID = x.message_id LEFT JOIN handle h ON h.ROWID = m.handle_id \
            WHERE m.is_from_me = \(mine ? 1 : 0) \(when) ORDER BY m.date DESC LIMIT 4000
            """).compactMap { row in
            guard let path = row[0] as? String, let address = (mine ? row[4] : row[3] ?? row[4]) as? String else { return nil }
            let file = URL(fileURLWithPath: (path as NSString).expandingTildeInPath), group = row[5] as? String ?? ""
            return (file, row[1] as? String ?? file.lastPathComponent, mine && !group.isEmpty ? group : names[key(address)] ?? address, Date(timeIntervalSinceReferenceDate: (row[2] as? Double ?? 0) / 1e9))
        }
    }
    /// One line for each conversation, newest first.
    static func chats(_ count: Int) -> [Message] {
        var seen = Set<String>()
        return Array(readMessages(limit: 200).filter { seen.insert($0.chat).inserted }.prefix(count))
    }
    /// Sends through Messages itself. true only when Messages took it.
    static func reply(_ words: String, to chat: String) async -> Bool {
        await Task.detached { script("on run argv\ntell application id \"com.apple.MobileSMS\" to send (item 2 of argv) to chat id (item 1 of argv)\nend run", [chat, words]).ok }.value
    }
    static func open(_ message: Message) {
        let link = message.address.contains("@") || message.address.hasPrefix("+") ? URL(string: "imessage://" + (message.address.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "")) : nil
        if let link { NSWorkspace.shared.open(link) } else { openID("com.apple.MobileSMS") } // group chats have no address of their own
    }

    /// Phone numbers are matched by their last ten digits, however they were written.
    private static func key(_ address: String) -> String { address.contains("@") ? address.lowercased() : String(address.filter(\.isNumber).suffix(10)) }

    private static func people() -> [String: String] {
        let folder = home.appendingPathComponent("Application Support/AddressBook"), sources = (try? FileManager.default.contentsOfDirectory(at: folder.appendingPathComponent("Sources"), includingPropertiesForKeys: nil)) ?? []
        var all: [String: String] = [:]
        for place in sources + [folder] {
            let book = place.appendingPathComponent("AddressBook-v22.abcddb")
            guard FileManager.default.fileExists(atPath: book.path) else { continue }
            for table in ["ZFULLNUMBER FROM ZABCDPHONENUMBER", "ZADDRESS FROM ZABCDEMAILADDRESS"] {
                for row in Database.rows(book, "SELECT r.ZFIRSTNAME, r.ZLASTNAME, r.ZORGANIZATION, x.\(table) x JOIN ZABCDRECORD r ON r.Z_PK = x.ZOWNER") {
                    let name = [row[0], row[1]].compactMap { $0 as? String }.joined(separator: " ")
                    if let address = row[3] as? String { all[key(address)] = name.isEmpty ? row[2] as? String : name }
                }
            }
        }
        return all
    }

    // MARK: Notes

    struct Note: Equatable { let title: String, words: String, id: String, date: Date }

    static func readNotes(matching query: String? = nil, limit: Int) -> [Note] {
        let like = query == nil ? "" : "AND (ZTITLE1 LIKE ?1 OR ZSNIPPET LIKE ?1)"
        return Database.rows(notes, "SELECT ZTITLE1, ZSNIPPET, ZIDENTIFIER, ZMODIFICATIONDATE1 FROM ZICCLOUDSYNCINGOBJECT WHERE ZTITLE1 IS NOT NULL AND ZMARKEDFORDELETION != 1 AND IFNULL(ZISPASSWORDPROTECTED, 0) != 1 \(like) ORDER BY ZMODIFICATIONDATE1 DESC LIMIT \(limit)",
                             query.map { ["%\($0)%"] } ?? []).compactMap { row in
            guard let title = row[0] as? String, let id = row[2] as? String else { return nil }
            return Note(title: title, words: row[1] as? String ?? "", id: id, date: Date(timeIntervalSinceReferenceDate: row[3] as? Double ?? 0))
        }
    }
    static func open(_ note: Note) { if let link = URL(string: "applenotes://showNote?identifier=\(note.id)") { NSWorkspace.shared.open(link) } }

    // MARK: Calls

    struct Call: Equatable { let who: String, address: String, date: Date, missed: Bool }

    static func readCalls(_ limit: Int) -> [Call] {
        let names = people()
        return Database.rows(calls, "SELECT CAST(ZADDRESS AS TEXT), ZNAME, ZDATE, ZORIGINATED, ZANSWERED FROM ZCALLRECORD ORDER BY ZDATE DESC LIMIT \(limit)").compactMap { row in
            guard let address = row[0] as? String, !address.isEmpty else { return nil }
            return Call(who: names[key(address)] ?? (row[1] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? address, address: address, date: Date(timeIntervalSinceReferenceDate: row[2] as? Double ?? 0), missed: row[3] as? Double == 0 && row[4] as? Double == 0)
        }
    }
}

/// Opens an app by the name macOS knows it by.
func openID(_ id: String) {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return NSSound.beep() }
    NSWorkspace.shared.openApplication(at: url, configuration: .init())
}
func appIcon(_ id: String) -> NSImage? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: id).map { NSWorkspace.shared.icon(forFile: $0.path) } }
