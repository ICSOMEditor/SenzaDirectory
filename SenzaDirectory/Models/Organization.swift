import Foundation
import SwiftData

@Model
final class Organization {
    var name: String = ""
    var kindRawValue: String = OrganizationKind.other.rawValue
    var notes: String = ""

    @Relationship(deleteRule: .nullify, inverse: \Affiliation.organization)
    var affiliations: [Affiliation]? = []

    var kind: OrganizationKind {
        get { OrganizationKind(rawValue: kindRawValue) ?? .other }
        set { kindRawValue = newValue.rawValue }
    }

    var memberCount: Int {
        affiliations?.count ?? 0
    }

    init(
        name: String,
        kind: OrganizationKind = .other,
        notes: String = ""
    ) {
        self.name = name
        self.kindRawValue = kind.rawValue
        self.notes = notes
    }
}
