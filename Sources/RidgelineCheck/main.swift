import CoreGraphics
import Foundation
import RidgelineCore

func check(_ ok: Bool, _ what: String) {
    guard ok else { print("FAILED: \(what)"); exit(1) }
}

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
}

let sunrise = at(29, 7, 20), sunset = at(29, 17)
for (hour, minute, want) in [(3, 0, Sky.night), (6, 34, .night), (6, 36, .dawn), (8, 19, .dawn), (8, 21, .day), (12, 0, .day), (16, 1, .dusk), (17, 44, .dusk), (17, 46, .night)] {
    check(sky(at: at(29, hour, minute), sunrise: sunrise, sunset: sunset) == want, "sky at \(hour):\(minute)")
}
check(rain(63) == (true, false) && rain(95) == (true, true) && rain(73) == (false, false) && rain(3) == (false, false), "rain codes")
let full = moonPhase(Date(timeIntervalSince1970: 1_798_075_680)), new = moonPhase(Date(timeIntervalSince1970: 1_799_353_440)) // 24 December 2026 and 7 January 2027
check(abs(full - 0.5) < 0.03 && min(new, 1 - new) < 0.03, "moon phases: \(full) \(new)")
check(isNewer("0.10.0", than: "0.9.1") && !isNewer("0.3.0", than: "0.3.0") && !isNewer("1.0.0-beta", than: "0.1.0"), "versions")
check(isSnow(73) && isSnow(85) && !isSnow(61) && !isSnow(80), "snow codes")

check(abs(ridgeHeight(0.3, seed: 2) - ridgeHeight(1.3, seed: 2)) < 1e-9, "drawn ridges repeat without a seam")
check(summit == 800 && Peak.allCases.allSatisfy { $0.edge.count == 181 } && ridgeY(4) == (ridgeHeights[0] + ridgeHeights[1]) / 2 && ridgeY(9999) == ridgeHeights[180], "ridge line")
check(dayProgress(at(29, 15), from: 7, to: 23, calendar: calendar) == 0.5, "middle of the day")
check(dayProgress(at(29, 6), from: 7, to: 23, calendar: calendar) == nil, "before the day starts")

func climb(_ day: Int, _ hour: Int, _ pace: Pace) -> Double { climbed(at(day, hour), pace: pace, from: 7, to: 23, calendar: calendar) }
check(climb(29, 15, .day) == 0.5 && climb(29, 5, .day) == 0 && climb(29, 23, .day) == 1, "climbing in a day")
check(climb(28, 7, .week) == 0 && climb(29, 15, .week) == 1.5 / 7 && climb(27, 23, .week) == 1, "climbing in a week, from Monday") // the 28th is a Monday
check(climb(1, 6, .month) == 0 && climb(31, 23, .month) == 1, "climbing in a month")

let area = CGRect(x: 100, y: 25, width: 1500, height: 900), loose = CGRect(x: 300, y: 200, width: 600, height: 400) // a screen beside another, under a menu bar
func snapped(_ snap: Snap, _ step: Int = 0) -> [CGFloat] { snap.frame(for: loose, in: area, step: step).map { [$0.minX, $0.minY, $0.width, $0.height] } ?? [] }
check(snapped(.leftHalf) == [100, 25, 750, 900] && snapped(.leftHalf, 1) == [100, 25, 1000, 900] && snapped(.leftHalf, 2) == [100, 25, 500, 900] && snapped(.leftHalf, 3) == snapped(.leftHalf), "left half, and repeats")
check(snapped(.rightHalf, 1) == [600, 25, 1000, 900] && snapped(.bottomHalf) == [100, 475, 1500, 450], "right two thirds, bottom half")
check(snapped(.topRight) == [850, 25, 750, 450] && snapped(.bottomLeft, 2) == [100, 475, 500, 450], "corners")
check(snapped(.firstThird, 1) == snapped(.centerThird) && snapped(.lastThird) == [1100, 25, 500, 900] && snapped(.lastThird, 2) == snapped(.firstThird), "thirds walk across")
check(snapped(.firstTwoThirds, 1) == snapped(.lastTwoThirds) && snapped(.centerTwoThirds) == [350, 25, 1000, 900], "two thirds")
check(snapped(.center) == [550, 275, 600, 400] && snapped(.maximizeHeight) == [300, 25, 600, 900] && snapped(.restore).isEmpty, "center, full height, restore")
check(snapped(.larger) == [285, 185, 630, 430] && snapped(.smaller) == [315, 215, 570, 370], "larger and smaller")
let half = Snap.leftHalf.frame(for: loose, in: area)!
check(Snap.smaller.frame(for: half, in: area) == CGRect(x: 100, y: 25, width: 720, height: 900), "edges stay put")
check(Snap.smaller.frame(for: area, in: area) == area.insetBy(dx: 15, dy: 15) && Snap.larger.frame(for: area, in: area) == area, "a full window shrinks from every side")
let tiny = CGRect(x: 300, y: 200, width: 380, height: 230)
check(Snap.smaller.frame(for: tiny, in: area) == tiny, "smallest size")
let tall = CGRect(x: 0, y: 0, width: 900, height: 1500)
check(Snap.firstThird.frame(for: loose, in: tall) == CGRect(x: 0, y: 0, width: 900, height: 500), "rows on an upright screen")

let screen = CGRect(x: 0, y: 0, width: 1500, height: 900)
for (x, y, want) in [(0, 450, Snap.leftHalf), (1499, 450, .rightHalf), (0, 100, .topHalf), (1499, 800, .bottomHalf), (0, 0, .topLeft), (1490, 890, .bottomRight), (750, 0, .maximize), (200, 899, .firstThird), (750, 899, .centerThird), (1300, 899, .lastThird)] {
    check(snapArea(at: CGPoint(x: x, y: y), on: screen) == want, "dragging to \(x), \(y)")
}
check(snapArea(at: CGPoint(x: 750, y: 450), on: screen) == nil && snapArea(at: CGPoint(x: -400, y: 450), on: screen) == nil, "nowhere near an edge")
check(snapArea(at: CGPoint(x: 750, y: 899), on: screen, before: .lastThird) == .lastTwoThirds, "a third, then the middle")

// a grey tile with a white square on it, then the same square on a blue tile
func icon(_ tile: [UInt8]) -> [UInt8] {
    (0..<64 * 64).flatMap { i -> [UInt8] in
        let far = max(abs(i % 64 - 32), abs(i / 64 - 32))
        return far > 26 ? [0, 0, 0, 0] : far < 10 ? [255, 255, 255, 255] : tile
    }
}
var dark = icon([48, 50, 54, 255]), blue = icon([20, 90, 230, 255]), whole = [UInt8](repeating: 255, count: 64 * 64 * 4)
for i in 0..<64 * 64 where blue[i * 4] == 20 { blue[i * 4 + 1] = UInt8(60 + i / 64) } // a tile that gets lighter toward the bottom
makeGlass(&dark, side: 64); makeGlass(&blue, side: 64); makeGlass(&whole, side: 64)
for one in [dark, blue] { check(one[(32 * 64 + 32) * 4 + 3] > 230 && one[(32 * 64 + 32) * 4] > 220 && one[(32 * 64 + 23) * 4 + 3] > 200 && one[(32 * 64 + 50) * 4 + 3] == 0 && one[(50 * 64 + 32) * 4 + 3] == 0 && one[3] == 0, "only the picture is left") }
check(whole[(32 * 64 + 32) * 4 + 3] > 40, "an icon that is all picture stays")
var folder = icon([48, 50, 54, 255])
makeGlass(&folder, side: 64, tile: false)
check(folder[(32 * 64 + 50) * 4 + 3] > 40 && folder[3] == 0, "a folder keeps its body")
let small = iconFit(dark, side: 64)!, big = iconFit(whole, side: 64)!
check(abs(small.box.width * small.scale - big.box.width * big.scale) < 1.5, "icons look the same size")
check(inOrder(["a", "b", "c", "d"], saved: ["c", "x", "a"]) == ["c", "d", "a", "b"] && inOrder(["a", "b"], saved: []) == ["a", "b"], "the dock keeps your order")
func moment(_ year: Int, _ month: Int, _ day: Int, _ hour: Int) -> Date { Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }
check(isNewYear(moment(2026, 12, 31, 18)) && isNewYear(moment(2027, 1, 1, 2)) && !isNewYear(moment(2026, 12, 31, 12)) && !isNewYear(moment(2027, 1, 1, 9)), "New Year's fireworks")
check(rise(0) == 1 && rise(130) == 0 && rise(-65) == rise(65), "the dock's peak")

let names = ["Keypodium", "The Podium", "Podium", "Safari"]
check(rank("pod", in: names) == [2, 1, 0], "launcher order")
check(rank("  ", in: names).isEmpty, "empty search")

let ms = { (d: Date) in d.timeIntervalSince1970 * 1000 }
let json = """
{"version":1,"unknown":{"x":[1]},"settings":{"weeklyGoal":10,"cats":[]},
 "tasks":[{"title":"Late","date":"2026-12-28","time":"","done":false},{"title":"Drill","date":"2026-12-29","time":"15:30"},
          {"title":"Done","date":"2026-12-29","done":true},{"title":"Later","date":"2027-01-03"},{"title":"Someday","date":""}],
 "sessions":[{"cat":"debate","start":\(ms(at(28, 9))),"end":\(ms(at(28, 11)))},{"cat":"debate","start":\(ms(at(27, 9))),"end":\(ms(at(27, 11)))},{"cat":"school","start":\(ms(at(29, 9))),"end":\(ms(at(29, 10)))}],
 "tourns":[{"name":"Past","date":"2026-12-01"},{"name":"Far","date":"2027-02-01"},{"name":"Next","date":"2027-01-10"}],
 "timer":{"start":\(ms(at(29, 12))),"label":"Cards","cat":"debate","taskId":null}}
"""
guard let podium = Podium(json: Data(json.utf8), now: at(29, 13), calendar: calendar) else { check(false, "reading Podium"); exit(1) }
check(podium.tournament == "Next" && podium.daysAway == 12, "next tournament")
check(podium.hours == 2 && podium.goal == 10, "debate hours since Monday")
check(podium.tasks == ["Late", "Drill"], "tasks: \(podium.tasks)")
check(podium.timed.map(\.title) == ["Drill"] && podium.timed[0].date == at(29, 15, 30), "timed tasks")
check(podium.focusStart == at(29, 12) && podium.focusLabel == "Cards", "running timer")
check(Podium(json: Data("{}".utf8))?.focusStart == nil, "empty Podium")
check(Podium(json: Data("{".utf8)) == nil, "half-written file")

let limits = ClaudeLimits(json: Data(#"{"model":{"id":"x"},"rate_limits":{"five_hour":{"used_percentage":38.5,"resets_at":1000}}}"#.utf8))
check(limits?.session?.used(at: Date(timeIntervalSince1970: 999)) == 38.5 && limits?.session?.used(at: Date(timeIntervalSince1970: 1001)) == 0 && limits?.week == nil, "Claude limits")
check(ClaudeLimits(json: Data(#"{"rate_limits":{}}"#.utf8)) == nil && ClaudeLimits(json: Data("{}".utf8)) == nil, "no Claude limits yet")
let lyrics = lyricLines("[ar:Someone]\n[00:12.50] First\nplain\n[01:02.00]")
check(lyrics.map(\.at) == [12.5, 62] && lyrics.map(\.words) == ["First", ""], "lyrics")
let order: [Sky] = chosen("Night,Nowhere,Dawn,Night")
check(order == [.night, .dawn], "chosen order")
check(clockText(494) == "8:14" && clockText(0.2) == "0:01" && clockText(-3) == "0:00" && clockText(3661) == "1:01:01", "countdown")
let image = try! PropertyListSerialization.data(fromPropertyList: ["system-entities": [["dev-entry": "/dev/disk4"], ["dev-entry": "/dev/disk4s1", "mount-point": "/Volumes/App"]]], format: .xml, options: 0)
check(mountPoint(image) == "/Volumes/App" && mountPoint(Data()) == nil, "where a disk image went")

check(conversions(["HEIC", "png"], media: true).first == "jpg" && !conversions(["jpeg"], media: true).contains("jpg"), "photos")
check(conversions(["mp3", "png"], media: true) == ["zip"] && conversions(["xyz"], media: false) == ["zip"] && conversions(["zip"], media: true) == ["7z", "tgz"], "mixed files and archives")
check(!conversions(["wav"], media: false).contains("mp3") && conversions([], media: true).isEmpty, "sound without the converter")
let table = "a,\"b, c\"\r\n\"say \"\"hi\"\"\",\n"
check(rows(csv: table) == [["a", "b, c"], ["say \"hi\"", ""]] && rows(csv: csv(rows(csv: table))) == rows(csv: table), "tables")
let morning = at(30, 7)
check(warmth(at: at(29, 12), sunrise: at(29, 7), sunset: at(29, 17)) == 0 && warmth(at: at(29, 22), sunrise: at(29, 7), sunset: at(29, 17)) == 1, "warm at night, not at noon")
check(warmth(at: at(29, 17, 15), sunrise: morning, sunset: at(29, 17)) == 0.5 && warmth(at: at(30, 3), sunrise: at(30, 7), sunset: at(30, 17)) == 1, "warmer after sunset and past midnight")
check(isBlocked("https://www.youtube.com/watch?v=1", by: "reddit.com, https://www.youtube.com/") && !isBlocked("https://notyoutube.com", by: "youtube.com") && siteNames("you, x.com") == ["x.com"], "blocked sites")
check(cleanLink("https://a.com/b?utm_source=x&id=2") == "https://a.com/b?id=2" && cleanLink("https://a.com/b?id=2") == nil && cleanLink("https://youtu.be/q?si=z") == "https://youtu.be/q" && cleanLink("see https://a.com?utm_a=1") == nil, "links")
let long = String(repeating: "é", count: 200)
check(messageWords(Data("..NSString".utf8) + [1, 0x94, 0x84, 1, 0x2B, 5] + Data("Hello...".utf8)) == "Hello", "a short message")
check(messageWords(Data("NSString".utf8) + [1, 0x2B, 0x81, 0x90, 1] + Data(long.utf8)) == long && messageWords(Data("NSString+".utf8)) == nil && messageWords(Data("NSString+zz".utf8)) == nil, "a long message, and broken ones")
let use = appUse("  1.5  2048 /Applications/A B.app/Contents/MacOS/A\n 3.0 1024 /Applications/A B.app/Contents/Frameworks/H.app/Contents/MacOS/H\n 9 1 /usr/bin/x\n0.0 10 /Applications/C.app/Contents/MacOS/C")
check(use == [AppUse(path: "/Applications/A B.app", cpu: 4.5, bytes: 3072 * 1024), AppUse(path: "/Applications/C.app", cpu: 0, bytes: 10240)], "what apps use")
var sundays = calendar
sundays.firstWeekday = 1
let grid = monthGrid(at(29, 12), calendar: sundays) // December 2026 starts on a Tuesday
check(grid.count == 5 && grid[0][1] == nil && grid[0][2] == 1 && grid[4][4] == 31 && grid[4][5] == nil && grid.allSatisfy { $0.count == 7 }, "a month")
check(callLink("Join: https://us02web.zoom.us/j/123?pwd=a.") == URL(string: "https://us02web.zoom.us/j/123?pwd=a") && callLink("https://example.com") == nil, "call links")
check(podium.finished == 1 && podium.finishedToday == 1 && podium.week[0] == 2, "finished tasks and hours by day")

func dressed(_ y: Int, _ m: Int, _ d: Int) -> Season? { season(calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 21))!, calendar: calendar) }
check(dressed(2026, 12, 31) == .newYear && dressed(2026, 12, 25) == .christmas && dressed(2027, 7, 4) == .fourth && dressed(2027, 11, 25) == .thanksgiving && dressed(2027, 11, 24) == .thanksgiving && dressed(2027, 11, 28) == nil, "holidays")
check(dressed(2027, 2, 6) == .lunar && dressed(2027, 2, 5) == nil && dressed(2027, 10, 29) == .diwali && dressed(2027, 10, 31) == .halloween && dressed(2027, 6, 1) == nil, "holidays that follow the moon")
check(answer("12*(3+4)") == "84" && answer("15% of 80") == "12" && answer("2^3^2") == "512" && answer("-2+5") == "3" && answer("10 / 4") == "2.5", "sums: \(answer("12*(3+4)") ?? "nil")")
check(answer("1/0") == nil && answer("2026") == nil && answer("3 +") == nil && answer("((") == nil && answer("a-1") == nil && answer("1.2.3+1") == nil, "not sums")
check(answer("10 km in miles") == "6.2137 miles" && answer("72 f to c") == "22.2222 c" && answer("3 kg in miles") == nil, "units")
let cast = newestRelease(Data("""
<rss xmlns:sparkle="s"><channel><item><sparkle:version>90</sparkle:version><sparkle:shortVersionString>1.9</sparkle:shortVersionString><enclosure url="https://a.com/1.dmg"/></item>
<item><enclosure url="https://a.com/2.dmg" sparkle:version="100" sparkle:shortVersionString="1.10"/><sparkle:deltas><enclosure url="https://a.com/d" sparkle:deltaFrom="90" sparkle:version="100"/></sparkle:deltas></item>
<item><sparkle:channel>beta</sparkle:channel><sparkle:version>200</sparkle:version><enclosure url="https://a.com/3.dmg"/></item></channel></rss>
""".utf8))
check(cast == Release(build: "100", version: "1.10", file: URL(string: "https://a.com/2.dmg")) && newestRelease(Data("nope".utf8)) == nil, "appcast: \(String(describing: cast))")
check(isLater("1.10", than: "1.9") && !isLater("2.0", than: "2") && !isLater("1.9 (4)", than: "1.9.4"), "versions")
let board = games(Data(#"{"events":[{"id":"1","date":"2026-12-31T03:00Z","competitions":[{"competitors":[{"homeAway":"home","score":"99","team":{"displayName":"Los Angeles Lakers","abbreviation":"LAL"}},{"homeAway":"away","score":"101","team":{"displayName":"Golden State Warriors","abbreviation":"GS"}}],"status":{"type":{"state":"in","shortDetail":"4th 2:10"}}}]}]}"#.utf8))
check(board.first?.line == "GS 101  LAL 99" && board[0].state == .live && board[0].has(["warriors"]) && !board[0].has(["Celtics"]) && board[0].date < .distantFuture && games(Data()).isEmpty, "scores")
let noon = Date(timeIntervalSinceReferenceDate: 0)
check(rainNews([0, 0, 0.4, 0.4], from: noon, now: noon.addingTimeInterval(600))?.words == "Rain in 20 minutes" && rainNews([1, 1, 0], from: noon, now: noon)?.starts == false && rainNews([0, 0, 0], from: noon, now: noon) == nil && rainNews([], from: noon, now: noon) == nil, "rain on the way")
check(Checkup().verdict.fix == .turnOn && Checkup(signal: -50).verdict.fix == .restart && Checkup(signal: -50, router: 3, internet: 20, names: 10).verdict.words == "Everything looks good." && Checkup(signal: -50, router: 3, signIn: true).verdict.fix == .signIn && Checkup(signal: -80, router: 3, internet: 20, names: 9).verdict.fix == .move, "Wi-Fi verdicts")
let ping = pinged("5 packets transmitted, 4 packets received, 20.0% packet loss\nround-trip min/avg/max/stddev = 2.1/3.5/6.0/1.2 ms")
check(ping.time == 3.5 && ping.lost == 0.2 && pinged("").lost == 1, "ping")
check(captured("essay outline friday 4pm").title == "essay outline" && captured("call mom at 3:30 pm").date != nil && captured("call mom at 3:30 pm").title == "call mom" && captured("buy 3 eggs tomorrow").date == nil && captured("read").title == "read", "capture: \(captured("essay outline friday 4pm"))")
let dueNote = captured("essay is due January 8 at 11:59 PM"), dueParts = dueNote.date.map { Calendar.current.dateComponents([.month, .day, .hour, .minute], from: $0) }
check(dueNote.title == "essay" && dueParts?.month == 1 && dueParts?.day == 8 && dueParts?.hour == 23 && dueParts?.minute == 59, "capture with due: \(dueNote)")
let pages = pageTabs("false\thttps://www.youtube.com/watch?v=1\t(3) Lofi beats - YouTube\ntrue\thttps://mail.google.com/\tInbox\nfalse\thttps://www.youtube.com/watch?v=2\tCats - YouTube\n")
check(pages.count == 3 && playingTab(pages)?.link.hasSuffix("1") == true && playingTab(pages, before: pages[2].link) == pages[2] && playingTab(pages, loud: ["Inbox"]) == pages[1] && playingTab([pages[1]]) == pages[1] && playingTab([pages[1], pages[1]]) == nil, "playing tab")
let named = [("(3) Lofi beats - YouTube", "https://www.youtube.com/watch"), ("Song - Band - YouTube Music", "https://music.youtube.com/"), ("A - B", "https://example.com/"), ("YouTube", "https://m.youtube.com/")].map { pageName($0.0, link: $0.1) }
check(named.map(\.title) == ["Lofi beats", "Song - Band", "A - B", "YouTube"] && named.map(\.site) == ["YouTube", "YouTube Music", "example.com", "youtube.com"], "page names: \(named)")
check(pageIcon("<link rel=\"icon\" href=\"/a.png\" sizes=\"32x32\"><LINK rel='icon' href='//x.com/b.png?a=1&amp;b=2' sizes='144x144'><link rel=stylesheet href=/c.css>", at: URL(string: "https://x.com/")!)?.absoluteString == "https://x.com/b.png?a=1&b=2" && pageIcon("<p>", at: URL(string: "https://x.com/")!) == nil, "page icon")
check(switchedOff("disabled services = {\n\t\t\"com.a.b\" => disabled\n\t\t\"com.c\" => enabled\n\t\t\"com.d\" => true\n}") == ["com.a.b", "com.d"], "startup")
let cells = rows(sheet: Data(#"<worksheet><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c><c r="C1" t="inlineStr"><is><t>x</t></is></c></row><row r="3"><c r="B3" s="1"><v>46386</v></c><c r="C3"><v>2.5</v></c></row></sheetData></worksheet>"#.utf8),
                 strings: Data("<sst><si><r><t>Hel</t></r><r><t>lo</t></r></si></sst>".utf8), styles: Data(#"<styleSheet><cellXfs><xf numFmtId="0"/><xf numFmtId="14"/></cellXfs></styleSheet>"#.utf8))
check(cells == [["Hello", "", "x"], ["", "", ""], ["", "2026-12-30", "2.5"]], "Excel: \(cells)")
check(chapters(Data(#"<package><manifest><item id="a" href="one%20a.xhtml"/><item id="b" href="b.xhtml"/></manifest><spine><itemref idref="b"/><itemref idref="a"/></spine></package>"#.utf8)) == ["b.xhtml", "one a.xhtml"] && bookList(Data(#"<container><rootfiles><rootfile full-path="OEBPS/c.opf"/></rootfiles></container>"#.utf8)) == "OEBPS/c.opf", "a book's chapters")
var font = Data([0, 1, 0, 0, 0, 1, 0, 16, 0, 0, 0, 0]) + Data("test".utf8) + Data([0, 0, 0, 9, 0, 0, 0, 28, 0, 0, 0, 200]) + Data(repeating: 7, count: 200)
check(webFont(font).flatMap(plainFont) == font && (webFont(font)?.count ?? 999) < font.count && webFont(Data([1])) == nil && plainFont(Data("wOFF".utf8)) == nil, "web fonts")
check(conversions(["pptx"], media: true).prefix(1) == ["pdf"] && conversions(["xlsx"], media: true).first == "csv" && conversions(["epub"], media: true).contains("txt"), "office files, books and fonts")
let inFolder: Set = ["a.txt", "a 2.txt", "b copy.txt", "My.app", ".zshrc", "c"]
check(freeName("new.txt", taken: inFolder.contains) == "new.txt" && freeName("a.txt", taken: inFolder.contains) == "a 3.txt" && freeName("b.txt", copy: true, taken: inFolder.contains) == "b copy 2.txt" && freeName("a.txt", copy: true, taken: inFolder.contains) == "a copy.txt" && freeName("My.app", folder: true, taken: inFolder.contains) == "My.app 2" && freeName(".zshrc", taken: inFolder.contains) == ".zshrc 2" && freeName("c", taken: inFolder.contains) == "c 2", "free names")
func at(_ path: String) -> URL { URL(fileURLWithPath: path) }
check(!fits(at("/a/b"), in: at("/a/b")) && !fits(at("/a/b"), in: at("/a/b/c")) && fits(at("/a/b"), in: at("/a/bc")) && fits(at("/a/b"), in: at("/a")), "a folder can't go inside itself")
let kept = keysKept(in: ["KeyboardShortcuts_open": #"{"carbonModifiers":6144,"carbonKeyCode":35}"#, "leftHalf": ["keyCode": 123, "modifierFlags": 786_432], "name": "x", "n": 4])
check(kept.count == 2 && kept.contains { $0.same(Keys(35, "P")) } && kept.contains { $0.same(Keys(123, "←")) }, "another app's shortcuts: \(kept)")
let trashStore = (try? NSData(data: Data(base64Encoded: "7dlBSsNAGMXxN2nEgArxBtm4tegJQulGEBeKB7DqrlJpE3CZnWftLfzqPLFIBbfS/w9mXvLNhITMIoGRlCb904VU6bvVx9G9S82RssI5ipZiXAAA4N8b5ag23/uz+O6f8EqAvZPK6d10kn/yf58UrXUOOZPrhbPcmltvHbfOIWdyvXCWzspZOxtn6xxy+iFT8fXwzsrpO6fG2bLAAAAAAAAA2FubPYBDPajRpc7V6U3d1XzxOJsvZtq95f9j9ms3u+5X3TJGTnWvlZ61jH6slzga61brOOvjbP1Z3XX9ja8/iBFXWRgAAAAAAAAAAAAAAP7iAw==")!).decompressed(using: .zlib)) as Data? ?? Data() // a real one, packed
check(trashedFrom(trashStore) == ["a 2.txt": "Users/me/Résumés/a.txt"] && trashedFrom(Data()).isEmpty && trashedFrom(trashStore.prefix(4500)).isEmpty, "where the Trash's things came from")
check(serverAddress("nas/Music")?.absoluteString == "smb://nas/Music" && serverAddress("\\\\pc\\My Files")?.absoluteString == "smb://pc/My%20Files" && serverAddress("file:///etc") == nil && serverAddress(" ") == nil, "server addresses")
let windows = finderWindows("S\tfile:///tmp/a%20b/c.txt\nW\tfile:///tmp/a%20b/\r\nW\tmissing value\n")
check(windows.folders.map(\.path) == ["/tmp/a b"] && windows.picked.map(\.path) == ["/tmp/a b/c.txt"] && finderWindows("").folders.isEmpty, "Finder's windows: \(windows)")
// the real sky: from Greenwich on 1 January 2000 at noon the sky's own clock reads 280.46 degrees
let y2k = Date(timeIntervalSince1970: 946_728_000)
check(abs(Heavens.sidereal(y2k, longitude: 0) - 280.46) < 0.01 && abs(Heavens.sidereal(y2k, longitude: 90) - 10.46) < 0.01, "star time")
let orion = Heavens.place(ra: 83.82, de: -5.39, sidereal: 83.82, latitude: 40) // due south at its highest, 44.6 degrees up
check(orion.map { abs($0.x - 720) < 0.1 && $0.y < 335 && $0.y > 200 } == true, "Orion stands in the south: \(String(describing: orion))")
check(Heavens.place(ra: 83.82, de: -5.39, sidereal: 263.82, latitude: 40) == nil && Heavens.place(ra: 83.82, de: 89, sidereal: 0, latitude: -40) == nil, "stars that are down")
check((Heavens.place(ra: 100, de: -5, sidereal: 83.82, latitude: 40)?.x ?? 0) < 720 && (Heavens.place(ra: 100, de: -5, sidereal: 83.82, latitude: -40)?.x ?? 0) > 720, "east is left when you look south, right when you look north")
let sample = Heavens("# note\n101.29 -16.72 -1.4 0.0\n\nOrion|1.0,2.0 3.0,4.0;5.0,6.0 7.0,8.0\n")
check(sample.stars.count == 1 && sample.stars[0].bright == -1.4 && sample.figures.first?.name == "Orion" && sample.figures[0].lines.count == 2, "the star list")
check(lastLight(sunset, sunset: sunset) == 0.8 && lastLight(at(29, 12), sunset: sunset) == nil && blend([(0, [0, 10]), (1, [10, 20])], 0.5) == [5, 15] && blend([(0.2, [1]), (0.4, [2])], 0) == [1], "last light")
check(gust(-1) == 0 && gust(99) == 1 && pulled(0) == 0 && pulled(14 + 25 * 4.4) == 25 && pulled(9999) == 60, "wind, and pulling out a timer")
check(shortcut("N", modifiers: 0) == "⌘N" && shortcut("S", modifiers: 7) == "⌃⌥⇧⌘S" && shortcut("F5", modifiers: 8) == "F5", "writing shortcuts")
let list = Data(#"{"_rev":4,"keep":{"x":[1.5]},"settings":{"cats":[{"id":"debate"},{"id":"school"}]},"tasks":[{"id":"a","title":"Later","date":"2027-03-01","done":false},{"id":"b","title":"Any","date":"","done":false,"created":2},{"id":"c","title":"Soon","date":"2026-12-29","time":"15:30","done":false,"notes":"n"},{"id":"d","title":"Old","done":true}]}"#.utf8)
check(Podium(json: list)?.todos.map(\.id) == ["c", "a", "b"] && Podium(json: list)?.todos.map(\.timed) == [true, false, false], "to-dos in order: \(Podium(json: list)?.todos ?? [])")
let state = try! JSONSerialization.jsonObject(with: list) as! [String: Any]
func after(_ edit: PodiumEdit) -> Data { try! JSONSerialization.data(withJSONObject: edit.apply(to: state) ?? [:]) }
check(Podium(json: after(.done("c", true)))?.todos.map(\.id) == ["a", "b"], "a checked to-do leaves")
check(Podium(json: after(.add(id: "e", title: "New", date: "2026-12-28", time: "")))?.todos.first?.title == "New", "an added to-do")
check((PodiumEdit.done("c", true).apply(to: state)?["keep"] as? [String: [Double]]) == ["x": [1.5]] && (PodiumEdit.done("c", true).apply(to: state)?["tasks"] as? [[String: Any]])?[2]["notes"] as? String == "n", "the rest of Podium's state stays")
check(PodiumEdit.done("gone", true).apply(to: state) == nil && PodiumEdit.done("c", true).apply(to: [:]) == nil, "nothing to change")
let told = news("- First\n\n**The climber**\n- He waves.\n- He sits.\n\nRidgeline updates itself.\n")
check(told.map(\.title) == ["", "The climber"] && told.last?.lines == ["He waves.", "He sits."], "what's new, without the download line")
let wants = ClaudeAsk(Data(#"{"hook_event_name":"PermissionRequest","tool_name":"Bash","cwd":"/Users/x/chem-notes","tool_input":{"command":"npm test","description":"Runs the tests"}}"#.utf8))
check(wants?.question == "Can Claude run this?" && wants?.detail == "npm test" && wants?.project == "chem-notes" && wants?.about == "Runs the tests", "what Claude asks")
check(ClaudeAsk(Data(#"{"hook_event_name":"PermissionRequest","tool_name":"ExitPlanMode"}"#.utf8)) == nil && ClaudeAsk(Data("{}".utf8)) == nil, "what Claude has to ask itself")
let theirs: [String: Any] = ["model": "x", "hooks": ["Stop": [["hooks": [["type": "command", "command": "mine"]]]]]]
let both = hooked(theirs, "Stop", "ours", on: true, timeout: 5), again = hooked(both, "Stop", "ours", on: true, timeout: 5)
check(((both["hooks"] as? [String: Any])?["Stop"] as? [Any])?.count == 2 && NSDictionary(dictionary: both).isEqual(to: again) && NSDictionary(dictionary: hooked(both, "Stop", "ours", on: false, timeout: 5)).isEqual(to: theirs), "Claude Code's other hooks stay")
let press = Keys(18, Keys.control | Keys.shift, "1,")
check(Keys(text: press.text) == press && press.shown == "⌃⇧1," && press.words == "Control Shift 1," && Keys(text: "1,2") == nil && Keys(text: "a,1,B") == nil, "keeping a shortcut")
check(Keys(45, "N").works && !Keys(45, Keys.shift, "N").works && Keys(96, 0, "F5").works && !Keys(3, 0, "F").works, "what can be a shortcut")

// voice typing
check(tidied("um so I I think, uh, the the plan is very very good . new\n line") == "So I think the plan is very very good. new\nLine", "tidied: \(tidied("um so I I think, uh, the the plan is very very good . new\n line"))")
check(tidied("call five five five") == "Call five five five" && tidied(" um. ") == "" && tidied("the umbrella is a hummer") == "The umbrella is a hummer", "words that only look like ums stay")
check(isFaithful("Let's meet Wednesday at three.", to: "let's meet Tuesday no wait Wednesday at three") && !isFaithful("Paris is the capital of France.", to: "what is the capital of France") && !isFaithful("I do want it", to: "I do not want it") && !isFaithful("", to: "hi"), "a cleaned-up version says the same")
// due dates; the email was sent on Tuesday 29 December 2026, however long ago that is now
func due(_ subject: String, _ body: String) -> [(title: String, date: Date, timed: Bool)] { deadlines(subject: subject, body: body, sent: at(29, 10), calendar: calendar) }
func jan(_ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))! }
let essay = due("Re: History essay", "Hi all,\nThe essay is due January 8 at 11:59 PM.\nThanks\nOn Mon, someone wrote:\nThe old one was due January 4.")
check(essay.count == 1 && essay[0].title == "History essay" && essay[0].timed && essay[0].date == jan(8, 23, 59), "an essay: \(essay)")
let friday = due("Lab", "Please turn it in by Friday."), tomorrow = due("RSVP by tomorrow", "")
check(friday.count == 1 && friday[0].date == jan(1) && !friday[0].timed, "Friday counts from when it was sent: \(friday)")
check(tomorrow.count == 1 && tomorrow[0].date == at(30, 0), "tomorrow counts from when it was sent: \(tomorrow)")
let two = due("This week", "Lab report 3 is due January 6\nReading log due January 7")
check(two.map(\.title) == ["Lab report 3", "Reading log"] && two.map(\.date) == [jan(6), jan(7)], "two in one email: \(two)")
let ways = [("Due Friday, January 8, 2027", jan(8), false), ("Submit by 5 PM on 1/8", jan(8, 17), true), ("due 8 January at noon", jan(8, 12), true), ("Due 2027-01-08 by midnight", jan(8, 23, 59), true), ("due at 4:30 p.m.", at(29, 16, 30), true), ("Due Jan. 8th (Friday)", jan(8), false), ("Due tonight at 11:59pm", at(29, 23, 59), true), ("Due Tuesday", at(29, 0), false)]
for (words, date, timed) in ways { check(due(words, "").first.map { $0.date == date && $0.timed == timed } == true && due(words, "").count == 1, "reading \"\(words)\": \(due(words, ""))") }
check(due("Closed", "The office is closed on January 6 due to snow. See you January 7.").isEmpty && due("Hi", "Lunch on January 6?").isEmpty && due("Old", "It was due December 1.").isEmpty, "not deadlines")
check(isDue("Chem HW 4") && isDue("Final exam") && isDue("Taxes due") && !isDue("Debate practice") && !isDue("Closed due to snow"), "calendar titles")
let thing = DueItem(id: "a", title: "Essay due", date: jan(8, 16), timed: true, from: "School", link: nil), day = DueItem(id: "b", title: "Essay", date: jan(8), timed: false, from: "Teacher", link: nil)
check(nudge(thing, now: jan(7, 16), calendar: calendar) == nil && nudge(thing, now: jan(7, 17), calendar: calendar) == .before && nudge(thing, now: jan(8, 15), calendar: calendar) == .last && nudge(thing, now: jan(8, 16), calendar: calendar) == nil, "reminders with a time")
check(nudge(day, now: jan(8, 7), calendar: calendar) == .before && nudge(day, now: jan(8, 8), calendar: calendar) == .last && nudge(day, now: jan(9), calendar: calendar) == nil, "reminders without one")
check(merged([thing], [day, DueItem(id: "c", title: "Lab", date: jan(2), timed: false, from: "", link: nil)], calendar: calendar).map(\.id) == ["c", "a"], "the same thing shows once")
// email
let post = Data("Subject: =?UTF-8?Q?Caf=C3=A9_?=\r\n =?utf-8?b?ZXNzYXk=?=\r\nFrom: \"Ms. Lee\" <lee@x.com>\r\nContent-Type: multipart/mixed; boundary=\"b1\"\r\n\r\n--b1\r\nContent-Type: multipart/alternative; boundary=b2\r\n\r\n--b2\r\nContent-Type: text/html\r\n\r\n<p>no</p>\r\n--b2\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Transfer-Encoding: quoted-printable\r\n\r\nIt is due Jan=\r\nuary 8 =E2=80=93 ok\r\n--b2--\r\n--b1--\r\n".utf8)
let read = letter(post)
check(read.subject == "Café essay" && read.from == "Ms. Lee" && read.words.trimmingCharacters(in: .newlines) == "It is due January 8 – ok", "an email: \(read)")
check(letter(Data("Subject: x\r\nContent-Type: text/html\r\n\r\n<style>p{}</style><p>Due&nbsp;Friday</p><p>Bye &amp; thanks</p>".utf8)).words.contains("Due Friday\n"), "an email in HTML")
let reply = Data("* 1 FETCH (UID 7 BODY[] {8}\r\na\r\nr2 OK FLAGS ())\r\nr2 OK done\r\n".utf8)
let answered = mailAnswer(reply, tag: "r2")
check(answered?.lines.count == 1 && answered?.lines[0].blocks == [Data("a\r\nr2 OK".utf8)] && answered?.end == "OK done" && mailAnswer(reply.dropLast(3), tag: "r2") == nil && mailAnswer(reply.prefix(30), tag: "r2") == nil, "a mail server's answer")
let house = FileManager.default.temporaryDirectory.appendingPathComponent("ridgeline-\(UUID().uuidString)")
for folder in ["MEGA", "Elsewhere/Dropbox", "Library/CloudStorage/GoogleDrive-a@b.co", "Library/CloudStorage/GoogleDrive-c@d.co", "Library/CloudStorage/Box-Box", ".dropbox"] { try FileManager.default.createDirectory(at: house.appendingPathComponent(folder), withIntermediateDirectories: true) }
try Data(#"{"personal":{"path":"\#(house.path)/Elsewhere/Dropbox","host":1},"business":{"path":"/nowhere"}}"#.utf8).write(to: house.appendingPathComponent(".dropbox/info.json"))
try FileManager.default.createSymbolicLink(at: house.appendingPathComponent("Dropbox"), withDestinationURL: house.appendingPathComponent("Elsewhere/Dropbox"))
let clouds = cloudFolders(in: house)
try? FileManager.default.removeItem(at: house)
check(clouds.map(\.name) == ["Dropbox", "Box", "Google Drive (a@b.co)", "Google Drive (c@d.co)", "MEGA"] && clouds[0].place.path.hasSuffix("Elsewhere/Dropbox"), "cloud folders: \(clouds)")
check(isYours("/Users/x/Library/CloudStorage/Dropbox/a.txt") && isYours("/Users/x/a.txt") && !isYours("/Users/x/Library/Mail/a.txt") && !isYours("/Users/x/.git/a"), "whose files are whose")
check(outermost(["/a", "/a/b", "/ab", "/c/d"].map { URL(fileURLWithPath: $0) }).map(\.path) == ["/a", "/ab", "/c/d"], "a file goes with its folder")

check(tagColors(["Urgent\n3", "Red", "Work\n0", "Crimson\n6", "Plain"]) == [3, 6] && tagged(["Urgent\n3", "Plain"], 6, on: true) == ["Urgent\n3", "Plain", "Red\n6"], "color tags")
check(tagged(["Urgent\n3", "Plain"], 3, on: false) == ["Plain"] && tagged(["Urgent\n3"], 3, on: true) == ["Urgent\n3"], "taking a color off")
let desk = CGRect(x: 0, y: 80, width: 1440, height: 800)
var tile = Tile("Time")
tile.put(CGRect(x: 1100, y: 100, width: 300, height: 200), in: desk)
check((tile.h, tile.v, tile.x, tile.y) == (1, -1, 40, 20) && tile.frame(CGSize(width: 300, height: 260), in: desk) == CGRect(x: 1100, y: 100, width: 300, height: 260), "a widget in a corner stays there as it grows")
check(tile.frame(CGSize(width: 300, height: 200), in: CGRect(x: 0, y: 0, width: 2560, height: 1400)) == CGRect(x: 2220, y: 20, width: 300, height: 200) && tile.frame(CGSize(width: 300, height: 200), in: CGRect(x: 0, y: 0, width: 320, height: 210)).minX == 0, "and on another screen")
let near = lined(CGRect(x: 44, y: 300, width: 200, height: 100), with: [CGRect(x: 600, y: 397, width: 50, height: 90)], in: desk)
check(near.frame.origin == CGPoint(x: 40, y: 297) && near.x == 40 && near.y == 397, "widgets pull into line: \(near)")
check(lined(CGRect(x: 60, y: 300, width: 200, height: 100), with: [], in: desk).x == nil && lined(CGRect(x: 622, y: 300, width: 200, height: 100), with: [], in: desk).x == 720, "but only when close, and to the middle")
check(Tile.read(Tile.write([tile])) == [tile] && Tile.read(#"[{"id":1},\#(Tile.write([tile]).dropFirst())"#) == [tile] && Tile.read("") == nil && Tile.read("[]") == [], "saved widgets")
check(zone("tokyo")?.identifier == "Asia/Tokyo" && zone(" New York ")?.identifier == "America/New_York" && zone("Nowhere") == nil && zone("") == nil, "clocks in other cities")
check(daysUntil(at(30, 1), from: at(29, 23), calendar: calendar) == 1 && daysUntil(at(29, 1), from: at(29, 23), calendar: calendar) == 0 && daysUntil(at(27, 1), from: at(29, 1), calendar: calendar) == -2, "days until")
check(Checked.read("x milk\n\n eggs \nxylophone").map(\.done) == [true, false, false] && Checked.write(Checked.read("x milk\neggs")) == "x milk\neggs", "a checklist")
check(siteAddress(" nytimes.com/games ")?.absoluteString == "https://nytimes.com/games" && siteAddress("http://a.com")?.scheme == "https" && siteAddress("file:///etc/passwd") == nil && siteAddress("hello there") == nil && siteAddress("https://") == nil, "website addresses")

func year(_ month: Int, south: Bool = false) -> Year { Year(calendar.date(from: DateComponents(year: 2026, month: month, day: 15))!, south: south, calendar: calendar) }
check([12, 1, 2, 3, 6, 9, 11].map { year($0) } == [.winter, .winter, .winter, .spring, .summer, .autumn, .autumn] && year(12, south: true) == .summer && year(4, south: true) == .autumn, "the season at camp")

let ten: (String) -> Bool = { $0.count <= 10 }
var caption = CaptionLines()
caption.live = "one two three"
check(caption.last(2, fits: ten).map(\.words) == ["one two", "three"], "captions break at spaces")
caption.settle("one two three.", fits: ten)
let before = caption.last(3, fits: ten)
caption.live = "Four five"
let after = caption.last(3, fits: ten)
check(after.map { $0.words.trimmingCharacters(in: .whitespaces) } == ["one two", "three.", "Four five"] && before.map(\.id) == Array(after.map(\.id).prefix(2)), "full caption lines stay put: \(after)")
caption.settle(" 今日はとても良い天気ですね", fits: ten)
check(caption.last(9, fits: ten).map(\.words).joined() == "one twothree. 今日はとても良い天気ですね" && caption.last(9, fits: ten).allSatisfy { ten($0.words) } && CaptionLines().last(2, fits: ten).isEmpty, "captions without spaces: \(caption.last(9, fits: ten))")

let frame = CGRect(x: 0.2, y: 0.2, width: 0.5, height: 0.5)
check(cropped(frame, (0, 0), by: CGSize(width: 9, height: -9)) == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5), "moving a crop stays in the picture")
let squeezed = cropped(frame, (-1, 1), by: CGSize(width: 9, height: 9))
check(abs(squeezed.width - 0.02) < 1e-9 && abs(squeezed.maxX - 0.7) < 1e-9 && squeezed.maxY == 1 && squeezed.minY == 0.2, "a crop never closes up")
check(grip(CGRect(x: 0, y: 0, width: 100, height: 100), at: CGPoint(x: 97, y: 50), within: 18) == (1, 0) && dots(CGRect(x: 0.999, y: 0, width: 0.001, height: 1), wide: 10, high: 3) == CGRect(x: 9, y: 0, width: 1, height: 3), "taking hold of an edge")

// what the page on your phone sends
let sent = Data("POST /drop?x=0.25&y=7 HTTP/1.1\r\nHost: mac.local\r\nX-Key: abc\r\nContent-Length: 5\r\n\r\nhello".utf8)
if case .ready(let one, let start) = PhoneRequest.read(sent) {
    check(one.method == "POST" && one.path == "/drop" && one.place == CGPoint(x: 0.25, y: 1) && one.headers["x-key"] == "abc" && one.length == 5 && String(decoding: sent.dropFirst(start), as: UTF8.self) == "hello", "a request from the phone")
} else { check(false, "reading a request from the phone") }
check(PhoneRequest.read(sent.prefix(40)) == .more && PhoneRequest.read(Data(repeating: 65, count: 20_000)) == .bad && PhoneRequest.read(Data("POST / HTTP/1.1\r\nContent-Length: -4\r\n\r\n".utf8)) == .bad, "requests that aren't whole, or aren't requests")
check(phoneName("IMG%201.jpg") == "IMG 1.jpg" && phoneName("..%2F..%2F.zshrc") == "-..-.zshrc" && phoneName(".hidden") == "hidden" && phoneName(nil) == "From phone" && phoneName(String(repeating: "a", count: 400) + ".png").hasSuffix("a.png"), "names from the phone stay in their folder")
check(phoneLink(" https://example.com/a \n") != nil && phoneLink("file:///etc/passwd") == nil && phoneLink("see https://example.com") == nil && phoneLink("https://") == nil, "only web links are links")

// finding things in plain words, asked on Tuesday, December 29
func wish(_ text: String) -> Wish? { understood(text, now: at(29, 12), calendar: calendar) }
func span(_ from: Int, _ to: Int) -> DateInterval { DateInterval(start: at(from, 0), end: at(to, 0)) }
let asked: [(String, [String], DateInterval?)] = [("the pdf Maya sent last week", ["PDF", "from Maya", "last week"], span(20, 27)), ("photos of the dog in the snow", ["photos", "dog", "snow"], nil), ("what I was writing on Monday", ["documents", "changed by you", "Monday"], span(28, 29)),
    ("what was I working on yesterday", ["files", "changed by you", "yesterday"], span(28, 29)), ("texts from Sam Lee about the trip", ["messages", "from Sam Lee", "trip"], nil), ("the video I sent to maya on Tuesday", ["videos", "to Maya", "Tuesday"], span(22, 23)),
    ("screenshots on my desktop from this week", ["screenshots", "this week", "in Desktop"], span(27, 34)), ("slides shared by Priya", ["slides", "from Priya"], nil), ("beach photos from December 5th", ["photos", "beach", "December 5"], span(5, 6)), ("pictures from last weekend", ["photos", "last weekend"], span(26, 28)),
    ("the doc my mom emailed me two days ago", ["documents", "from Mom", "2 days ago"], span(27, 28)), ("essay in downloads", ["essay", "in Downloads"], nil), ("notes from school about cells", ["notes", "school", "cells"], nil), ("the pdf I sent", ["PDF"], nil)]
for (words, chips, when) in asked {
    let found = wish(words)
    if chips.count == 1 { check(found == nil, "too little to go on: \(words): \(String(describing: found?.chips))"); continue }
    check(found?.chips == chips && (when == nil || found?.when == when), "\"\(words)\" is \(String(describing: found?.chips)) \(String(describing: found?.when))")
}
check(["cal", "photos", "Photo", "biology", "pdf", "may", "march madness", "messages", "", "system settings"].allSatisfy { wish($0) == nil }, "plain names stay plain")
check(understood("photos in March", now: at(29, 12), calendar: calendar)?.when?.duration == 31 * 86400 - 3600 && understood("photos from 2025", now: at(29, 12), calendar: calendar)?.whenWords == "2025", "months and years")
check(wish("the pdf Maya sent last week").map { mailSearch($0, calendar: calendar) } == "from:Maya filename:pdf after:\(calendar.component(.year, from: at(20, 0)))/12/20 before:\(calendar.component(.year, from: at(20, 0)))/12/27", "the same words for Gmail")
check(isNamed("Maya Lopez", "maya") && isNamed("José Díaz", "Jose Diaz") && !isNamed("Samantha Lee", "Sam") && !isNamed("Maya", ""), "names")
check([(29, "today"), (28, "yesterday"), (24, "Thursday"), (17, "last Thursday"), (1, "December 1")].allSatisfy { dayWords(at($0.0, 9), now: at(29, 12), calendar: calendar) == $0.1 }, "days in words")
check(pictureLabel("dogs", in: ["dog", "beach"]) == "dog" && pictureLabel("beaches", in: ["dog", "beach"]) == "beach" && pictureLabel("maya", in: ["dog"]) == nil, "what's in a picture")
// when to leave, and the check at night
check([1801, 1800, 901, 900, 1, 0, -599, -600].map { leaving($0) } == [.notYet, .beside, .beside, .open, .open, .now, .now, .over] && leaveWords(661) == "Leave in 12 min" && leaveWords(0) == "Leave now", "when to leave")
check(nextLook(7200) == 1200 && nextLook(1800) == 450 && nextLook(60) == 120 && whyLeave(travel: 1500, first: 960, start: Date()) == "9 min more than at first", "asking for the travel time")
check(isStreet("410 Pine Street") && isStreet("1 Infinite Loop, Cupertino, CA 95014") && !isStreet("Room 204, Science Building") && !isStreet("Zoom") && !isStreet("Main gym"), "addresses")
check(night(at(29, 22), bedtime: 23 * 60, calendar: calendar) == nil && night(at(29, 23), bedtime: 23 * 60, calendar: calendar) == at(29, 0) && night(at(30, 2), bedtime: 23 * 60, calendar: calendar) == at(29, 0) && night(at(30, 4), bedtime: 23 * 60, calendar: calendar) == nil && night(at(30, 1), bedtime: 30, calendar: calendar) == at(30, 0), "which night it is")
let laid = laidOut([(0, 0), (1, 3), (0, 10)], width: 100, height: 50) // straight down, drawn left to right
check(laid.count == 3 && abs(laid[0].x) < 0.001 && abs(laid[2].x - 100) < 0.001 && abs(laid[0].y - laid[2].y) < 0.001 && laid.allSatisfy { (-0.001...50.001).contains($0.y) } && laidOut([(1, 1)], width: 9, height: 9).isEmpty && laidOut([(1, 1), (1, 1)], width: 9, height: 9).isEmpty, "the route's line")
check(things(1) == "One thing" && things(3) == "Three things" && things(9) == "9 things", "how many things")

print("All checks passed")
