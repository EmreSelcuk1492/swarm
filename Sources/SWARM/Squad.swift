import Foundation
import SwiftUI

/// How much a project matters day to day. Decides where its bot shows up.
enum Tier: String, CaseIterable, Codable, Identifiable {
    case core, side, background, hidden
    var id: String { rawValue }

    var title: String {
        switch self {
        case .core: "Main"
        case .side: "Side"
        case .background: "Background"
        case .hidden: "Hidden"
        }
    }

    var blurb: String {
        switch self {
        case .core: "On the island, can be today's mission, warns when it goes cold"
        case .side: "In the open island, can be a mission, no cold warnings"
        case .background: "Only shows up while it's running or has a loose end"
        case .hidden: "Never shown"
        }
    }

    var color: Color {
        switch self {
        case .core: Pop.green
        case .side: Pop.blue
        case .background: Pop.purple
        case .hidden: Pop.dim
        }
    }
}

/// What kind of work a project is, for grouping and isolating.
enum Category: String, CaseIterable, Codable, Identifiable {
    case build, content, school, career, life, work
    var id: String { rawValue }

    var title: String {
        switch self {
        case .build: "Build"
        case .content: "Content"
        case .school: "School"
        case .career: "Career"
        case .life: "Life"
        case .work: "Work"
        }
    }

    var emoji: String {
        switch self {
        case .build: "🛠️"
        case .content: "🎬"
        case .school: "🎓"
        case .career: "💼"
        case .life: "🫀"
        case .work: "🏢"
        }
    }

    /// SF Symbol, used where Apple would use an icon instead of an emoji.
    var symbol: String {
        switch self {
        case .build: "hammer.fill"
        case .content: "film.fill"
        case .school: "graduationcap.fill"
        case .career: "briefcase.fill"
        case .life: "heart.fill"
        case .work: "building.2.fill"
        }
    }

    var color: Color {
        switch self {
        case .build: Pop.orange
        case .content: Pop.pink
        case .school: Pop.yellow
        case .career: Pop.blue
        case .life: Pop.teal
        case .work: Pop.purple
        }
    }
}

/// A choice the user made in Settings. nil fields fall back to the suggestion.
struct Override: Codable, Hashable {
    var tier: Tier?
    var category: Category?
}

enum Suggest {
    /// Distinct days in the last 30 with your own work (Claude sessions, non-bot commits).
    static func workDays30(_ p: Project) -> Int {
        let cal = Calendar.current
        let since = cal.date(byAdding: .day, value: -30, to: .now)!
        return Set(p.workDays.filter { $0 >= since }.map { cal.startOfDay(for: $0) }).count
    }

    /// Distinct days in the last 30 with any activity, bots included.
    static func activeDays30(_ p: Project) -> Int {
        let cal = Calendar.current
        let since = cal.date(byAdding: .day, value: -30, to: .now)!
        return Set(p.activity.filter { $0 >= since }.map { cal.startOfDay(for: $0) }).count
    }

    static func tier(_ p: Project) -> Tier {
        let mine = workDays30(p), any = activeDays30(p)
        // Mostly bots writing (daily pulls, auto-sync): it runs itself.
        if any >= 4 && mine * 3 < any { return .background }
        if p.isReel { return p.idleDays <= 10 ? .side : .background }
        if mine >= 5 { return .core }
        if mine >= 2 { return .side }
        return .background
    }

    static func category(_ p: Project) -> Category {
        let n = p.name.lowercased()
        func has(_ words: String...) -> Bool { words.contains { n.contains($0) } }
        if p.isReel || has("reel", "stories", "socials", "studio", "vlog", "video", "podcast", "blog") { return .content }
        if has("quarter", "semester", "class", "school", "course", "homework", "study") { return .school }
        if has("career", "job", "resume", "intern") { return .career }
        if has("health", "finance", "budget", "fitness", "home", "visa", "travel") { return .life }
        if has("work", "client", "consult", "freelance") { return .work }
        return .build
    }
}
