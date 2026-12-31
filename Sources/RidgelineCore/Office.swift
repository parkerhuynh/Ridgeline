import Foundation

/// The elements of an XML file, one after another, with what's inside each.
private final class Pieces: NSObject, XMLParserDelegate {
    let opened: (String, [String: String]) -> Void, closed: (String, String) -> Void
    private var words = ""
    init(_ data: Data, opened: @escaping (String, [String: String]) -> Void, closed: @escaping (String, String) -> Void) {
        (self.opened, self.closed) = (opened, closed)
        super.init()
        let parser = XMLParser(data: data)
        parser.delegate = self
        parser.parse()
    }
    func parser(_: XMLParser, didStartElement name: String, namespaceURI _: String?, qualifiedName _: String?, attributes: [String: String]) { words = ""; opened(name.components(separatedBy: ":").last!, attributes) }
    func parser(_: XMLParser, foundCharacters more: String) { words += more }
    func parser(_: XMLParser, didEndElement name: String, namespaceURI _: String?, qualifiedName _: String?) { closed(name.components(separatedBy: ":").last!, words); words = "" }
}

/// The rows of one Excel sheet. `strings` and `styles` are the workbook's other two files.
public func rows(sheet: Data, strings: Data, styles: Data) -> [[String]] {
    var shared: [String] = [], one = "", sounding = false
    _ = Pieces(strings, opened: { name, _ in if name == "si" { one = "" }; if name == "rPh" { sounding = true } }, closed: { name, words in
        if name == "t", !sounding { one += words }
        if name == "rPh" { sounding = false }
        if name == "si" { shared.append(one) }
    })
    // Dates are stored as plain numbers. Only the style says which ones are dates.
    var custom: Set<Int> = [], dates: [Bool] = [], inCells = false
    _ = Pieces(styles, opened: { name, about in
        if name == "numFmt", let id = about["numFmtId"].flatMap({ Int($0) }), let code = about["formatCode"] {
            let plain = code.lowercased().replacingOccurrences(of: #""[^"]*"|\[[^\]]*\]|\\."#, with: "", options: .regularExpression)
            if plain.contains(where: { "ymdhs".contains($0) }) { custom.insert(id) }
        }
        if name == "cellXfs" { inCells = true }
        if name == "xf", inCells { let id = about["numFmtId"].flatMap { Int($0) } ?? 0; dates.append((14...22).contains(id) || (45...47).contains(id) || custom.contains(id)) }
    }, closed: { name, _ in if name == "cellXfs" { inCells = false } })

    let day = DateFormatter()
    day.locale = Locale(identifier: "en_US_POSIX")
    day.timeZone = TimeZone(identifier: "UTC")
    var rows: [[String]] = [], row: [String] = [], at = 0, kind = "", style = 0, value = ""
    _ = Pieces(sheet, opened: { name, about in
        if name == "row" { row = []; at = 0; if let n = about["r"].flatMap({ Int($0) }), n < 1_048_577 { while rows.count < n - 1 { rows.append([]) } } }
        if name == "c" {
            (kind, style, value) = (about["t"] ?? "n", about["s"].flatMap { Int($0) } ?? 0, "")
            if let place = about["r"] { at = place.prefix { $0.isLetter }.unicodeScalars.reduce(0) { $0 * 26 + Int($1.value) - 64 } - 1 }
        }
    }, closed: { name, words in
        if name == "v" || (name == "t" && kind == "inlineStr") { value += words }
        if name == "c", at >= 0, at < 16384 {
            while row.count <= at { row.append("") }
            if kind == "s" { value = Int(value).flatMap { shared.indices.contains($0) ? shared[$0] : nil } ?? "" }
            else if kind == "b" { value = value == "1" ? "TRUE" : "FALSE" }
            else if kind == "n", dates.indices.contains(style), dates[style], let number = Double(value) {
                day.dateFormat = number < 1 ? "HH:mm" : number == number.rounded() ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm"
                value = day.string(from: Date(timeIntervalSince1970: ((number - 25569) * 86400).rounded()))
            }
            row[at] = value
            at += 1
        }
        if name == "row" { rows.append(row) }
    })
    let wide = rows.map(\.count).max() ?? 0
    return rows.map { $0 + Array(repeating: "", count: wide - $0.count) }
}

/// Where a book keeps its list of chapters, from META-INF/container.xml.
public func bookList(_ container: Data) -> String? {
    var found: String?
    _ = Pieces(container, opened: { name, about in if name == "rootfile", found == nil { found = about["full-path"] } }, closed: { _, _ in })
    return found
}
/// The chapters of a book in reading order.
public func chapters(_ list: Data) -> [String] {
    var files: [String: String] = [:], order: [String] = []
    _ = Pieces(list, opened: { name, about in
        if name == "item", let id = about["id"], let file = about["href"] { files[id] = file.removingPercentEncoding ?? file }
        if name == "itemref", let id = about["idref"] { order.append(id) }
    }, closed: { _, _ in })
    return order.compactMap { files[$0] }
}

// MARK: Fonts

private extension Data {
    func number(_ at: Int, _ bytes: Int) -> Int? { at >= 0 && at + bytes <= count ? self[startIndex + at..<startIndex + at + bytes].reduce(0) { $0 << 8 | Int($1) } : nil }
    mutating func add(_ value: Int, _ bytes: Int) { for place in (0..<bytes).reversed() { append(UInt8(truncatingIfNeeded: value >> (8 * place))) } }
    mutating func pad() { while count % 4 != 0 { append(0) } }
}

/// A web font (WOFF) from an ordinary one. Each table is squeezed by itself.
public func webFont(_ font: Data) -> Data? {
    guard let flavor = font.number(0, 4), [0x0001_0000, 0x4F54_544F, 0x7472_7565].contains(flavor), let count = font.number(4, 2), count > 0 else { return nil }
    var list = Data(), body = Data(), whole = 12 + 16 * count
    for n in 0..<count {
        let at = 12 + 16 * n
        guard let tag = font.number(at, 4), let sum = font.number(at + 4, 4), let start = font.number(at + 8, 4), let length = font.number(at + 12, 4), start + length <= font.count else { return nil }
        let plain = font.subdata(in: font.startIndex + start..<font.startIndex + start + length)
        var packed = plain
        if let small = squeeze(plain), small.count < length { packed = small }
        for value in [tag, 44 + 20 * count + body.count, packed.count, length, sum] { list.add(value, 4) }
        body.append(packed)
        body.pad()
        whole += (length + 3) / 4 * 4
    }
    var out = Data("wOFF".utf8)
    out.add(flavor, 4); out.add(44 + list.count + body.count, 4); out.add(count, 2); out.add(0, 2); out.add(whole, 4); out.add(1, 2); out.add(0, 2)
    for _ in 0..<5 { out.add(0, 4) }
    return out + list + body
}

/// The ordinary font inside a WOFF.
public func plainFont(_ web: Data) -> Data? {
    guard web.prefix(4) == Data("wOFF".utf8), let flavor = web.number(4, 4), let count = web.number(12, 2), count > 0, 44 + 20 * count <= web.count else { return nil }
    var list = Data(), body = Data(), power = 1, log = 0
    while power * 2 <= count { power *= 2; log += 1 }
    for n in 0..<count {
        let at = 44 + 20 * n
        guard let tag = web.number(at, 4), let start = web.number(at + 4, 4), let packed = web.number(at + 8, 4), let length = web.number(at + 12, 4), let sum = web.number(at + 16, 4), start + packed <= web.count else { return nil }
        let bytes = web.subdata(in: web.startIndex + start..<web.startIndex + start + packed)
        guard let table = packed < length ? expand(bytes) : bytes, table.count == length else { return nil }
        for value in [tag, sum, 12 + 16 * count + body.count, length] { list.add(value, 4) }
        body.append(table)
        body.pad()
    }
    var out = Data()
    out.add(flavor, 4); out.add(count, 2); out.add(power * 16, 2); out.add(log, 2); out.add(count * 16 - power * 16, 2)
    return out + list + body
}

/// zlib's wrapper around what Foundation makes: two bytes in front and a check at the end.
private func squeeze(_ data: Data) -> Data? {
    guard !data.isEmpty, let small = try? (data as NSData).compressed(using: .zlib) as Data else { return nil }
    var a = 1, b = 0
    for byte in data { a = (a + Int(byte)) % 65521; b = (b + a) % 65521 }
    var out = Data([0x78, 0x9C]) + small
    out.add(b << 16 | a, 4)
    return out
}
private func expand(_ data: Data) -> Data? { data.count > 6 ? try? (data.dropFirst(2).dropLast(4) as NSData).decompressed(using: .zlib) as Data : nil }
