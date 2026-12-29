import Foundation
import SwiftUI

/// How alive a project is, from how long since anyone touched it.
enum Heat: Int, Comparable, CaseIterable {
    case blazing, warm, cooling, cold, ash

    init(idleDays: Int) {
        switch idleDays {
        case ...1: self = .blazing
        case ...4: self = .warm
        case ...10: self = .cooling
        case ...21: self = .cold
        default: self = .ash
        }
    }

    static func < (a: Heat, b: Heat) -> Bool { a.rawValue < b.rawValue }

    var title: String {
        switch self {
        case .blazing: "Blazing"
        case .warm: "Warm"
        case .cooling: "Cooling"
        case .cold: "Going cold"
        case .ash: "Ash"
        }
    }

    /// 0…1 glow strength used by the ember visuals.
    var glow: Double {
        switch self {
        case .blazing: 1.0
        case .warm: 0.72
        case .cooling: 0.45
        case .cold: 0.2
        case .ash: 0.0
        }
    }

    var core: Color {
        switch self {
        case .blazing: Color(red: 1.0, green: 0.52, blue: 0.22)
        case .warm: Color(red: 1.0, green: 0.68, blue: 0.32)
        case .cooling: Color(red: 0.93, green: 0.74, blue: 0.48)
        case .cold: Color(red: 0.55, green: 0.68, blue: 0.86)
        case .ash: Color(white: 0.5)
        }
    }
}

enum LooseEndKind: String {
    case uncommitted, unpushed, openPR, reviewRequested, issue, noRemote

    var symbol: String {
        switch self {
        case .uncommitted: "pencil.and.scribble"
        case .unpushed: "arrow.up.circle"
        case .openPR: "arrow.triangle.pull"
        case .reviewRequested: "eye"
        case .issue: "smallcircle.filled.circle"
        case .noRemote: "icloud.slash"
        }
    }
}

struct LooseEnd: Identifiable, Hashable {
    let id: String
    let kind: LooseEndKind
    let project: String
    let title: String
    let detail: String
    let url: URL?
    let since: Date?
}

struct Project: Identifiable, Hashable {
    var id: String { name }
    var name: String
    var localPath: URL?
    var githubRepo: String?          // owner/name
    var githubURL: URL?
    var activity: [Date] = []        // commits, Claude sessions, pushes
    var workDays: [Date] = []        // you, not bots: Claude sessions + your own (non-automated) commits
    var lastCommitMessage: String = ""
    var status: String?              // from the proj registry (Claude writes these)
    var next: String?
    var pinned = false
    var tier: Tier = .side
    var category: Category = .build
    var tierSuggested = true         // false once you pick a tier in Settings
    var categorySuggested = true
    var muted: Bool { tier == .hidden }
    var icon: String?
    var isReel = false
    var isLive = false               // a Claude session is writing in this project right now


    var lastActive: Date? { activity.max() }

    var idleDays: Int {
        guard let last = lastActive else { return 9_999 }
        return max(0, Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: last),
                                                       to: Calendar.current.startOfDay(for: .now)).day ?? 0)
    }

    var heat: Heat { Heat(idleDays: idleDays) }

    /// Activity counts for the last `days` days, oldest first.
    func spark(days: Int = 14) -> [Int] {
        var out = Array(repeating: 0, count: days)
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        for d in activity {
            let i = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: today).day ?? 99
            if i >= 0 && i < days { out[days - 1 - i] += 1 }
        }
        return out
    }

    var displayName: String { isReel ? name.replacingOccurrences(of: "reels/", with: "") : name }

    var idleText: String {
        switch idleDays {
        case 0: "today"
        case 1: "yesterday"
        case 9_999: "never"
        default: "\(idleDays) days ago"
        }
    }
}

struct Pick: Identifiable, Hashable {
    var id: String { project.name }
    let project: Project
    let reason: String
}
