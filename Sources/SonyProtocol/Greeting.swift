import Foundation

/// "Good morning. Today is Thursday, December 31."
public func spokenGreeting(at date: Date, calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
    let part: String
    switch calendar.component(.hour, from: date) {
    case 5..<12: part = "morning"
    case 12..<18: part = "afternoon"
    default: part = "evening"
    }
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = Locale(identifier: "en_US")
    formatter.dateFormat = "EEEE, MMMM d"
    return "Good \(part). Today is \(formatter.string(from: date))."
}
