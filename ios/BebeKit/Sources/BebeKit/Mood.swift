import SwiftUI

enum Mood: Int, CaseIterable, Identifiable, Codable {
    case great = 1, good, okay, low, rough

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .great: "Great"
        case .good: "Good"
        case .okay: "Okay"
        case .low: "Low"
        case .rough: "Rough"
        }
    }

    /// Phrase mixed into the searchable text of a day.
    var phrase: String {
        switch self {
        case .great: "Feeling great, a wonderful day"
        case .good: "Feeling good, a nice day"
        case .okay: "Feeling okay, an ordinary day"
        case .low: "Feeling low, a hard day"
        case .rough: "Feeling rough, a bad day"
        }
    }

    var color: Color {
        switch self {
        case .great: Color(hex: 0xFFB88A)
        case .good: Color(hex: 0xFFE08A)
        case .okay: Color(hex: 0xDCD5E6)
        case .low: Color(hex: 0xA9C8F0)
        case .rough: Color(hex: 0xA596D6)
        }
    }
}
