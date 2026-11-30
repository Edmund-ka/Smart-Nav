// HomeGreeting.swift
//
// This file builds the friendly greeting at the top of the Home screen, such as "Good morning, Edmund".
// It reads the hour from the phone's local clock and picks "morning" from 5 a.m. to before noon,
// "afternoon" from noon to before 5 p.m., and "evening" otherwise. The user's name is trimmed of extra
// spaces, and if it is empty the greeting leaves the name out. The date and calendar are passed in as
// parameters rather than read inside the function, which makes it easy for tests to check the exact
// boundary times (for example 11:59 versus 12:00).

import Foundation

/// Uses the phone's local clock. The explicit date/calendar also make time boundaries testable.
enum HomeGreeting {
    static func text(at date: Date, calendar: Calendar = .current, name: String = "Edmund") -> String {
        let hour = calendar.component(.hour, from: date)  // 0...23 in the calendar's time zone.
        let timeOfDay: String
        // `5..<12` is a half-open range: 5 up to but not including 12.
        switch hour {
        case 5..<12: timeOfDay = "morning"
        case 12..<17: timeOfDay = "afternoon"
        default: timeOfDay = "evening"
        }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Good \(timeOfDay)" : "Good \(timeOfDay), \(trimmed)"
    }
}
