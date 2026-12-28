//
//  WidgetClock.swift
//  SportsScores
//
//  A widget is drawn ahead of time for later moments, so its days and times go by the moment
//  it's drawn for and not by the real one.
//

import Foundation

struct WidgetClock {
    let now: Date

    func time(_ date: Date) -> String {
        DateFormatter.localizedString(from: date, dateStyle: .none, timeStyle: .short)
    }

    func isToday(_ date: Date) -> Bool { Calendar.current.isDate(date, inSameDayAs: now) }

    /// A time today, or a day and a time.
    func moment(_ date: Date) -> String {
        isToday(date) ? time(date) : "\(day(date)) \(time(date))"
    }

    func spokenMoment(_ date: Date) -> String {
        isToday(date) ? time(date) : "\(time(date)) \(spokenDay(date))"
    }

    func day(_ date: Date) -> String {
        relative(date, near: "EEE", far: "MMM d") { $0.prefix(1).uppercased() + $0.dropFirst() }
    }

    func spokenDay(_ date: Date) -> String { relative(date, near: "EEEE", far: "EEEE, MMMM d") { $0 } }

    /// "Sat", or "Jan 3" once that could mean another one. Shorter than "Tomorrow".
    func shortDay(_ date: Date) -> String { plain(date, near: "EEE", far: "MMM d") }

    private func daysAway(_ date: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    private func relative(_ date: Date, near: String, far: String, _ styled: (String) -> String) -> String {
        switch daysAway(date) {
        case 0:  return styled("today")
        case 1:  return styled("tomorrow")
        case -1: return styled("yesterday")
        default: return plain(date, near: near, far: far)
        }
    }

    private func plain(_ date: Date, near: String, far: String) -> String {
        let format = DateFormatter()
        // A weekday alone means the nearest one, so seven days off gets its date.
        format.dateFormat = abs(daysAway(date)) < 7 ? near : far
        return format.string(from: date)
    }
}
