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

let rise = at(29, 7, 20), set = at(29, 17)
for (hour, minute, want) in [(3, 0, Sky.night), (6, 34, .night), (6, 36, .dawn), (8, 19, .dawn), (8, 21, .day), (12, 0, .day), (16, 1, .dusk), (17, 44, .dusk), (17, 46, .night)] {
    check(sky(at: at(29, hour, minute), sunrise: rise, sunset: set) == want, "sky at \(hour):\(minute)")
}
check(rain(63) == (true, false) && rain(95) == (true, true) && rain(73) == (false, false) && rain(3) == (false, false), "rain codes")
let full = moonPhase(Date(timeIntervalSince1970: 1_798_075_680)), new = moonPhase(Date(timeIntervalSince1970: 1_799_353_440)) // 24 December 2026 and 7 January 2027
check(abs(full - 0.5) < 0.03 && min(new, 1 - new) < 0.03, "moon phases: \(full) \(new)")
check(isNewer("0.10.0", than: "0.9.1") && !isNewer("0.3.0", than: "0.3.0") && !isNewer("1.0.0-beta", than: "0.1.0"), "versions")
check(isSnow(73) && isSnow(85) && !isSnow(61) && !isSnow(80), "snow codes")

check(abs(ridgeHeight(0.3, seed: 2) - ridgeHeight(1.3, seed: 2)) < 1e-9, "drawn ridges repeat without a seam")
check(ridgeHeights.count == 181 && ridgeY(4) == (ridgeHeights[0] + ridgeHeights[1]) / 2 && ridgeY(9999) == ridgeHeights[180], "ridge line")
check(dayProgress(at(29, 15), from: 7, to: 23, calendar: calendar) == 0.5, "middle of the day")
check(dayProgress(at(29, 6), from: 7, to: 23, calendar: calendar) == nil, "before the day starts")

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
print("All checks passed")
