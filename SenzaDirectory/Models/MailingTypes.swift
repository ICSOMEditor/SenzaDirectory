import Foundation

nonisolated enum RecipientSource: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case icsomInfo = "icsom_info"
    case afmLocal = "afm_local"
    case legacy = "legacy"
    case subscription = "subscription"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .icsomInfo: "ICSOM.info"
        case .afmLocal: "AFM Local"
        case .legacy: "Legacy"
        case .subscription: "Subscription"
        }
    }
}

nonisolated enum DeliveryPreference: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case print = "print"
    case onlineOnly = "online_only"
    case doNotMail = "do_not_mail"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .print: "Print"
        case .onlineOnly: "Online Only"
        case .doNotMail: "Do Not Mail"
        }
    }
}

nonisolated enum OrganizationKind: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case orchestra = "orchestra"
    case afmLocal = "afm_local"
    case institution = "institution"
    case other = "other"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .orchestra: "Orchestra"
        case .afmLocal: "AFM Local"
        case .institution: "Institution"
        case .other: "Other"
        }
    }
}

nonisolated enum OrchestraMemberStatus: String, Codable, CaseIterable, Hashable, Sendable, Identifiable {
    case active = "active"
    case activeOnLeave = "active_on_leave"
    case emeritus = "emeritus"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .active: "Active"
        case .activeOnLeave: "Active - On Leave"
        case .emeritus: "Emeritus"
        }
    }
}

nonisolated enum AddressNormalization {
    /// Cleans spreadsheet-exported ZIPs (e.g. "10023.0" -> "10023", "6901" -> "06901").
    static func normalizePostalCode(_ raw: String) -> String {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasSuffix(".0") {
            let prefix = cleaned.dropLast(2)
            if !prefix.isEmpty && prefix.allSatisfy(\.isNumber) {
                cleaned = String(prefix)
            }
        }
        if cleaned.count == 4 && cleaned.allSatisfy(\.isNumber) {
            cleaned = "0" + cleaned
        }
        return cleaned
    }

    static func normalizedAddressKey(
        street1: String,
        street2: String,
        city: String,
        state: String,
        postalCode: String
    ) -> String {
        let parts = [
            collapseWhitespace(street1),
            collapseWhitespace(street2),
            collapseWhitespace(city),
            collapseWhitespace(state),
            normalizePostalCode(postalCode)
        ]
        return parts.map { $0.lowercased() }.joined(separator: "|")
    }

    private static func collapseWhitespace(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
