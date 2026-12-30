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
    522, 520, 518, 512, 510, 511, 511, 511, 510, 510, 506, 502, 500, 505, 513, 515, 513, 507, 501, 505,
    506, 512, 514, 501, 494, 495, 496, 496, 494, 496, 498, 496, 493, 494, 493, 489, 483, 480, 477, 486,
    498, 508, 517, 524, 528, 531, 529, 529, 524, 519, 522, 522, 515, 512, 504, 494, 483, 466, 453, 449,
    443, 428, 419, 418, 415, 406, 402, 399, 390, 381, 375, 367, 353, 345, 334, 324, 311, 296, 281, 271,
    258, 238, 220, 203, 186, 170, 158, 146, 131, 126, 127, 130, 136, 144, 162, 176, 192, 208, 227, 241,
    262, 276, 287, 295, 300, 302, 309, 321, 334, 346, 354, 358, 359, 362, 367, 368, 370, 373, 379, 386,
    394, 400, 401, 405, 410, 415, 421, 427, 430, 437, 443, 449, 452, 452, 452, 451, 450, 452, 453, 454,
    457, 459, 462, 460, 463, 464, 471, 483, 497, 513, 533, 549, 562, 566, 565, 567, 574, 586, 590, 597,
    607, 614, 626, 633, 640, 645, 648, 661, 674, 680, 682, 681, 680, 685, 699, 712, 711, 709, 708, 707,
    707,
], .halfDome: [
    440, 434, 432, 432, 429, 427, 424, 421, 418, 416, 415, 411, 414, 418, 421, 420, 427, 423, 406, 387,
    374, 303, 270, 274, 277, 282, 287, 291, 294, 300, 295, 288, 287, 292, 294, 295, 300, 305, 310, 315,
    321, 326, 331, 334, 337, 338, 339, 341, 342, 343, 343, 339, 335, 331, 319, 309, 304, 300, 300, 300,
    300, 300, 300, 301, 301, 300, 299, 298, 296, 278, 249, 235, 224, 222, 215, 208, 197, 188, 182, 145,
    117, 98, 89, 82, 82, 84, 84, 86, 86, 86, 86, 86, 86, 84, 83, 84, 85, 86, 88, 91,
    94, 97, 100, 102, 109, 115, 122, 126, 131, 135, 139, 147, 154, 160, 165, 171, 176, 181, 188, 194,
    199, 206, 217, 236, 251, 268, 285, 297, 315, 329, 344, 358, 361, 363, 365, 367, 368, 371, 374, 376,
    376, 377, 378, 380, 381, 382, 383, 385, 387, 389, 390, 391, 392, 392, 394, 394, 394, 395, 397, 400,
    401, 403, 404, 406, 407, 408, 408, 408, 409, 411, 413, 416, 422, 429, 433, 438, 438, 433, 429, 425,
    425,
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
