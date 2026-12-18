import Foundation
import SwiftData

/// Canonical ICSOM member orchestras, seeded into the directory so most
/// affiliations are a single tap instead of retyping the organization.
/// Edit this list as membership changes; seeding is idempotent by name.
nonisolated enum ICSOMOrchestras {
    // Membership checked against "The State of ICSOM 2026" (52 member orchestras).
    static let names: [String] = [
        "Alabama Symphony Orchestra",
        "Atlanta Symphony Orchestra",
        "Baltimore Symphony Orchestra",
        "Boston Symphony Orchestra",
        "Buffalo Philharmonic Orchestra",
        "Charlotte Symphony Orchestra",
        "Chicago Lyric Opera Orchestra",
        "Chicago Symphony Orchestra",
        "Cincinnati Symphony Orchestra",
        "The Cleveland Orchestra",
        "Colorado Symphony Orchestra",
        "Columbus Symphony Orchestra",
        "Dallas Symphony Orchestra",
        "Detroit Symphony Orchestra",
        "The Florida Orchestra",
        "Fort Worth Symphony Orchestra",
        "Grand Rapids Symphony",
        "Grant Park Orchestra",
        "Hawaiʻi Symphony Orchestra",
        "Houston Symphony",
        "Indianapolis Symphony Orchestra",
        "Jacksonville Symphony",
        "Kansas City Symphony",
        "Kennedy Center Opera House Orchestra",
        "Los Angeles Philharmonic",
        "Louisville Orchestra",
        "Metropolitan Opera Orchestra",
        "Milwaukee Symphony Orchestra",
        "Minnesota Orchestra",
        "Nashville Symphony",
        "National Symphony Orchestra",
        "New Jersey Symphony",
        "New York City Ballet Orchestra",
        "New York Philharmonic",
        "North Carolina Symphony",
        "Oregon Symphony",
        "Orquesta Sinfónica de Puerto Rico",
        "Pacific Symphony",
        "The Philadelphia Orchestra",
        "Phoenix Symphony",
        "Pittsburgh Symphony Orchestra",
        "Rochester Philharmonic Orchestra",
        "St. Louis Symphony Orchestra",
        "Saint Paul Chamber Orchestra",
        "San Diego Symphony Orchestra",
        "San Francisco Ballet Orchestra",
        "San Francisco Opera Orchestra",
        "San Francisco Symphony",
        "The Syracuse Orchestra",
        "Toledo Symphony Orchestra",
        "Utah Symphony",
        "Virginia Symphony Orchestra",
    ]

    /// Inserts any ICSOM orchestras missing from the store. Idempotent:
    /// matches on normalized name, so existing or renamed organizations are
    /// never duplicated.
    static func seed(into context: ModelContext) {
        let existing = (try? context.fetch(FetchDescriptor<Organization>())) ?? []
        var existingKeys = Set(existing.map { normalize($0.name) })
        for name in names {
            let key = normalize(name)
            guard !existingKeys.contains(key) else { continue }
            context.insert(Organization(name: name, kind: .orchestra))
            existingKeys.insert(key)
        }
    }

    static func normalize(_ name: String) -> String {
        name
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
