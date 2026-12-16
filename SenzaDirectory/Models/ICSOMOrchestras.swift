import Foundation
import SwiftData

/// Canonical ICSOM member orchestras, seeded into the directory so most
/// affiliations are a single tap instead of retyping the organization.
/// Edit this list as membership changes; seeding is idempotent by name.
nonisolated enum ICSOMOrchestras {
    static let names: [String] = [
        "Alabama Symphony Orchestra",
        "Atlanta Symphony Orchestra",
        "Baltimore Symphony Orchestra",
        "Boston Symphony Orchestra",
        "Buffalo Philharmonic Orchestra",
        "Charlotte Symphony Orchestra",
        "Chattanooga Symphony and Opera",
        "Chicago Symphony Orchestra",
        "Cincinnati Symphony Orchestra",
        "The Cleveland Orchestra",
        "Colorado Symphony",
        "Columbus Symphony Orchestra",
        "Dallas Symphony Orchestra",
        "Detroit Symphony Orchestra",
        "The Florida Orchestra",
        "Fort Worth Symphony Orchestra",
        "Grand Rapids Symphony",
        "Grant Park Orchestra",
        "Hartford Symphony Orchestra",
        "Hawai'i Symphony Orchestra",
        "Houston Symphony",
        "Indianapolis Symphony Orchestra",
        "Jacksonville Symphony",
        "Kansas City Symphony",
        "Kennedy Center Opera House Orchestra",
        "Los Angeles Philharmonic",
        "Louisville Orchestra",
        "Memphis Symphony Orchestra",
        "Metropolitan Opera Orchestra",
        "Milwaukee Symphony Orchestra",
        "Minnesota Orchestra",
        "Nashville Symphony",
        "National Symphony Orchestra",
        "New Jersey Symphony",
        "New York Philharmonic",
        "North Carolina Symphony",
        "Oregon Symphony",
        "Pacific Symphony",
        "The Philadelphia Orchestra",
        "Phoenix Symphony",
        "Pittsburgh Symphony Orchestra",
        "Rochester Philharmonic Orchestra",
        "Saint Louis Symphony Orchestra",
        "The Saint Paul Chamber Orchestra",
        "San Antonio Symphony",
        "San Diego Symphony Orchestra",
        "San Francisco Ballet Orchestra",
        "San Francisco Opera Orchestra",
        "San Francisco Symphony",
        "Sarasota Orchestra",
        "Seattle Symphony",
        "Toledo Symphony Orchestra",
        "Utah Symphony",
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
