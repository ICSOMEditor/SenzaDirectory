import Foundation
import SwiftData

@Model
final class Affiliation {
    var recipient: Recipient?
    var organization: Organization?

    /// Officer or role title when applicable (e.g. "Secretary-Treasurer", "Executive Director").
    var title: String = ""

    /// Membership status, used only for orchestra affiliations.
    var orchestraStatusRawValue: String?

    var isPrimary: Bool = false

    var orchestraStatus: OrchestraMemberStatus? {
        get {
            guard let orchestraStatusRawValue else { return nil }
            return OrchestraMemberStatus(rawValue: orchestraStatusRawValue)
        }
        set {
            orchestraStatusRawValue = newValue?.rawValue
        }
    }

    init(
        recipient: Recipient? = nil,
        organization: Organization? = nil,
        title: String = "",
        orchestraStatus: OrchestraMemberStatus? = nil,
        isPrimary: Bool = false
    ) {
        self.recipient = recipient
        self.organization = organization
        self.title = title
        self.orchestraStatusRawValue = orchestraStatus?.rawValue
        self.isPrimary = isPrimary
    }
}
