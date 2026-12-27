import Foundation
import SwiftData
import Testing
@testable import SenzaDirectory

@MainActor
struct SenzaDirectoryTests {

    private func makeTestContext() throws -> ModelContext {
        let container = try SenzaSchema.makeContainer(inMemory: true)
        return ModelContext(container)
    }

    @Test func postalCodeNormalizationRestoresLeadingZeroAndStripsDecimal() {
        #expect(AddressNormalization.normalizePostalCode("6901") == "06901")
        #expect(AddressNormalization.normalizePostalCode("10023.0") == "10023")
        #expect(AddressNormalization.normalizePostalCode("2115.0") == "02115")
        #expect(AddressNormalization.normalizePostalCode("01003-9277") == "01003-9277")
        #expect(AddressNormalization.normalizePostalCode("  00909 ") == "00909")
    }

    @Test func multiOrchestraRecipientSupportsDistinctStatusesAndPrimarySelection() throws {
        let context = try makeTestContext()

        let lyricOpera = Organization(name: "Chicago Lyric Opera Orchestra", kind: .orchestra)
        let grantPark = Organization(name: "Grant Park Orchestra", kind: .orchestra)
        let musician = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601",
            source: .icsomInfo
        )

        context.insert(lyricOpera)
        context.insert(grantPark)
        context.insert(musician)

        let activeAffiliation = Affiliation(
            recipient: musician,
            organization: lyricOpera,
            orchestraStatus: .active,
            isPrimary: true
        )
        let emeritusAffiliation = Affiliation(
            recipient: musician,
            organization: grantPark,
            orchestraStatus: .emeritus,
            isPrimary: false
        )
        context.insert(activeAffiliation)
        context.insert(emeritusAffiliation)
        try context.save()

        #expect(musician.affiliations?.count == 2)
        #expect(musician.primaryAffiliation?.organization?.name == "Chicago Lyric Opera Orchestra")
        #expect(musician.primaryAffiliation?.orchestraStatus == .active)
        #expect(musician.mailingCompany == "Chicago Lyric Opera Orchestra")
        #expect(musician.isEligibleForMailing == true)
    }

    @Test func afmLocalOfficerUsesTitleWithoutOrchestraStatus() throws {
        let context = try makeTestContext()

        let local = Organization(name: "AFM Local 47", kind: .afmLocal)
        let officer = Recipient(
            firstName: "Alex",
            lastName: "Smith",
            street1: "3220 Winona Ave",
            city: "Burbank",
            state: "CA",
            postalCode: "91504",
            source: .afmLocal
        )
        let affiliation = Affiliation(
            recipient: officer,
            organization: local,
            title: "Secretary-Treasurer",
            isPrimary: true
        )

        context.insert(local)
        context.insert(officer)
        context.insert(affiliation)
        try context.save()

        #expect(officer.mailingTitle == "Secretary-Treasurer")
        #expect(officer.mailingCompany == "AFM Local 47")
        #expect(affiliation.orchestraStatus == nil)
    }

    @Test func returnedMailBlacklistsUntilAddressChanges() throws {
        let context = try makeTestContext()

        let recipient = Recipient(
            firstName: "Pat",
            lastName: "Lee",
            street1: "123 Old Rd",
            city: "Boston",
            state: "MA",
            postalCode: "2115",
            source: .icsomInfo
        )
        context.insert(recipient)
        try context.save()

        #expect(recipient.postalCode == "02115")
        #expect(recipient.isEligibleForMailing == true)

        recipient.recordMailReturn(issueCode: "64-1/2")
        try context.save()

        #expect(recipient.hasReturnForCurrentAddress == true)
        #expect(recipient.isEligibleForMailing == false)

        // Updating to a new address clears the blacklist while preserving return history.
        recipient.updateAddress(
            street1: "456 New Ave",
            street2: "Apt 2B",
            city: "Boston",
            state: "MA",
            postalCode: "02116"
        )
        try context.save()

        #expect(recipient.mailReturns?.count == 1)
        #expect(recipient.hasReturnForCurrentAddress == false)
        #expect(recipient.isEligibleForMailing == true)
    }

    @Test func deliveryPreferenceSuppressesPrintMailing() throws {
        let context = try makeTestContext()

        let recipient = Recipient(
            firstName: "Sam",
            lastName: "Rivera",
            street1: "500 Oak St",
            city: "Austin",
            state: "TX",
            postalCode: "78701",
            source: .icsomInfo,
            deliveryPreference: .onlineOnly
        )
        context.insert(recipient)
        try context.save()

        #expect(recipient.isEligibleForMailing == false)

        recipient.deliveryPreference = .doNotMail
        #expect(recipient.isEligibleForMailing == false)

        recipient.deliveryPreference = .print
        #expect(recipient.isEligibleForMailing == true)
    }

    @Test func deletingRecipientCascadesAffiliationsAndReturnsWithoutDeletingOrganization() throws {
        let context = try makeTestContext()

        let org = Organization(name: "Oregon Symphony", kind: .orchestra)
        let recipient = Recipient(
            firstName: "Chris",
            lastName: "Morgan",
            street1: "789 Pine St",
            city: "Portland",
            state: "OR",
            postalCode: "97205",
            source: .icsomInfo
        )
        let affiliation = Affiliation(
            recipient: recipient,
            organization: org,
            orchestraStatus: .active,
            isPrimary: true
        )

        context.insert(org)
        context.insert(recipient)
        context.insert(affiliation)
        recipient.recordMailReturn(issueCode: "63-3")
        try context.save()

        context.delete(recipient)
        try context.save()

        let remainingOrgs = try context.fetch(FetchDescriptor<Organization>())
        let remainingAffiliations = try context.fetch(FetchDescriptor<Affiliation>())
        let remainingReturns = try context.fetch(FetchDescriptor<MailReturn>())

        #expect(remainingOrgs.count == 1)
        #expect(remainingAffiliations.isEmpty)
        #expect(remainingReturns.isEmpty)
    }

    @Test func csvParserHandlesQuotedCommasNewlinesAndEscapedQuotes() throws {
        let table = try RecipientCSVParser.parse("first_name,last_name,notes\nJane,Doe,\"Line one\nLine \"\"two\"\"\"\nPat,Smith,\"Chicago, IL\"\n")

        #expect(table.rows.count == 2)
        #expect(table.rows[0].valuesByHeader["first_name"] == "Jane")
        #expect(table.rows[0].valuesByHeader["notes"] == "Line one\nLine \"two\"")
        #expect(table.rows[1].valuesByHeader["notes"] == "Chicago, IL")
    }

    @Test func csvParserHandlesCRLFRowBreaks() throws {
        let table = try RecipientCSVParser.parse("first_name,last_name\r\nJane,Doe\r\nPat,Smith\r\n")

        #expect(table.rows.count == 2)
        #expect(table.rows[0].valuesByHeader["last_name"] == "Doe")
        #expect(table.rows[1].valuesByHeader["first_name"] == "Pat")
    }

    @Test func csvImportCreatesRecipientOrganizationAndPrimaryAffiliation() throws {
        let context = try makeTestContext()
        let table = try RecipientCSVParser.parse("""
        First Name,Last Name,Email,Address,City,State,ZIP,Orchestra,Status,Source,Delivery Preference
        Jane,Doe,jane@example.org,100 Main St,Chicago,IL,60601,Chicago Lyric Opera Orchestra,Active,ICSOM.info,Print
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())
        let organizations = try context.fetch(FetchDescriptor<Organization>())

        #expect(summary.insertedRecipients == 1)
        #expect(summary.createdOrganizations == 1)
        #expect(recipients.count == 1)
        #expect(organizations.count == 1)
        #expect(recipients[0].fullName == "Jane Doe")
        #expect(recipients[0].primaryAffiliation?.organization?.name == "Chicago Lyric Opera Orchestra")
        #expect(recipients[0].primaryAffiliation?.orchestraStatus == .active)
        #expect(recipients[0].primaryAffiliation?.isPrimary == true)
        #expect(recipients[0].isEligibleForMailing == true)
    }

    @Test func csvImportDoesNotMergeDifferentPeopleSharingAnAddress() throws {
        let context = try makeTestContext()
        let existing = Recipient(
            firstName: "Alex",
            lastName: "Smith",
            email: "alex@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(existing)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,email,street1,city,state,postal_code
        Jordan,Smith,jordan@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(summary.updatedRecipients == 0)
        #expect(recipients.count == 2)
        #expect(existing.firstName == "Alex")
        #expect(existing.email == "alex@example.org")
    }

    @Test func csvImportDoesNotUseStaleAddressAfterRecipientMoves() throws {
        let context = try makeTestContext()
        let existing = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            email: "jane@example.org",
            street1: "100 Old St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(existing)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,email,street1,city,state,postal_code
        Jane,Doe,jane@example.org,200 New Ave,Chicago,IL,60602
        John,Roe,john@example.org,100 Old St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(existing.street1 == "200 New Ave")
        let importedNewOccupant = recipients.contains { $0.fullName == "John Roe" && $0.street1 == "100 Old St" }
        #expect(importedNewOccupant)
    }

    @Test func csvImportPrefersMatchingNameAndAddressOverSharedEmail() throws {
        let context = try makeTestContext()
        let alice = Recipient(
            firstName: "Alice",
            lastName: "Smith",
            email: "shared@example.org",
            street1: "100 Alice Ave",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let bob = Recipient(
            firstName: "Bob",
            lastName: "Smith",
            street1: "200 Bob Ave",
            city: "Chicago",
            state: "IL",
            postalCode: "60602"
        )
        context.insert(alice)
        context.insert(bob)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,email,street1,city,state,postal_code
        Bob,Smith,shared@example.org,200 Bob Ave,Chicago,IL,60602
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 1)
        #expect(alice.firstName == "Alice")
        #expect(alice.street1 == "100 Alice Ave")
        #expect(bob.email == "shared@example.org")
    }

    @Test func csvImportPreservesDistinctOrganizationMailingLocations() throws {
        let context = try makeTestContext()
        let organization = Organization(name: "Example Library", kind: .institution)
        let firstLocation = Recipient(
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let affiliation = Affiliation(recipient: firstLocation, organization: organization, isPrimary: true)
        context.insert(organization)
        context.insert(firstLocation)
        context.insert(affiliation)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        organization,street1,city,state,postal_code
        Example Library,200 Branch Ave,Chicago,IL,60602
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(firstLocation.street1 == "100 Main St")
    }

    @Test func repeatedNameOnlyCSVImportDoesNotDuplicateRecipients() throws {
        let context = try makeTestContext()
        let table = try RecipientCSVParser.parse("""
        first_name,last_name
        Jane,Doe
        """)

        _ = try RecipientCSVImporter.importRows(table.rows, into: context)
        let secondSummary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(secondSummary.insertedRecipients == 0)
        #expect(secondSummary.updatedRecipients == 1)
        #expect(recipients.count == 1)
    }

    @Test func csvImportAppliesEmailCorrectionWhenNameAndAddressMatch() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            email: "old@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,email,street1,city,state,postal_code
        Jane,Doe,new@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 1)
        #expect(recipient.email == "new@example.org")
    }

    @Test func csvImportUpdatesDisplayNameWhenSplitNameAndAddressMatch() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,display_name,street1,city,state,postal_code
        Jane,Doe,Dr. Jane Doe,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 1)
        #expect(recipient.displayNameOverride == "Dr. Jane Doe")
    }

    @Test func csvImportClearsOldStreet2WhenPrimaryAddressChanges() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            email: "jane@example.org",
            street1: "100 Old St",
            street2: "Apt 4B",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,email,street1,street2,city,state,postal_code
        Jane,Doe,jane@example.org,200 New Ave,,Chicago,IL,60602
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 1)
        #expect(recipient.street1 == "200 New Ave")
        #expect(recipient.street2 == "")
    }

    @Test func csvImportTreatsSpreadsheetZipFormattingAsSameAddress() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            email: "jane@example.org",
            street1: "100 Main St",
            street2: "Apt 4B",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,email,street1,street2,city,state,postal_code
        Jane,Doe,jane@example.org,100 Main St,,Chicago,IL,60601.0
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 1)
        #expect(recipient.postalCode == "60601")
        #expect(recipient.street2 == "Apt 4B")
    }

    @Test func csvImportAppliesCorrectedFullNameWhenSplitCellsAreBlank() throws {
        let context = try makeTestContext()
        let recipient = Recipient(firstName: "Jane", lastName: "Smith", email: "jane@example.org")
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,full_name,email
        ,,Jane Doe,jane@example.org
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 1)
        #expect(recipient.firstName == "Jane")
        #expect(recipient.lastName == "Doe")
    }

    @Test func csvImportDoesNotMergeDifferentPersonalNamesSharingDisplayLabel() throws {
        let context = try makeTestContext()
        let existing = Recipient(
            firstName: "Alice",
            lastName: "Smith",
            displayNameOverride: "Smith Family",
            email: "alice@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(existing)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,display_name,email,street1,city,state,postal_code
        Bob,Jones,Smith Family,bob@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(existing.firstName == "Alice")
        #expect(existing.email == "alice@example.org")
    }

    @Test func csvImportMatchesSavedAddresseeWhenPersonalNamesAreAbsent() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            displayNameOverride: "Jane & John Doe",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        display_name,street1,city,state,postal_code,notes
        Jane & John Doe,100 Main St,Chicago,IL,60601,Updated note
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 0)
        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 1)
        #expect(recipient.notes == "Updated note")
    }

    @Test func csvImportDoesNotOverwriteRecipientWhenAddresseeEmailConflicts() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Alice",
            lastName: "Smith",
            displayNameOverride: "Smith Family",
            email: "alice@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        display_name,email,street1,city,state,postal_code
        Smith Family,bob@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(recipient.firstName == "Alice")
        #expect(recipient.email == "alice@example.org")
    }

    @Test func csvImportDoesNotUseSharedEmailWhenAddresseeNamesAnotherPerson() throws {
        let context = try makeTestContext()
        let sharedEmailHolder = Recipient(
            firstName: "Bob",
            lastName: "Jones",
            email: "family@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let namedRecipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(sharedEmailHolder)
        context.insert(namedRecipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        display_name,email,street1,city,state,postal_code
        Jane Doe,family@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 0)
        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(sharedEmailHolder.firstName == "Bob")
        #expect(namedRecipient.email == "family@example.org")
    }

    @Test func csvImportPrefersExactEmailOverSharedAddresseeAtRowAddress() throws {
        let context = try makeTestContext()
        let blankEmailAtAddress = Recipient(
            displayNameOverride: "Smith Family",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let otherEmailAtAddress = Recipient(
            displayNameOverride: "Smith Family",
            email: "alice@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let exactEmailElsewhere = Recipient(
            displayNameOverride: "Smith Family",
            email: "bob@example.org",
            street1: "200 Other Ave",
            city: "Chicago",
            state: "IL",
            postalCode: "60602"
        )
        context.insert(blankEmailAtAddress)
        context.insert(otherEmailAtAddress)
        context.insert(exactEmailElsewhere)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        display_name,email,street1,city,state,postal_code
        Smith Family,bob@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 0)
        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 3)
        #expect(blankEmailAtAddress.email == "")
        #expect(otherEmailAtAddress.email == "alice@example.org")
        #expect(exactEmailElsewhere.street1 == "100 Main St")
    }

    @Test func csvImportTreatsAddresseeMatchingPersonalNameAsStrongIdentity() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            email: "old@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        display_name,email,street1,city,state,postal_code
        Jane Doe,new@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 0)
        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 1)
        #expect(recipient.email == "new@example.org")
    }

    @Test func csvImportDoesNotTreatSurnameOnlyAddresseeAsStrongIdentity() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            lastName: "Doe",
            email: "jane@example.org",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        display_name,email,street1,city,state,postal_code
        Doe,john@example.org,100 Main St,Chicago,IL,60601
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(recipient.email == "jane@example.org")
    }

    @Test func csvImportDoesNotMergeOrganizationBranchesWithDifferentPartialAddresses() throws {
        let context = try makeTestContext()
        let organization = Organization(name: "Example Library", kind: .institution)
        let existing = Recipient(
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let affiliation = Affiliation(recipient: existing, organization: organization, isPrimary: true)
        context.insert(organization)
        context.insert(existing)
        context.insert(affiliation)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        organization,street1,city,state
        Example Library,200 Branch Ave,Chicago,IL
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(existing.street1 == "100 Main St")
    }

    @Test func blankCSVAddressCellsDoNotEraseExistingAddress() throws {
        let context = try makeTestContext()
        let organization = Organization(name: "Example Library", kind: .institution)
        let recipient = Recipient(
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let affiliation = Affiliation(recipient: recipient, organization: organization, isPrimary: true)
        context.insert(organization)
        context.insert(recipient)
        context.insert(affiliation)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        organization,street1,city,state,postal_code
        Example Library,,,,
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 1)
        #expect(recipient.street1 == "100 Main St")
        #expect(recipient.city == "Chicago")
        #expect(recipient.state == "IL")
        #expect(recipient.postalCode == "60601")
        #expect(recipient.isEligibleForMailing == true)
    }

    @Test func csvImportDoesNotMergeNamesakesWithConflictingPartialAddresses() throws {
        let context = try makeTestContext()
        let existing = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL"
        )
        context.insert(existing)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,street1,city,state
        Jane,Doe,200 Other Ave,Chicago,IL
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(recipients.count == 2)
        #expect(existing.street1 == "100 Main St")
    }

    @Test func addresslessOrganizationRowUpdatesSingleLocatedRecipient() throws {
        let context = try makeTestContext()
        let organization = Organization(name: "Example Library", kind: .institution)
        let recipient = Recipient(
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        let affiliation = Affiliation(recipient: recipient, organization: organization, isPrimary: true)
        context.insert(organization)
        context.insert(recipient)
        context.insert(affiliation)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        organization,notes
        Example Library,Updated note
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 0)
        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 1)
        #expect(recipient.notes == "Updated note")
    }

    @Test func csvImportUsesFullNameWhenSplitNameColumnsAreBlank() throws {
        let context = try makeTestContext()
        let recipient = Recipient(firstName: "Jane", lastName: "Doe", email: "jane@example.org")
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,full_name,email
        ,,Jane Doe,jane@example.org
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 1)
        #expect(recipient.firstName == "Jane")
        #expect(recipient.lastName == "Doe")
    }

    @Test func csvImportIgnoresMalformedEmptyFullName() throws {
        let context = try makeTestContext()
        let recipient = Recipient(firstName: "Jane", lastName: "Smith", email: "jane@example.org")
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        full_name,email,organization
        ",",jane@example.org,Example Orchestra
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 1)
        #expect(recipient.firstName == "Jane")
        #expect(recipient.lastName == "Smith")
    }

    @Test func csvImportUpdatesExistingRecipientInsteadOfDuplicatingMatchingAddress() throws {
        let context = try makeTestContext()
        let recipient = Recipient(
            firstName: "Jane",
            lastName: "Doe",
            street1: "100 Main St",
            city: "Chicago",
            state: "IL",
            postalCode: "60601"
        )
        context.insert(recipient)
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,street1,city,state,postal_code,email
        Jane,Doe,100 Main St,Chicago,IL,60601,jane@example.org
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 0)
        #expect(summary.updatedRecipients == 1)
        #expect(recipients.count == 1)
        #expect(recipients[0].email == "jane@example.org")
    }

    @Test func csvImportSupportsDirectoryWebsiteHeaderLayout() throws {
        let context = try makeTestContext()
        let table = try RecipientCSVParser.parse("""
        LastName,FirstName,FullName,,Organization/Orchestra,Street1,Street2,City,State,Zip,Status
        Morales,Elena,Elena Morales,,Chicago Symphony Orchestra,220 S Michigan Ave,Apt 4B,Chicago,IL,60604,Active
        Park,David,David Park,,Boston Symphony Orchestra,301 Massachusetts Ave,,Boston,MA,2115,Active - On Leave
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())
        let organizations = try context.fetch(FetchDescriptor<Organization>())

        #expect(summary.insertedRecipients == 2)
        #expect(summary.createdOrganizations == 2)
        #expect(summary.issues.isEmpty)
        #expect(organizations.count == 2)

        let elena = try #require(recipients.first { $0.lastName == "Morales" })
        #expect(elena.firstName == "Elena")
        #expect(elena.mailingCompany == "Chicago Symphony Orchestra")
        #expect(elena.primaryAffiliation?.orchestraStatus == .active)
        #expect(elena.street2 == "Apt 4B")

        let david = try #require(recipients.first { $0.lastName == "Park" })
        #expect(david.firstName == "David")
        #expect(david.postalCode == "02115")
        #expect(david.mailingCompany == "Boston Symphony Orchestra")
        #expect(david.primaryAffiliation?.orchestraStatus == .activeOnLeave)
    }

    @Test func csvParserSupportsTabDelimitedDirectoryExports() throws {
        let context = try makeTestContext()
        let tsv = [
            "LastName\tFirstName\tFullName\t\tOrganization/Orchestra\tStreet1\tStreet2\tCity\tState\tZip\tStatus",
            "Chen\tMaya\tMaya Chen\t\tThe Cleveland Orchestra\t11001 Euclid Ave\tSuite 200\tCleveland\tOH\t44106\tEmeritus"
        ].joined(separator: "\n")

        let table = try RecipientCSVParser.parse(tsv)
        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 1)
        #expect(summary.createdOrganizations == 1)
        #expect(summary.issues.isEmpty)
        #expect(recipients.count == 1)
        #expect(recipients[0].firstName == "Maya")
        #expect(recipients[0].lastName == "Chen")
        #expect(recipients[0].mailingCompany == "The Cleveland Orchestra")
        #expect(recipients[0].primaryAffiliation?.orchestraStatus == .emeritus)
    }

    @Test func csvParserIgnoresLeadingTabOnlyBlankLines() throws {
        let table = try RecipientCSVParser.parse("\t\t\nfirst_name,last_name\nJane,Doe\n")

        #expect(table.rows.count == 1)
        #expect(table.rows[0].valuesByHeader["first_name"] == "Jane")
        #expect(table.rows[0].valuesByHeader["last_name"] == "Doe")
    }

    @Test func csvParserPreservesMidFieldQuotesInUnquotedTSVFields() throws {
        let table = try RecipientCSVParser.parse("first_name\tlast_name\tnotes\nJane\tDoe\t12\" viola\n")

        #expect(table.rows.count == 1)
        #expect(table.rows[0].valuesByHeader["notes"] == "12\" viola")
    }

    @Test func csvParserHandlesSpacesBeforeQuotedFields() throws {
        let table = try RecipientCSVParser.parse("first_name,last_name,street2,city\nJane,Doe, \"Suite 400, North Tower\",New York\n")

        #expect(table.rows.count == 1)
        #expect(table.rows[0].valuesByHeader["street2"] == "Suite 400, North Tower")
        #expect(table.rows[0].valuesByHeader["city"] == "New York")
    }

    @Test func csvImportSupportsCompanyTitleSourceHeaderLayout() throws {
        let context = try makeTestContext()
        let table = try RecipientCSVParser.parse("""
        Last,First,Full Name,Title,Company,Street1,Street2,City,State,Zip,Source
        Brooks,Rachel,Rachel Brooks,President,AFM Local 802,322 W 48th St,"Suite 400, North Tower",New York,NY,10036,AFM Local
        Foster,Miriam,Miriam Foster,Dean of Music,Curtis Institute of Music,1726 Locust St,,Philadelphia,PA,19103,Subscription
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)
        let recipients = try context.fetch(FetchDescriptor<Recipient>())

        #expect(summary.insertedRecipients == 2)
        #expect(summary.createdOrganizations == 2)
        #expect(summary.issues.isEmpty)

        let rachel = try #require(recipients.first { $0.lastName == "Brooks" })
        #expect(rachel.firstName == "Rachel")
        #expect(rachel.mailingTitle == "President")
        #expect(rachel.mailingCompany == "AFM Local 802")
        #expect(rachel.primaryAffiliation?.organization?.kind == .afmLocal)
        #expect(rachel.source == .afmLocal)
        #expect(rachel.street2 == "Suite 400, North Tower")

        let miriam = try #require(recipients.first { $0.lastName == "Foster" })
        #expect(miriam.mailingTitle == "Dean of Music")
        #expect(miriam.mailingCompany == "Curtis Institute of Music")
        #expect(miriam.source == .subscription)
    }

    @Test func csvImportMatchesLaterRowsAgainstValuesChangedByEarlierRows() throws {
        let context = try makeTestContext()
        context.insert(Recipient(firstName: "Jane", lastName: "Doe", email: "old@example.org",
                                 street1: "100 Main St", city: "Chicago", state: "IL", postalCode: "60601"))
        try context.save()

        let table = try RecipientCSVParser.parse("""
        first_name,last_name,organization,email,street1,city,state,zip
        Jane,Doe,,new@example.org,100 Main St,Chicago,IL,60601
        ,,Chicago Library,new@example.org,,,,
        ,,Boston Library,old@example.org,,,,
        """)
        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.updatedRecipients == 2)
        #expect(summary.insertedRecipients == 1)
    }

    @Test func csvImportMatchesOrganizationOnlyRowsCreatedInTheSameFile() throws {
        let context = try makeTestContext()
        let table = try RecipientCSVParser.parse("""
        first_name,last_name,organization,city
        ,,Juilliard Library,
        ,,Juilliard Library,New York
        Ada,Lovelace,Juilliard Library,
        ,,Juilliard Library,
        """)

        let summary = try RecipientCSVImporter.importRows(table.rows, into: context)

        #expect(summary.insertedRecipients == 2)
        #expect(summary.updatedRecipients == 2)
    }

    private func makeDirectory(
        settleDelay: Duration = .seconds(60)
    ) throws -> (ModelContext, RecipientDirectory, [Recipient]) {
        let context = try makeTestContext()
        let recipients = ["Adams", "Brown", "Clark"].map { name in
            Recipient(firstName: "Pat", lastName: name, street1: "1 Main St",
                      city: "Boston", state: "MA", postalCode: "02115")
        }
        recipients.forEach(context.insert)
        try context.save()

        let directory = RecipientDirectory(settleDelay: settleDelay)
        directory.arrange(searchText: "", sortOrder: [KeyPathComparator(\RecipientTableRow.lastName)])
        directory.update(recipients: recipients)
        return (context, directory, recipients)
    }

    /// Lets the directory's queued change handling run.
    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    @Test func directorySortsAndSearchesRows() throws {
        let (context, directory, recipients) = try makeDirectory()
        let organization = Organization(name: "Utah Symphony", kind: .orchestra)
        context.insert(organization)
        context.insert(Affiliation(recipient: recipients[2], organization: organization, isPrimary: true))
        try context.save()

        directory.arrange(searchText: "", sortOrder: [KeyPathComparator(\RecipientTableRow.lastName, order: .reverse)])
        #expect(directory.rows.map(\.lastName) == ["Clark", "Brown", "Adams"])

        directory.arrange(searchText: "  UTAH ", sortOrder: [KeyPathComparator(\RecipientTableRow.lastName)])
        #expect(directory.rows.map(\.lastName) == ["Clark"])
        #expect(directory.visibleRecipients.first === recipients[2])
    }

    @Test func directoryShowsEditsInPlaceThenReordersAfterEditsSettle() async throws {
        let (_, directory, recipients) = try makeDirectory(settleDelay: .milliseconds(500))

        recipients[0].lastName = "Young"
        try await settle()
        directory.commitChanges()
        #expect(directory.rows.map(\.lastName) == ["Young", "Brown", "Clark"])

        // A refetch that only reorders the same recipients moves nothing.
        directory.update(recipients: recipients.reversed())
        #expect(directory.rows.map(\.lastName) == ["Young", "Brown", "Clark"])

        // A second edit to the same row is noticed too.
        recipients[0].lastName = "Zimmer"
        try await Task.sleep(for: .milliseconds(1500))
        #expect(directory.rows.map(\.lastName) == ["Brown", "Clark", "Zimmer"])
    }

    @Test func directoryShowsRelationshipDrivenValuesWithoutWaiting() async throws {
        let (context, directory, recipients) = try makeDirectory()
        let recipient = recipients[0]
        let first = Organization(name: "Utah Symphony", kind: .orchestra)
        let second = Organization(name: "Oregon Symphony", kind: .orchestra)
        context.insert(first)
        context.insert(second)

        let affiliation = Affiliation(isPrimary: true)
        context.insert(affiliation)
        affiliation.organization = first
        affiliation.recipient = recipient
        try await settle()
        #expect(directory.rows[0].mailingCompany == "Utah Symphony")

        affiliation.organization = second
        try await settle()
        #expect(directory.rows[0].mailingCompany == "Oregon Symphony")

        recipient.affiliations?.removeAll { $0 === affiliation }
        context.delete(affiliation)
        try await settle()
        #expect(directory.rows[0].mailingCompany == "")

        recipient.recordMailReturn(issueCode: "63-2")
        try await settle()
        #expect(directory.rows[0].isEligibleForMailing == false)

        recipient.street1 = "2 Main St"
        try await settle()
        #expect(directory.rows[0].isEligibleForMailing == true)

        recipient.deliveryPreference = .doNotMail
        try await settle()
        #expect(directory.rows[0].isEligibleForMailing == false)
    }

    @Test func directoryFollowsCSVImportUpdates() async throws {
        let (context, directory, recipients) = try makeDirectory(settleDelay: .milliseconds(50))
        let table = try RecipientCSVParser.parse("""
        first_name,last_name,email,organization
        Pat,Brown,pat@example.org,Utah Symphony
        """)

        _ = try RecipientCSVImporter.importRows(table.rows, into: context)
        try await settle()

        let row = try #require(directory.rows.first { $0.id == recipients[1].persistentModelID })
        #expect(row.email == "pat@example.org")
        #expect(row.mailingCompany == "Utah Symphony")
    }

    @Test func directoryDropsDeletedRecipientsAndAddsNewOnes() async throws {
        let (context, directory, recipients) = try makeDirectory()

        recipients[1].city = "Salem"
        context.delete(recipients[1])
        let added = Recipient(firstName: "Pat", lastName: "Baker")
        context.insert(added)
        try context.save()
        directory.update(recipients: [recipients[0], recipients[2], added])
        try await settle()

        #expect(directory.rows.map(\.lastName) == ["Adams", "Baker", "Clark"])
        #expect(directory.recipient(for: recipients[1].persistentModelID) == nil)
    }
}
