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
}
