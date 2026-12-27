import Foundation
import SwiftData

struct CSVImportIssue {
    let rowNumber: Int
    let message: String
}

struct CSVImportSummary {
    var insertedRecipients = 0
    var updatedRecipients = 0
    var createdOrganizations = 0
    var skippedRows = 0
    var issues: [CSVImportIssue] = []

    var displayMessage: String {
        var lines = [
            "Imported \(insertedRecipients) new recipient\(insertedRecipients == 1 ? "" : "s").",
            "Updated \(updatedRecipients) existing recipient\(updatedRecipients == 1 ? "" : "s")."
        ]
        if createdOrganizations > 0 {
            lines.append("Created \(createdOrganizations) organization\(createdOrganizations == 1 ? "" : "s").")
        }
        if skippedRows > 0 {
            lines.append("Skipped \(skippedRows) row\(skippedRows == 1 ? "" : "s").")
        }
        if !issues.isEmpty {
            lines.append("")
            lines.append(contentsOf: issues.prefix(5).map { "Row \($0.rowNumber): \($0.message)" })
            if issues.count > 5 {
                lines.append("…and \(issues.count - 5) more issue\(issues.count - 5 == 1 ? "" : "s").")
            }
        }
        return lines.joined(separator: "\n")
    }
}

enum RecipientCSVImporter {
    private static let firstNameAliases = ["first_name", "firstname", "first", "given_name", "given"]
    private static let lastNameAliases = ["last_name", "lastname", "last", "surname", "family_name", "family"]
    private static let fullNameAliases = ["full_name", "fullname", "name", "contact_name", "contact"]
    private static let displayNameAliases = ["display_name", "displayname", "addressee"]
    private static let emailAliases = ["email", "email_address", "e_mail"]
    private static let street1Aliases = ["street1", "street_1", "address1", "address_1", "address", "street"]
    private static let street2Aliases = ["street2", "street_2", "address2", "address_2", "suite", "unit"]
    private static let cityAliases = ["city", "town"]
    private static let stateAliases = ["state", "province", "region"]
    private static let postalCodeAliases = ["postal_code", "postal", "zip", "zip_code", "zipcode", "postcode"]
    private static let organizationAliases = ["organization", "organisation", "organization_orchestra", "organisation_orchestra", "company", "orchestra", "affiliation", "mailing_company", "employer"]
    private static let organizationKindAliases = ["organization_kind", "organisation_kind", "organization_type", "organisation_type", "kind"]
    private static let titleAliases = ["title", "role", "position", "job_title"]
    private static let statusAliases = ["status", "membership_status", "orchestra_status"]
    private static let primaryAliases = ["primary", "is_primary", "primary_affiliation"]
    private static let sourceAliases = ["source", "recipient_source", "list_source"]
    private static let deliveryAliases = ["delivery_preference", "delivery", "mail_preference", "preference"]
    private static let removedAliases = ["removed_in_issue", "removed", "removed_issue"]
    private static let notesAliases = ["notes", "note", "comments", "comment"]

    static func importRows(_ rows: [CSVRow], into context: ModelContext) throws -> CSVImportSummary {
        var summary = CSVImportSummary()
        var index = RecipientIndex()
        for recipient in try context.fetch(FetchDescriptor<Recipient>()) {
            index.update(recipient)
        }
        let existingOrganizations = try context.fetch(FetchDescriptor<Organization>())

        var organizationsByName: [String: Organization] = [:]

        for organization in existingOrganizations {
            organizationsByName[normalizedName(organization.name)] = organization
        }

        for row in rows {
            let firstNameField = field(in: row, aliases: firstNameAliases)
            let lastNameField = field(in: row, aliases: lastNameAliases)
            let fullNameField = field(in: row, aliases: fullNameAliases)
            let displayNameField = field(in: row, aliases: displayNameAliases)
            let emailField = field(in: row, aliases: emailAliases)
            let organizationName = value(in: row, aliases: organizationAliases) ?? ""

            var firstName = firstNameField?.value ?? ""
            var lastName = lastNameField?.value ?? ""
            var usesFullName = false
            if firstName.isEmpty && lastName.isEmpty, let fullName = fullNameField?.value, !fullName.isEmpty {
                let split = splitFullName(fullName)
                if !split.first.isEmpty || !split.last.isEmpty {
                    firstName = split.first
                    lastName = split.last
                    usesFullName = true
                }
            }

            let hasIdentity = !firstName.isEmpty || !lastName.isEmpty ||
                !(displayNameField?.value ?? "").isEmpty || !organizationName.isEmpty
            guard hasIdentity else {
                summary.skippedRows += 1
                summary.issues.append(CSVImportIssue(rowNumber: row.rowNumber, message: "No recipient or organization name was found."))
                continue
            }

            let recipient = findMatchingRecipient(
                in: index,
                firstName: firstName,
                lastName: lastName,
                displayName: displayNameField?.value ?? "",
                email: emailField?.value ?? "",
                street1: value(in: row, aliases: street1Aliases) ?? "",
                street2: value(in: row, aliases: street2Aliases) ?? "",
                city: value(in: row, aliases: cityAliases) ?? "",
                state: value(in: row, aliases: stateAliases) ?? "",
                postalCode: value(in: row, aliases: postalCodeAliases) ?? "",
                organizationName: organizationName
            )
            let isNew = recipient == nil
            let target: Recipient
            if let recipient {
                target = recipient
            } else {
                target = Recipient()
                context.insert(target)
            }

            applyRecipientFields(
                row: row,
                recipient: target,
                firstNameField: firstNameField,
                lastNameField: lastNameField,
                splitFirstName: firstName,
                splitLastName: lastName,
                usesFullName: usesFullName,
                displayNameField: displayNameField,
                emailField: emailField,
                issues: &summary.issues
            )

            if !organizationName.isEmpty {
                let organizationKey = normalizedName(organizationName)
                let organization: Organization
                if let existing = organizationsByName[organizationKey] {
                    organization = existing
                } else {
                    organization = Organization(
                        name: organizationName,
                        kind: organizationKind(in: row) ?? inferredOrganizationKind(organizationName)
                    )
                    context.insert(organization)
                    organizationsByName[organizationKey] = organization
                    summary.createdOrganizations += 1
                }
                applyAffiliation(row: row, recipient: target, organization: organization, context: context, issues: &summary.issues)
            }

            index.update(target)

            if isNew {
                summary.insertedRecipients += 1
            } else {
                summary.updatedRecipients += 1
            }
        }

        try context.save()
        return summary
    }

    private static func applyRecipientFields(
        row: CSVRow,
        recipient: Recipient,
        firstNameField: CSVField?,
        lastNameField: CSVField?,
        splitFirstName: String,
        splitLastName: String,
        usesFullName: Bool,
        displayNameField: CSVField?,
        emailField: CSVField?,
        issues: inout [CSVImportIssue]
    ) {
        if usesFullName {
            recipient.firstName = splitFirstName
            recipient.lastName = splitLastName
        } else {
            if let firstNameField, !firstNameField.value.isEmpty {
                recipient.firstName = firstNameField.value
            }
            if let lastNameField, !lastNameField.value.isEmpty {
                recipient.lastName = lastNameField.value
            }
        }

        if let displayNameField, !displayNameField.value.isEmpty {
            recipient.displayNameOverride = displayNameField.value
        }
        if let emailField, !emailField.value.isEmpty {
            recipient.email = emailField.value
        }

        let street1Field = field(in: row, aliases: street1Aliases)
        let street2Field = field(in: row, aliases: street2Aliases)
        let cityField = field(in: row, aliases: cityAliases)
        let stateField = field(in: row, aliases: stateAliases)
        let postalCodeField = field(in: row, aliases: postalCodeAliases)
        if street1Field != nil || street2Field != nil || cityField != nil || stateField != nil || postalCodeField != nil {
            let newStreet1 = importedText(street1Field, fallback: recipient.street1)
            let newCity = importedText(cityField, fallback: recipient.city)
            let newState = importedText(stateField, fallback: recipient.state)
            let newPostalCode = importedText(postalCodeField, fallback: recipient.postalCode)
            let primaryAddressChanged = normalizedName(newStreet1) != normalizedName(recipient.street1) ||
                normalizedName(newCity) != normalizedName(recipient.city) ||
                normalizedName(newState) != normalizedName(recipient.state) ||
                AddressNormalization.normalizePostalCode(newPostalCode) != AddressNormalization.normalizePostalCode(recipient.postalCode)
            let newStreet2: String
            if street2Field?.value.isEmpty == true && primaryAddressChanged {
                newStreet2 = ""
            } else {
                newStreet2 = importedText(street2Field, fallback: recipient.street2)
            }

            recipient.updateAddress(
                street1: newStreet1,
                street2: newStreet2,
                city: newCity,
                state: newState,
                postalCode: newPostalCode
            )
        }

        if let sourceField = field(in: row, aliases: sourceAliases) {
            if let source = enumValue(RecipientSource.self, sourceField.value) {
                recipient.source = source
            } else if !sourceField.value.isEmpty {
                issues.append(CSVImportIssue(rowNumber: row.rowNumber, message: "Unrecognized source “\(sourceField.value)”; the existing value was kept."))
            }
        }

        if let deliveryField = field(in: row, aliases: deliveryAliases) {
            if let preference = enumValue(DeliveryPreference.self, deliveryField.value) {
                recipient.deliveryPreference = preference
            } else if !deliveryField.value.isEmpty {
                issues.append(CSVImportIssue(rowNumber: row.rowNumber, message: "Unrecognized delivery preference “\(deliveryField.value)”; the existing value was kept."))
            }
        }

        if let removedField = field(in: row, aliases: removedAliases), !removedField.value.isEmpty {
            recipient.removedInIssue = removedField.value
        }
        if let notesField = field(in: row, aliases: notesAliases), !notesField.value.isEmpty {
            recipient.notes = notesField.value
        }
        recipient.updatedAt = Date()
    }

    private static func importedText(_ field: CSVField?, fallback: String) -> String {
        guard let field, !field.value.isEmpty else {
            return fallback
        }
        return field.value
    }

    private static func applyAffiliation(
        row: CSVRow,
        recipient: Recipient,
        organization: Organization,
        context: ModelContext,
        issues: inout [CSVImportIssue]
    ) {
        if let kindField = field(in: row, aliases: organizationKindAliases),
           let kind = enumValue(OrganizationKind.self, kindField.value) {
            organization.kind = kind
        }

        var affiliation = (recipient.affiliations ?? []).first { $0.organization === organization }
        if affiliation == nil {
            let newAffiliation = Affiliation(organization: organization)
            if recipient.affiliations == nil {
                recipient.affiliations = [newAffiliation]
            } else {
                recipient.affiliations?.append(newAffiliation)
            }
            newAffiliation.recipient = recipient
            context.insert(newAffiliation)
            affiliation = newAffiliation
        }

        guard let affiliation else { return }

        if let titleField = field(in: row, aliases: titleAliases) {
            affiliation.title = titleField.value
        }
        if let statusField = field(in: row, aliases: statusAliases) {
            if statusField.value.isEmpty {
                affiliation.orchestraStatus = nil
            } else if let status = enumValue(OrchestraMemberStatus.self, statusField.value) {
                affiliation.orchestraStatus = status
            } else {
                issues.append(CSVImportIssue(rowNumber: row.rowNumber, message: "Unrecognized orchestra status “\(statusField.value)”; the existing value was kept."))
            }
        }

        let explicitPrimary = field(in: row, aliases: primaryAliases).flatMap { parseBoolean($0.value) }
        if let explicitPrimary {
            affiliation.isPrimary = explicitPrimary
        } else if recipient.affiliations?.contains(where: \.isPrimary) != true {
            affiliation.isPrimary = true
        }

        if affiliation.isPrimary {
            for otherAffiliation in recipient.affiliations ?? [] where otherAffiliation !== affiliation {
                otherAffiliation.isPrimary = false
            }
        }
    }

    private struct CSVField {
        let value: String
    }

    private static func field(in row: CSVRow, aliases: [String]) -> CSVField? {
        for alias in aliases {
            let key = CSVRow.normalizedHeader(alias)
            if let value = row.valuesByHeader[key] {
                return CSVField(value: value.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        return nil
    }

    private static func value(in row: CSVRow, aliases: [String]) -> String? {
        field(in: row, aliases: aliases)?.value
    }

    private static func splitFullName(_ fullName: String) -> (first: String, last: String) {
        let trimmed = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        if let commaIndex = trimmed.firstIndex(of: ",") {
            let last = trimmed[..<commaIndex].trimmingCharacters(in: .whitespacesAndNewlines)
            let firstStart = trimmed.index(after: commaIndex)
            let first = trimmed[firstStart...].trimmingCharacters(in: .whitespacesAndNewlines)
            return (first, last)
        }

        let parts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        guard parts.count > 1 else {
            return (trimmed, "")
        }
        return (parts.dropLast().joined(separator: " "), parts.last ?? "")
    }

    private static func findMatchingRecipient(
        in index: RecipientIndex,
        firstName: String,
        lastName: String,
        displayName: String,
        email: String,
        street1: String,
        street2: String,
        city: String,
        state: String,
        postalCode: String,
        organizationName: String
    ) -> Recipient? {
        let rowEmail = normalizedName(email)
        let rowNames = personNameKeys(firstName: firstName, lastName: lastName, displayName: displayName)
        let rowHasCompletePersonalName = hasCompletePersonalName(firstName: firstName, lastName: lastName)
        let rowOrganization = normalizedName(organizationName)
        let rowAddressKey = completeAddressKey(
            street1: street1,
            street2: street2,
            city: city,
            state: state,
            postalCode: postalCode
        )

        func matchingEmailRecipient() -> Recipient? {
            guard !rowEmail.isEmpty else { return nil }
            let emailMatches = index.recipients(withEmail: rowEmail).filter { recipient in
                normalizedName(recipient.email) == rowEmail &&
                !namesConflict(recipient, rowNames: rowNames)
            }
            return emailMatches.count == 1 ? emailMatches[0] : nil
        }

        // An exact email outranks a display-label-only address match: household or
        // institution addressee labels are weak enough that the same email elsewhere
        // is more likely to identify the recipient.
        if !rowHasCompletePersonalName, let recipient = matchingEmailRecipient() {
            return recipient
        }

        // A matching personal name at a complete address is the strongest signal.
        // In particular, it outranks a shared email address and permits corrections
        // to a saved email.
        if let rowAddressKey, !rowNames.isEmpty {
            let addressMatches = index.recipients(named: rowNames).filter { recipient in
                let matchesPersonalName = hasCompletePersonalName(firstName: recipient.firstName, lastName: recipient.lastName) &&
                    !recipientPersonalNameKeys(recipient).isDisjoint(with: rowNames)
                return recipient.hasMailingAddress &&
                recipient.normalizedAddressKey == rowAddressKey &&
                !recipientNameKeys(recipient).isDisjoint(with: rowNames) &&
                (matchesPersonalName || emailsAreCompatible(recipient.email, rowEmail))
            }
            if addressMatches.count == 1 {
                return addressMatches[0]
            }
            if addressMatches.count > 1 && !rowEmail.isEmpty {
                let emailMatches = addressMatches.filter { normalizedName($0.email) == rowEmail }
                if emailMatches.count == 1 {
                    return emailMatches[0]
                }
            }
        }

        // Email is strong, but not strong enough to override contradictory personal
        // identity information (for example, a different person at a different address).
        if rowHasCompletePersonalName, let recipient = matchingEmailRecipient() {
            return recipient
        }

        // Exact-name matching keeps repeated imports idempotent. Conflicting addresses
        // or emails prevent the match; when no distinguishing information exists, a
        // single exact-name recipient is the least surprising upsert target.
        if !rowNames.isEmpty {
            let nameMatches = index.recipients(named: rowNames).filter { recipient in
                !recipientNameKeys(recipient).isDisjoint(with: rowNames) &&
                !addressesConflict(
                    recipient,
                    rowAddressKey: rowAddressKey,
                    street1: street1,
                    street2: street2,
                    city: city,
                    state: state,
                    postalCode: postalCode
                ) &&
                emailsAreCompatible(recipient.email, rowEmail)
            }
            if nameMatches.count == 1 {
                return nameMatches[0]
            }
        }

        // Organization-only rows need the organization plus compatible location data;
        // otherwise separate branches or offices would silently overwrite one another.
        if rowNames.isEmpty && !rowOrganization.isEmpty {
            let organizationRecipients = index.namelessRecipients(inOrganization: rowOrganization).filter { recipient in
                !addressesConflict(
                    recipient,
                    rowAddressKey: rowAddressKey,
                    street1: street1,
                    street2: street2,
                    city: city,
                    state: state,
                    postalCode: postalCode
                ) &&
                emailsAreCompatible(recipient.email, rowEmail)
            }

            if let rowAddressKey {
                let exactAddressMatches = organizationRecipients.filter {
                    $0.hasMailingAddress && $0.normalizedAddressKey == rowAddressKey
                }
                if exactAddressMatches.count == 1 {
                    return exactAddressMatches[0]
                }
                if exactAddressMatches.isEmpty {
                    let blankAddressMatches = organizationRecipients.filter { !$0.hasMailingAddress }
                    if blankAddressMatches.count == 1 {
                        return blankAddressMatches[0]
                    }
                }
            } else {
                if organizationRecipients.count == 1 {
                    return organizationRecipients[0]
                }
                let blankAddressMatches = organizationRecipients.filter { !$0.hasMailingAddress }
                if blankAddressMatches.count == 1 {
                    return blankAddressMatches[0]
                }
            }
        }

        return nil
    }

    /// Buckets recipients by the values a row can match on, so each row is
    /// compared with a few candidates instead of the whole directory.
    private struct RecipientIndex {
        private enum Key: Hashable {
            case email(String)
            case name(String)
            /// Only recipients without any name are matched by organization.
            case namelessInOrganization(String)
        }

        private var buckets: [Key: [ObjectIdentifier: Recipient]] = [:]
        private var keysByRecipient: [ObjectIdentifier: Set<Key>] = [:]

        /// Adds the recipient, or moves it after its matching values change.
        mutating func update(_ recipient: Recipient) {
            let id = ObjectIdentifier(recipient)
            for key in keysByRecipient[id] ?? [] {
                buckets[key]?[id] = nil
            }

            var keys: Set<Key> = []
            let email = normalizedName(recipient.email)
            if !email.isEmpty {
                keys.insert(.email(email))
            }
            let names = recipientNameKeys(recipient)
            keys.formUnion(names.map(Key.name))
            if names.isEmpty {
                for affiliation in recipient.affiliations ?? [] {
                    keys.insert(.namelessInOrganization(normalizedName(affiliation.organization?.name ?? "")))
                }
            }

            for key in keys {
                buckets[key, default: [:]][id] = recipient
            }
            keysByRecipient[id] = keys
        }

        func recipients(withEmail email: String) -> [Recipient] {
            Array(buckets[.email(email), default: [:]].values)
        }

        func recipients(named names: Set<String>) -> [Recipient] {
            var matches: [ObjectIdentifier: Recipient] = [:]
            for name in names {
                matches.merge(buckets[.name(name), default: [:]]) { current, _ in current }
            }
            return Array(matches.values)
        }

        func namelessRecipients(inOrganization organization: String) -> [Recipient] {
            Array(buckets[.namelessInOrganization(organization), default: [:]].values)
        }
    }

    private static func completeAddressKey(
        street1: String,
        street2: String,
        city: String,
        state: String,
        postalCode: String
    ) -> String? {
        guard !street1.isEmpty && !city.isEmpty && !state.isEmpty && !postalCode.isEmpty else {
            return nil
        }
        return AddressNormalization.normalizedAddressKey(
            street1: street1,
            street2: street2,
            city: city,
            state: state,
            postalCode: postalCode
        )
    }

    private static func hasCompletePersonalName(firstName: String, lastName: String) -> Bool {
        !normalizedName(firstName).isEmpty && !normalizedName(lastName).isEmpty
    }

    private static func personalNameKeys(firstName: String, lastName: String) -> Set<String> {
        let splitName = normalizedName([firstName, lastName].filter { !$0.isEmpty }.joined(separator: " "))
        return splitName.isEmpty ? [] : [splitName]
    }

    private static func personNameKeys(firstName: String, lastName: String, displayName: String) -> Set<String> {
        let splitNames = personalNameKeys(firstName: firstName, lastName: lastName)
        if !splitNames.isEmpty {
            return splitNames
        }
        let normalizedDisplayName = normalizedName(displayName)
        return normalizedDisplayName.isEmpty ? [] : [normalizedDisplayName]
    }

    private static func recipientPersonalNameKeys(_ recipient: Recipient) -> Set<String> {
        personalNameKeys(firstName: recipient.firstName, lastName: recipient.lastName)
    }

    private static func recipientNameKeys(_ recipient: Recipient) -> Set<String> {
        var keys = personNameKeys(
            firstName: recipient.firstName,
            lastName: recipient.lastName,
            displayName: recipient.displayNameOverride
        )
        let normalizedDisplayName = normalizedName(recipient.displayNameOverride)
        if !normalizedDisplayName.isEmpty {
            keys.insert(normalizedDisplayName)
        }
        return keys
    }

    private static func addressesConflict(
        _ recipient: Recipient,
        rowAddressKey: String?,
        street1: String,
        street2: String,
        city: String,
        state: String,
        postalCode: String
    ) -> Bool {
        if let rowAddressKey, recipient.hasMailingAddress, recipient.normalizedAddressKey != rowAddressKey {
            return true
        }

        func populatedValuesConflict(_ rowValue: String, _ recipientValue: String, isPostalCode: Bool = false) -> Bool {
            let normalizedRowValue = normalizedName(isPostalCode ? AddressNormalization.normalizePostalCode(rowValue) : rowValue)
            let normalizedRecipientValue = normalizedName(isPostalCode ? AddressNormalization.normalizePostalCode(recipientValue) : recipientValue)
            return !normalizedRowValue.isEmpty && !normalizedRecipientValue.isEmpty && normalizedRowValue != normalizedRecipientValue
        }

        return populatedValuesConflict(street1, recipient.street1) ||
            populatedValuesConflict(street2, recipient.street2) ||
            populatedValuesConflict(city, recipient.city) ||
            populatedValuesConflict(state, recipient.state) ||
            populatedValuesConflict(postalCode, recipient.postalCode, isPostalCode: true)
    }

    private static func namesConflict(_ recipient: Recipient, rowNames: Set<String>) -> Bool {
        let recipientNames = recipientNameKeys(recipient)
        return !rowNames.isEmpty && !recipientNames.isEmpty && recipientNames.isDisjoint(with: rowNames)
    }

    private static func emailsAreCompatible(_ recipientEmail: String, _ rowEmail: String) -> Bool {
        let normalizedRecipientEmail = normalizedName(recipientEmail)
        return normalizedRecipientEmail.isEmpty || rowEmail.isEmpty || normalizedRecipientEmail == rowEmail
    }

    private static func normalizedName(_ value: String) -> String {
        value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .lowercased()
    }

    private static func enumValue<T: RawRepresentable & CaseIterable>(_ type: T.Type, _ value: String) -> T? where T.RawValue == String {
        let normalized = CSVRow.normalizedHeader(value)
        return type.allCases.first { CSVRow.normalizedHeader($0.rawValue) == normalized }
    }

    private static func parseBoolean(_ value: String) -> Bool? {
        switch CSVRow.normalizedHeader(value) {
        case "1", "true", "yes", "y", "primary":
            return true
        case "0", "false", "no", "n":
            return false
        default:
            return nil
        }
    }

    private static func organizationKind(in row: CSVRow) -> OrganizationKind? {
        guard let field = field(in: row, aliases: organizationKindAliases) else { return nil }
        return enumValue(OrganizationKind.self, field.value)
    }

    private static func inferredOrganizationKind(_ name: String) -> OrganizationKind {
        let normalized = normalizedName(name)
        if normalized.contains("local") {
            return .afmLocal
        }
        if normalized.contains("orchestra") || normalized.contains("symphony") ||
            normalized.contains("philharmonic") || normalized.contains("opera") ||
            normalized.contains("ballet") {
            return .orchestra
        }
        return .other
    }
}
