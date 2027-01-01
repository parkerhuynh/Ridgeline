import Foundation

/// One open page in a browser.
public struct PageTab: Equatable, Sendable {
    public var front: Bool, link: String, title: String
    public init(front: Bool, link: String, title: String) { (self.front, self.link, self.title) = (front, link, title) }
}

/// What a browser said about its tabs: "true, link, title" on each line.
public func pageTabs(_ said: String) -> [PageTab] {
    said.split(whereSeparator: \.isNewline).compactMap { line in
        let part = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        return part.count == 3 ? PageTab(front: part[0] == "true", link: part[1], title: part[2]) : nil
    }
}

private func host(_ link: String) -> String { (URL(string: link)?.host ?? "").lowercased().replacingOccurrences(of: #"^(www|m)\."#, with: "", options: .regularExpression) }

/// The tab that is making the sound. `loud` are the names of the ones the browser marks as playing. Without those it's a page known for videos or music, the one in front first. Nil when there's no telling.
public func playingTab(_ tabs: [PageTab], loud: [String] = [], before: String? = nil) -> PageTab? {
    let marked = tabs.filter { loud.contains($0.title) }
    let places = [#"^youtube\.com/(watch|shorts|live)"#, #"^music\.youtube\.com"#, #"^netflix\.com/watch"#, #"^(open\.)?spotify\.com"#, #"^twitch\.tv/."#, #"^vimeo\.com/."#, #"^soundcloud\.com/."#, #"^music\.apple\.com"#, #"^tv\.apple\.com"#,
                  #"^disneyplus\.com/.*play"#, #"^hulu\.com/watch"#, #"^(play\.)?(hbo)?max\.com"#, #"^primevideo\.com"#, #"^tiktok\.com"#, #"^dailymotion\.com/."#, #"^bandcamp\.com|\.bandcamp\.com"#, #"^podcasts\.apple\.com"#]
    let some = marked.isEmpty ? tabs.filter { tab in
        let place = host(tab.link) + (URL(string: tab.link)?.path ?? "")
        return places.contains { place.range(of: $0, options: .regularExpression) != nil }
    } : marked
    return some.first(where: \.front) ?? some.first { $0.link == before } ?? some.first ?? (tabs.count == 1 ? tabs[0] : nil)
}

/// "(3) Lofi beats - YouTube" is "Lofi beats", from YouTube.
public func pageName(_ title: String, link: String) -> (title: String, site: String) {
    let host = host(link), labels = host.split(separator: ".").map(String.init).filter { $0.count > 2 }
    var words = title.replacingOccurrences(of: #"^\(\d+\+?\)\s*"#, with: "", options: .regularExpression), site = host
    if let cut = words.range(of: #"\s+[-–—|·]\s+(?!.*\s[-–—|·]\s)"#, options: .regularExpression) {
        let end = String(words[cut.upperBound...]), squeezed = end.lowercased().filter { $0.isLetter || $0.isNumber }
        if labels.contains(where: { squeezed.contains($0) || ($0.contains(squeezed) && squeezed.count > 2) }) { (words, site) = (String(words[..<cut.lowerBound]), end) }
    }
    return (words.isEmpty ? title : words, site)
}

/// The biggest picture a page gives for its own icon.
public func pageIcon(_ html: String, at page: URL) -> URL? {
    func value(_ name: String, _ tag: String) -> String? {
        guard let found = tag.range(of: "\\b\(name)\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)", options: [.regularExpression, .caseInsensitive]) else { return nil }
        return tag[found].split(separator: "=", maxSplits: 1).last.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"' \n\t")) }?.replacingOccurrences(of: "&amp;", with: "&")
    }
    var best: (URL, Int)?, rest = html[...]
    while let found = rest.range(of: "<link\\b[^>]*>", options: [.regularExpression, .caseInsensitive]) {
        let tag = String(rest[found])
        rest = rest[found.upperBound...]
        guard let rel = value("rel", tag)?.lowercased().split(separator: " "), rel.contains(where: { ["icon", "apple-touch-icon", "apple-touch-icon-precomposed"].contains($0) }),
              let link = value("href", tag), !link.hasPrefix("data:"), !link.contains(".svg"), let url = URL(string: link, relativeTo: page)?.absoluteURL, url.scheme == "https" else { continue }
        let size = value("sizes", tag).flatMap { Int($0.lowercased().split(separator: "x").first ?? "") } ?? (rel.contains("icon") ? 16 : 120)
        if size > best?.1 ?? 0 { best = (url, size) }
    }
    return best?.0
}
