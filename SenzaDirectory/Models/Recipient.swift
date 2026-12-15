import Foundation
import SwiftData

@Model
final class Recipient {
    var firstName: String = ""
    var lastName: String = ""

    /// Optional override for organization-only addressees or unsplit names (e.g. "Library Subscription").
    var displayNameOverride: String = ""

    var email: String = ""

    var street1: String = ""
    var street2: String = ""
    var city: String = ""
    var state: String = ""
    var postalCode: String = ""

    var sourceRawValue: String = RecipientSource.legacy.rawValue
    var deliveryPreferenceRawValue: String = DeliveryPreference.print.rawValue

    /// Issue identifier if explicitly removed from mailing (e.g. "62-4").
    var removedInIssue: String = ""
    var notes: String = ""

    @Relationship(deleteRule: .cascade, inverse: \Affiliation.recipient)
    var affiliations: [Affiliation]? = []

    @Relationship(deleteRule: .cascade, inverse: \MailReturn.recipient)
    var mailReturns: [MailReturn]? = []

    var lastSyncedAt: Date?
    var createdAt: Date = Date()
    var updatedAt: Date = Date()

    var source: RecipientSource {
        get { RecipientSource(rawValue: sourceRawValue) ?? .legacy }
        set { sourceRawValue = newValue.rawValue }
    }

    var deliveryPreference: DeliveryPreference {
        get { DeliveryPreference(rawValue: deliveryPreferenceRawValue) ?? .print }
        set { deliveryPreferenceRawValue = newValue.rawValue }
    }

    var fullName: String {
        let override = displayNameOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !override.isEmpty {
            return override
        }
        return [firstName, lastName]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    var primaryDisplayName: String {
        fullName.isEmpty ? mailingCompany : fullName
    }

    var primaryAffiliation: Affiliation? {
        guard let affiliations, !affiliations.isEmpty else { return nil }
        return affiliations.first(where: \.isPrimary) ?? affiliations.first
    }

    var mailingTitle: String {
        primaryAffiliation?.title ?? ""
    }

    var mailingCompany: String {
        primaryAffiliation?.organization?.name ?? ""
    }

    var hasMailingAddress: Bool {
        !street1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !city.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !state.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !postalCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var normalizedAddressKey: String {
        AddressNormalization.normalizedAddressKey(
            street1: street1,
            street2: street2,
            city: city,
            state: state,
            postalCode: postalCode
        )
    }

    /// True if any recorded mail return matches the recipient's current address.
    /// Updating the recipient's address automatically clears this blacklist state.
    var hasReturnForCurrentAddress: Bool {
        guard hasMailingAddress, let mailReturns, !mailReturns.isEmpty else {
            return false
        }
        let currentKey = normalizedAddressKey
        return mailReturns.contains { $0.normalizedAddressKey == currentKey }
    }

    var isEligibleForMailing: Bool {
        deliveryPreference == .print && hasMailingAddress && !hasReturnForCurrentAddress
    }

    init(
        firstName: String = "",
        lastName: String = "",
        displayNameOverride: String = "",
        email: String = "",
        street1: String = "",
        street2: String = "",
        city: String = "",
        state: String = "",
        postalCode: String = "",
        source: RecipientSource = .legacy,
        deliveryPreference: DeliveryPreference = .print,
        removedInIssue: String = "",
        notes: String = "",
        lastSyncedAt: Date? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.firstName = firstName
        self.lastName = lastName
        self.displayNameOverride = displayNameOverride
        self.email = email
        self.street1 = street1
        self.street2 = street2
        self.city = city
        self.state = state
        self.postalCode = AddressNormalization.normalizePostalCode(postalCode)
        self.sourceRawValue = source.rawValue
        self.deliveryPreferenceRawValue = deliveryPreference.rawValue
        self.removedInIssue = removedInIssue
        self.notes = notes
        self.lastSyncedAt = lastSyncedAt
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    func updateAddress(
        street1: String,
        street2: String = "",
        city: String,
        state: String,
        postalCode: String
    ) {
        self.street1 = street1
        self.street2 = street2
        self.city = city
        self.state = state
        self.postalCode = AddressNormalization.normalizePostalCode(postalCode)
        self.updatedAt = Date()
    }

    @discardableResult
    func recordMailReturn(
        issueCode: String,
        notes: String = "",
        recordedAt: Date = Date()
    ) -> MailReturn {
        let mailReturn = MailReturn(
            for: self,
            issueCode: issueCode,
            recordedAt: recordedAt,
            notes: notes
        )
        if mailReturns == nil {
            mailReturns = [mailReturn]
        } else {
            mailReturns?.append(mailReturn)
        }
        updatedAt = Date()
        return mailReturn
    }
}
