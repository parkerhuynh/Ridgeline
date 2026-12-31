import Foundation

/// The top of a request from the page on your phone.
public struct PhoneRequest: Equatable {
    public let method: String, path: String, query: [String: String], headers: [String: String], length: Int

    /// Where the request's own words end and what it carries begins. nil until all of them are here, and .bad when it isn't a request.
    public enum Reading: Equatable { case more, bad, ready(PhoneRequest, Int) }
    public static func read(_ data: Data) -> Reading {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return data.count > 16_384 ? .bad : .more }
        let lines = String(decoding: data[data.startIndex..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count == 3, first[2].hasPrefix("HTTP/1."), let url = URLComponents(string: String(first[1])) else { return .bad }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { return .bad }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        let length = headers["content-length"].map { Int($0) ?? -1 } ?? 0
        guard length >= 0, headers["transfer-encoding"] == nil else { return .bad }
        let query = (url.queryItems ?? []).reduce(into: [String: String]()) { $0[$1.name] = $1.value }
        return .ready(PhoneRequest(method: String(first[0]), path: url.path, query: query, headers: headers, length: length), end.upperBound - data.startIndex)
    }

    /// A place on the screen, from 0 to 1 across and down.
    public var place: CGPoint {
        func part(_ key: String) -> Double { query[key].flatMap(Double.init).flatMap { $0.isFinite ? min(max($0, 0), 1) : nil } ?? 0.5 }
        return CGPoint(x: part("x"), y: part("y"))
    }
}

/// A name from the phone that can only ever be a plain, visible file in the folder it's put in.
public func phoneName(_ said: String?) -> String {
    let name = (said?.removingPercentEncoding ?? "").components(separatedBy: CharacterSet(charactersIn: "/:\\").union(.controlCharacters).union(.newlines)).joined(separator: "-")
    let plain = String(name.drop { $0 == "." || $0.isWhitespace })
    guard !plain.isEmpty else { return "From phone" }
    guard plain.utf8.count > 200 else { return plain }
    let end = (plain as NSString).pathExtension
    return String(plain.prefix(40)) + (end.isEmpty || end.utf8.count > 10 ? "" : "." + end)
}

/// A link when that's all it is. Anything else you send is a note.
public func phoneLink(_ words: String) -> URL? {
    let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !words.contains(where: \.isWhitespace), let url = URL(string: words), ["http", "https"].contains(url.scheme?.lowercased()), url.host?.isEmpty == false else { return nil }
    return url
}
