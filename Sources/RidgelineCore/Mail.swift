import Foundation

/// One line a mail server sent, with the blocks of raw text that came inside it.
public struct MailLine { public var words = "", blocks: [Data] = [] }

/// A server's whole answer to one command, or nil while more of it is on the way.
public func mailAnswer(_ data: Data, tag: String) -> (lines: [MailLine], end: String)? {
    var at = data.startIndex, lines: [MailLine] = [], line = MailLine()
    while let stop = data[at...].range(of: Data("\r\n".utf8)) {
        let words = String(decoding: data[at..<stop.lowerBound], as: UTF8.self)
        at = stop.upperBound
        line.words += words
        if let size = words.range(of: #"\{\d+\}$"#, options: .regularExpression).flatMap({ Int(words[$0].dropFirst().dropLast()) }) {
            guard size <= data.endIndex - at else { return nil }
            line.blocks.append(data[at..<at + size])
            at += size
            continue
        }
        if line.words.hasPrefix(tag + " ") { return (lines, String(line.words.dropFirst(tag.count + 1))) }
        lines.append(line)
        line = MailLine()
    }
    return nil
}

/// An email's subject, sender and words. It may be cut off at the end.
public func letter(_ data: Data) -> (subject: String, from: String, words: String) {
    let (head, body) = parted(data)
    var sender = unwrapped(head["from"] ?? "")
    if let at = sender.firstIndex(of: "<"), at != sender.startIndex { sender = String(sender[..<at]) }
    return (unwrapped(head["subject"] ?? ""), sender.trimmingCharacters(in: CharacterSet(charactersIn: " \"<>")), readable(head, body, deep: 4)?.words ?? "")
}

private func parted(_ data: Data) -> (head: [String: String], body: Data) {
    let gap = data.range(of: Data("\r\n\r\n".utf8)) ?? data.range(of: Data("\n\n".utf8))
    let top = String(decoding: data[..<(gap?.lowerBound ?? data.endIndex)], as: UTF8.self).replacingOccurrences(of: #"\r?\n[ \t]+"#, with: " ", options: .regularExpression)
    var head: [String: String] = [:]
    for line in top.split(whereSeparator: \.isNewline) {
        guard let colon = line.firstIndex(of: ":") else { continue }
        let name = line[..<colon].lowercased()
        if head[name] == nil { head[name] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces) }
    }
    return (head, gap.map { Data(data[$0.upperBound...]) } ?? Data())
}

/// The plain words of a part, or of the best part inside it.
private func readable(_ head: [String: String], _ body: Data, deep: Int) -> (words: String, plain: Bool)? {
    let kind = head["content-type"] ?? "text/plain"
    func setting(_ name: String) -> String? {
        guard let place = kind.range(of: "\\b\(name)=(\"[^\"]+\"|[^;\\s]+)", options: [.regularExpression, .caseInsensitive]) else { return nil }
        return kind[place].dropFirst(name.count + 1).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }
    if kind.lowercased().hasPrefix("multipart/") {
        guard deep > 0, let edge = setting("boundary") else { return nil }
        var found: (words: String, plain: Bool)?, at = body.startIndex
        let mark = Data(("--" + edge).utf8)
        while let start = body[at...].range(of: mark) {
            let next = body[start.upperBound...].range(of: mark)?.lowerBound ?? body.endIndex
            at = next
            var piece = body[start.upperBound..<next]
            if piece.starts(with: Data("--".utf8)) { break }
            while let first = piece.first, first == 13 || first == 10 { piece = piece.dropFirst(); if first == 10 { break } }
            let part = parted(Data(piece))
            guard !(part.head["content-disposition"] ?? "").lowercased().hasPrefix("attachment"), let one = readable(part.head, part.body, deep: deep - 1), !one.words.isEmpty else { continue }
            if one.plain { return one }
            if found == nil { found = one }
        }
        return found
    }
    guard kind.lowercased().hasPrefix("text/") else { return nil }
    var bytes = body
    switch (head["content-transfer-encoding"] ?? "").lowercased() {
    case "base64":
        let clean = body.filter { !($0 == 13 || $0 == 10 || $0 == 32) }
        bytes = Data(base64Encoded: Data(clean.prefix(clean.count / 4 * 4))) ?? Data()
    case "quoted-printable": bytes = unquoted(body)
    default: break
    }
    let text = decoded(bytes, setting("charset") ?? "utf-8")
    return kind.lowercased().hasPrefix("text/html") ? (withoutTags(text), false) : (text, true)
}

private func decoded(_ data: Data, _ charset: String) -> String {
    ["iso-8859-1", "windows-1252", "latin1"].contains(charset.lowercased()) ? String(data: data, encoding: .windowsCP1252) ?? String(decoding: data, as: UTF8.self) : String(decoding: data, as: UTF8.self)
}

private func unquoted(_ data: Data) -> Data {
    let all = [UInt8](data)
    var out = Data(), at = 0
    while at < all.count {
        guard all[at] == 61 else { out.append(all[at]); at += 1; continue }
        if at + 1 < all.count, all[at + 1] == 10 { at += 2; continue }
        if at + 2 < all.count, all[at + 1] == 13 { at += 3; continue }
        if at + 2 < all.count, let byte = UInt8(String(decoding: all[at + 1...at + 2], as: UTF8.self), radix: 16) { out.append(byte); at += 3 } else { out.append(61); at += 1 }
    }
    return out
}

/// Subjects with accents or emoji come as =?UTF-8?B?...?=
private func unwrapped(_ text: String) -> String {
    var text = text.replacingOccurrences(of: #"\?=\s+=\?"#, with: "?==?", options: .regularExpression)
    while let place = text.range(of: #"=\?[^?\s]+\?[bBqQ]\?[^?]*\?="#, options: .regularExpression) {
        let parts = text[place].dropFirst(2).dropLast(2).split(separator: "?", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        let data = parts[1].lowercased() == "b" ? Data(base64Encoded: parts[2]) ?? Data() : unquoted(Data(parts[2].replacingOccurrences(of: "_", with: " ").utf8))
        text.replaceSubrange(place, with: decoded(data, parts[0]).replacingOccurrences(of: "=?", with: "= ?")) // never unwrapped twice
    }
    return text
}

private func withoutTags(_ html: String) -> String {
    var text = html
    for (from, to) in [(#"(?s)<!--.*?-->|<(style|script|head)\b.*?</\1>"#, " "), (#"\s+"#, " "), (#"<(?:br|/p|/div|/tr|/li|/h\d)\b[^>]*>"#, "\n"), (#"<[^>]*>"#, " "), ("&nbsp;|&#160;", " "), ("&#39;|&rsquo;|&apos;", "'"), ("&quot;", "\""), ("&lt;", "<"), ("&gt;", ">"), ("&amp;", "&"), ("[ \\t]+", " ")] {
        text = text.replacingOccurrences(of: from, with: to, options: [.regularExpression, .caseInsensitive])
    }
    return text
}
