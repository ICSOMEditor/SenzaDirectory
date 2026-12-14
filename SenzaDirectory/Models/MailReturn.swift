import Foundation
import SwiftData

@Model
final class MailReturn {
    var recipient: Recipient?

    /// Issue identifier when the piece was returned (e.g. "64-1/2", "63-2").
    var issueCode: String = ""

    /// Snapshot of the address that was returned undeliverable.
    var street1: String = ""
    var street2: String = ""
    var city: String = ""
    var state: String = ""
    var postalCode: String = ""

    var recordedAt: Date = Date()
    var notes: String = ""

    var normalizedAddressKey: String {
        AddressNormalization.normalizedAddressKey(
            street1: street1,
            street2: street2,
            city: city,
            state: state,
            postalCode: postalCode
        )
    }

    init(
        recipient: Recipient? = nil,
        issueCode: String,
        street1: String,
        street2: String = "",
        city: String,
        state: String,
        postalCode: String,
        recordedAt: Date = Date(),
        notes: String = ""
    ) {
        self.recipient = recipient
        self.issueCode = issueCode
        self.street1 = street1
        self.street2 = street2
        self.city = city
        self.state = state
        self.postalCode = AddressNormalization.normalizePostalCode(postalCode)
        self.recordedAt = recordedAt
        self.notes = notes
    }

    convenience init(
        for recipient: Recipient,
        issueCode: String,
        recordedAt: Date = Date(),
        notes: String = ""
    ) {
        self.init(
            recipient: recipient,
            issueCode: issueCode,
            street1: recipient.street1,
            street2: recipient.street2,
            city: recipient.city,
            state: recipient.state,
            postalCode: recipient.postalCode,
            recordedAt: recordedAt,
            notes: notes
        )
    }
}
