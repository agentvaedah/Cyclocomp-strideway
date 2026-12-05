import Foundation
import SwiftData

@Model
final class CoachEntry {
    var date: Date
    var question: String
    var answer: String
    var provider: String

    init(question: String, answer: String, provider: String) {
        date = .now
        self.question = question
        self.answer = answer
        self.provider = provider
    }
}
