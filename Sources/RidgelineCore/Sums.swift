import Foundation

/// The answer to something typed like "12 * (3 + 4)", "15% of 80" or "10 km in miles". nil when it isn't a sum.
public func answer(_ text: String) -> String? {
    let plain = text.lowercased().trimmingCharacters(in: .whitespaces)
    guard plain.count < 200, plain.contains(where: \.isNumber) else { return nil }
    if let found = converted(plain) { return found }
    guard plain.contains(where: { "+-*/^×÷%(".contains($0) }) else { return nil }
    var sum = Sum(plain.replacingOccurrences(of: "% of ", with: "%*").replacingOccurrences(of: ",", with: ""))
    guard let value = sum.whole(), value.isFinite else { return nil }
    return shown(value)
}

private func shown(_ value: Double) -> String {
    let style = NumberFormatter()
    style.numberStyle = .decimal
    style.maximumFractionDigits = abs(value) < 1 ? 6 : 4
    return style.string(from: value as NSNumber) ?? "\(value)"
}

/// Reads left to right with the usual order: brackets, powers, times and divide, plus and minus.
private struct Sum {
    private var rest: Substring.UnicodeScalarView, depth = 0
    init(_ text: String) { rest = Substring(text.filter { !$0.isWhitespace }).unicodeScalars }

    mutating func whole() -> Double? { guard let value = plus(), rest.isEmpty else { return nil }; return value }
    private mutating func take(_ options: String) -> Unicode.Scalar? { guard let next = rest.first, options.unicodeScalars.contains(next) else { return nil }; return rest.removeFirst() }
    private mutating func plus() -> Double? {
        guard var value = times() else { return nil }
        while let sign = take("+-") { guard let next = times() else { return nil }; value = sign == "+" ? value + next : value - next }
        return value
    }
    private mutating func times() -> Double? {
        guard var value = power() else { return nil }
        while let sign = take("*×x/÷") { guard let next = power() else { return nil }; value = "/÷".unicodeScalars.contains(sign) ? value / next : value * next }
        return value
    }
    private mutating func power() -> Double? {
        guard let value = number() else { return nil }
        if take("^") != nil { guard let next = power() else { return nil }; return pow(value, next) }
        return value
    }
    private mutating func number() -> Double? {
        depth += 1
        defer { depth -= 1 }
        guard depth < 60 else { return nil }
        if take("-") != nil { return power().map { -$0 } }
        var value: Double
        if take("(") != nil { guard let inside = plus(), take(")") != nil else { return nil }; value = inside }
        else {
            let digits = rest.prefix { ("0"..."9").contains($0) || $0 == "." }
            guard let read = Double(String(digits)) else { return nil }
            rest = rest.dropFirst(digits.count)
            value = read
        }
        while take("%") != nil { value /= 100 }
        return value
    }
}

private let units: [String: Dimension] = {
    var all: [String: Dimension] = [:]
    let lists: [(Dimension, String)] = [
        (UnitLength.millimeters, "mm"), (UnitLength.centimeters, "cm"), (UnitLength.meters, "m,meter,meters"), (UnitLength.kilometers, "km,kilometer,kilometers"), (UnitLength.inches, "in,inch,inches"), (UnitLength.feet, "ft,foot,feet"),
        (UnitLength.yards, "yd,yard,yards"), (UnitLength.miles, "mi,mile,miles"), (UnitMass.grams, "g,gram,grams"), (UnitMass.kilograms, "kg,kilo,kilos,kilograms"), (UnitMass.ounces, "oz,ounce,ounces"), (UnitMass.pounds, "lb,lbs,pound,pounds"),
        (UnitTemperature.celsius, "c,celsius,°c"), (UnitTemperature.fahrenheit, "f,fahrenheit,°f"), (UnitTemperature.kelvin, "k,kelvin"), (UnitVolume.milliliters, "ml"), (UnitVolume.liters, "l,liter,liters"), (UnitVolume.cups, "cup,cups"),
        (UnitVolume.gallons, "gal,gallon,gallons"), (UnitVolume.tablespoons, "tbsp"), (UnitVolume.teaspoons, "tsp"), (UnitVolume.fluidOunces, "floz"), (UnitSpeed.milesPerHour, "mph"), (UnitSpeed.kilometersPerHour, "kph,km/h,kmh"), (UnitSpeed.metersPerSecond, "m/s"),
        (UnitDuration.seconds, "s,sec,second,seconds"), (UnitDuration.minutes, "min,minute,minutes"), (UnitDuration.hours, "h,hr,hour,hours"),
        (UnitInformationStorage.megabytes, "mb"), (UnitInformationStorage.gigabytes, "gb"), (UnitInformationStorage.terabytes, "tb"), (UnitArea.squareFeet, "sqft"), (UnitArea.squareMeters, "sqm"), (UnitArea.acres, "acre,acres"), (UnitEnergy.kilocalories, "kcal,calories"), (UnitEnergy.kilojoules, "kj"),
    ]
    for (unit, names) in lists { for name in names.split(separator: ",") { all[String(name)] = unit } }
    return all
}()

private func converted(_ text: String) -> String? {
    guard let split = text.range(of: #" (in|to|as) "#, options: .regularExpression) else { return nil }
    let from = text[..<split.lowerBound], to = text[split.upperBound...].trimmingCharacters(in: .whitespaces)
    let digits = from.prefix { $0.isNumber || ".,-".contains($0) }, name = from.dropFirst(digits.count).trimmingCharacters(in: .whitespaces)
    guard let value = Double(digits.replacingOccurrences(of: ",", with: "")), let a = units[name], let b = units[to], type(of: a) == type(of: b) else { return nil }
    return shown(b.converter.value(fromBaseUnitValue: a.converter.baseUnitValue(fromValue: value))) + " " + to
}
