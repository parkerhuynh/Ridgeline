import Foundation

/// The mountains to choose from. Each is a photo, a cutout and the edge below.
public enum Peak: String, CaseIterable {
    case first = "Southern Alps", fuji = "Fuji", matterhorn = "Matterhorn", halfDome = "Half Dome"
    public var file: String { self == .first ? "" : "-" + rawValue.lowercased().replacingOccurrences(of: " ", with: "") }
    /// The top edge of the mountain, every 8 points across a 1440 by 900 picture, measured from its top.
    public var edge: [Double] { edges[self]! }
}

/// The edge of the mountain that's showing, and where its top is.
public var ridgeHeights = Peak.first.edge
public var summit: Double { Double(ridgeHeights.indices.min { ridgeHeights[$0] < ridgeHeights[$1] }!) * 8 }

private let edges: [Peak: [Double]] = [.first: [
    616, 616, 616, 615, 615, 618, 618, 618, 617, 621, 622, 622, 621, 620, 616, 612, 610, 606, 601, 600,
    599, 594, 586, 570, 553, 541, 533, 525, 518, 509, 505, 501, 498, 492, 483, 479, 477, 474, 471, 468,
    466, 464, 464, 461, 463, 463, 460, 460, 460, 461, 459, 444, 436, 428, 414, 403, 394, 385, 376, 365,
    357, 350, 346, 343, 339, 331, 322, 315, 311, 307, 303, 302, 300, 296, 292, 289, 285, 278, 273, 268,
    263, 258, 254, 248, 242, 239, 245, 251, 253, 248, 244, 242, 243, 243, 237, 235, 232, 230, 224, 219,
    216, 221, 231, 239, 245, 254, 265, 275, 283, 289, 297, 306, 314, 320, 326, 333, 340, 346, 356, 367,
    372, 378, 383, 387, 393, 400, 408, 412, 414, 417, 419, 421, 423, 424, 424, 422, 419, 424, 428, 434,
    441, 446, 452, 450, 450, 451, 452, 456, 460, 464, 467, 467, 469, 474, 481, 482, 487, 495, 503, 511,
    519, 526, 535, 542, 550, 552, 552, 555, 552, 546, 542, 536, 531, 530, 529, 527, 530, 532, 534, 536,
    533,
], .fuji: [
    480, 478, 476, 474, 472, 471, 468, 466, 463, 461, 458, 456, 454, 451, 448, 446, 444, 441, 436, 432,
    429, 427, 423, 420, 418, 415, 413, 410, 402, 401, 399, 397, 393, 387, 383, 381, 377, 376, 373, 370,
    367, 362, 356, 355, 353, 350, 347, 344, 340, 336, 332, 328, 323, 319, 317, 312, 308, 304, 298, 295,
    290, 283, 276, 271, 267, 262, 252, 250, 246, 243, 236, 231, 226, 225, 225, 223, 222, 221, 220, 220,
    221, 223, 222, 223, 219, 216, 217, 221, 223, 227, 231, 236, 242, 248, 251, 258, 262, 268, 273, 277,
    281, 289, 293, 298, 301, 305, 309, 311, 316, 320, 325, 328, 332, 338, 345, 350, 354, 358, 360, 364,
    365, 366, 367, 369, 370, 372, 381, 384, 385, 391, 395, 398, 399, 402, 406, 410, 415, 419, 421, 425,
    428, 431, 434, 435, 438, 440, 443, 443, 444, 446, 447, 450, 454, 457, 459, 462, 465, 467, 468, 469,
    471, 474, 475, 477, 478, 478, 477, 477, 476, 475, 475, 477, 481, 484, 486, 488, 491, 492, 493, 494,
    495,
], .matterhorn: [
    557, 556, 553, 548, 546, 547, 547, 547, 546, 546, 542, 538, 536, 541, 548, 551, 549, 543, 537, 541,
    542, 548, 550, 537, 530, 531, 532, 532, 530, 532, 533, 532, 529, 530, 529, 524, 519, 515, 513, 522,
    534, 543, 553, 560, 564, 567, 565, 565, 560, 555, 558, 558, 551, 548, 539, 530, 519, 501, 489, 485,
    479, 463, 454, 453, 451, 442, 438, 434, 426, 417, 411, 402, 389, 381, 370, 359, 347, 331, 317, 306,
    293, 273, 255, 239, 221, 206, 193, 182, 167, 162, 163, 165, 172, 180, 197, 212, 228, 244, 263, 277,
    298, 311, 323, 331, 336, 338, 345, 357, 370, 382, 390, 394, 395, 398, 402, 404, 406, 409, 415, 422,
    430, 436, 437, 441, 446, 451, 457, 462, 466, 472, 479, 485, 487, 488, 488, 487, 486, 487, 489, 490,
    492, 495, 498, 495, 499, 500, 506, 519, 533, 548, 569, 585, 598, 602, 600, 603, 609, 622, 626, 633,
    642, 650, 661, 669, 676, 681, 684, 697, 710, 716, 718, 717, 716, 721, 735, 748, 747, 745, 743, 743,
    742,
], .halfDome: [
    514, 508, 505, 506, 503, 501, 498, 495, 492, 490, 489, 485, 487, 491, 495, 494, 500, 496, 480, 461,
    448, 377, 344, 348, 351, 356, 361, 364, 368, 373, 368, 362, 361, 366, 368, 369, 374, 379, 383, 389,
    395, 400, 405, 408, 410, 411, 413, 415, 416, 417, 416, 413, 409, 405, 392, 383, 378, 374, 374, 373,
    373, 373, 374, 375, 375, 374, 372, 372, 370, 352, 323, 309, 298, 296, 288, 282, 271, 262, 255, 219,
    191, 172, 163, 155, 156, 158, 158, 159, 159, 159, 159, 159, 159, 158, 157, 158, 159, 160, 162, 165,
    168, 171, 173, 176, 183, 189, 196, 200, 205, 209, 213, 221, 228, 234, 239, 245, 249, 255, 262, 268,
    273, 280, 291, 310, 325, 342, 359, 371, 389, 402, 418, 432, 434, 437, 439, 440, 442, 445, 448, 449,
    450, 451, 452, 453, 455, 456, 457, 459, 461, 462, 463, 465, 466, 466, 467, 468, 468, 469, 471, 474,
    475, 477, 478, 480, 481, 482, 482, 482, 482, 485, 487, 490, 496, 503, 506, 512, 512, 507, 503, 499,
    499,
]]

public func ridgeY(_ x: Double) -> Double {
    let at = min(max(x / 8, 0), Double(ridgeHeights.count - 1)), low = Int(at), high = min(low + 1, ridgeHeights.count - 1)
    return ridgeHeights[low] + (ridgeHeights[high] - ridgeHeights[low]) * (at - Double(low))
}

/// How far across the ridge a moment is, 0 to 1. nil outside the hours shown.
public func dayProgress(_ date: Date, from startHour: Int, to endHour: Int, calendar: Calendar = .current) -> Double? {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    let hour = Double(parts.hour ?? 0) + Double(parts.minute ?? 0) / 60
    guard endHour > startHour, hour >= Double(startHour), hour <= Double(endHour) else { return nil }
    return (hour - Double(startHour)) / Double(endHour - startHour)
}

/// How long the climber takes to reach the tent.
public enum Pace: String, CaseIterable { case day = "A day", week = "A week", month = "A month" }

/// How far the climber is, 0 to 1: through the hours you're up, today or in every day of the week (from Monday) or month.
public func climbed(_ date: Date, pace: Pace, from startHour: Int, to endHour: Int, calendar: Calendar = .current) -> Double {
    let early = calendar.component(.hour, from: date) < startHour
    let today = dayProgress(date, from: startHour, to: endHour, calendar: calendar) ?? (early ? 0 : 1)
    switch pace {
    case .day: return today
    case .week: return (Double((calendar.component(.weekday, from: date) + 5) % 7) + today) / 7
    case .month: return (Double(calendar.component(.day, from: date) - 1) + today) / Double(calendar.range(of: .day, in: .month, for: date)?.count ?? 30)
    }
}
