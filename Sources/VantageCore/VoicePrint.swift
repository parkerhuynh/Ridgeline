import Foundation

/// What one person's voice looks like to the matching model. Kept on this Mac only.
public struct VoicePrint: Codable, Equatable {
    public let numbers: [Float]

    /// From several recordings of the same person. Nil when they do not sound like one person, which usually means a noisy room.
    public init?(_ readings: [[Float]]) {
        let units = readings.compactMap(unit)
        guard units.count == readings.count, let first = units.first, units.allSatisfy({ $0.count == first.count }) else { return nil }
        for i in units.indices { for j in units.indices.dropFirst(i + 1) where dot(units[i], units[j]) < 0.5 { return nil } }
        guard let mean = unit(units.dropFirst().reduce(first) { zip($0, $1).map(+) }) else { return nil }
        numbers = mean
    }

    /// How alike two voices are: about 0 for strangers, 0.4 or more for the same person.
    public func likeness(_ other: [Float]) -> Float {
        guard other.count == numbers.count, let other = unit(other) else { return 0 }
        return dot(numbers, other)
    }

    /// The likeness that counts as the same person. A single word says little about a voice, so it is judged mildly.
    /// Measured on recordings of 3 people and 7 synthetic voices: at 0.8 s and up nobody was wrongly refused.
    public static func enough(_ seconds: Double) -> Float { seconds < 0.7 ? 0.2 : seconds < 1.5 ? 0.35 : 0.42 }
}

private func dot(_ a: [Float], _ b: [Float]) -> Float { zip(a, b).reduce(0) { $0 + $1.0 * $1.1 } }
private func unit(_ v: [Float]) -> [Float]? {
    let length = dot(v, v).squareRoot()
    return length > 0 && length.isFinite ? v.map { $0 / length } : nil
}

/// Only the parts with somebody talking: quiet stretches would blur whose voice it is.
public func talking(_ samples: [Float], rate: Double) -> [Float] {
    let size = Int(rate / 50)
    guard size > 0, samples.count >= size else { return [] }
    let loud = stride(from: 0, through: samples.count - size, by: size).map { at in samples[at..<at + size].reduce(Float(0)) { $0 + $1 * $1 } / Float(size) }
    guard let most = loud.max(), most > 1e-7 else { return [] } // only hiss
    return loud.indices.flatMap { i in
        loud[max(0, i - 5)...min(loud.count - 1, i + 5)].contains { $0 > most * 0.01 } ? samples[i * size..<(i + 1) * size] : []
    }
}
