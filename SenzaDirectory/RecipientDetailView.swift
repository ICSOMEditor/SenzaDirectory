import SwiftUI
import SwiftData

struct RecipientDetailView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Bindable var recipient: Recipient

    var body: some View {
        Form {
            Section("Recipient") {
                TextField("First name", text: $recipient.firstName)
                TextField("Last name", text: $recipient.lastName)
                TextField("Display name override", text: $recipient.displayNameOverride)
                TextField("Email", text: $recipient.email)
            }

            Section("Mailing Address") {
                TextField("Street", text: $recipient.street1)
                TextField("Street line 2", text: $recipient.street2)
                TextField("City", text: $recipient.city)
                TextField("State", text: $recipient.state)
                TextField("ZIP/postal code", text: postalCodeBinding)
                LabeledContent("Eligible for mailing", value: recipient.isEligibleForMailing ? "Yes" : "No")
                    .foregroundStyle(recipient.isEligibleForMailing ? .primary : .secondary)
            }

            Section("Mailing Preferences") {
                Picker("Source", selection: $recipient.source) {
                    ForEach(RecipientSource.allCases) { source in
                        Text(source.displayName).tag(source)
                    }
                }
                Picker("Delivery", selection: $recipient.deliveryPreference) {
                    ForEach(DeliveryPreference.allCases) { preference in
                        Text(preference.displayName).tag(preference)
                    }
                }
                TextField("Removed in issue", text: $recipient.removedInIssue)
            }

            Section("Affiliations") {
                if let affiliations = recipient.affiliations, !affiliations.isEmpty {
                    ForEach(affiliations) { affiliation in
                        AffiliationEditor(affiliation: affiliation)
                    }
                } else {
                    Text("No affiliations")
                        .foregroundStyle(.secondary)
                }
                Button("Add Affiliation", systemImage: "plus", action: addAffiliation)
            }

            if let returns = recipient.mailReturns, !returns.isEmpty {
                Section("Returned Mail") {
                    ForEach(returns) { mailReturn in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(mailReturn.issueCode.isEmpty ? "Returned mail" : "Returned in \(mailReturn.issueCode)")
                                .font(.headline)
                            Text("\(mailReturn.street1), \(mailReturn.city), \(mailReturn.state) \(mailReturn.postalCode)")
                                .font(.subheadline)
                            Text(mailReturn.recordedAt.formatted(date: .abbreviated, time: .omitted))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Section("Notes") {
                TextEditor(text: $recipient.notes)
                    .frame(minHeight: 90)
            }

            Section {
                Button("Delete Recipient", role: .destructive) {
                    modelContext.delete(recipient)
                    dismiss()
                }
            }
        }
        .navigationTitle(recipient.fullName.isEmpty ? recipient.mailingCompany : recipient.fullName)
#if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
#endif
    }

    private func addAffiliation() {
        let organization = Organization(name: "New Organization", kind: .other)
        let affiliation = Affiliation(
            organization: organization,
            isPrimary: recipient.affiliations?.isEmpty != false
        )
        if recipient.affiliations == nil {
            recipient.affiliations = [affiliation]
        } else {
            recipient.affiliations?.append(affiliation)
        }
        affiliation.recipient = recipient
        modelContext.insert(organization)
        modelContext.insert(affiliation)
    }

    private var postalCodeBinding: Binding<String> {
        Binding(
            get: { recipient.postalCode },
            set: { newValue in
                recipient.postalCode = AddressNormalization.normalizePostalCode(newValue)
                recipient.updatedAt = Date()
            }
        )
    }
}

private struct AffiliationEditor: View {
    @Bindable var affiliation: Affiliation

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            TextField("Organization", text: organizationNameBinding)
                .font(.headline)
            Picker("Organization type", selection: organizationKindBinding) {
                ForEach(OrganizationKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }
            TextField("Title or role", text: $affiliation.title)
            Picker("Orchestra status", selection: orchestraStatusBinding) {
                Text("Not applicable").tag(OrchestraMemberStatus?.none)
                ForEach(OrchestraMemberStatus.allCases) { status in
                    Text(status.displayName).tag(OrchestraMemberStatus?.some(status))
                }
            }
            Toggle("Primary affiliation", isOn: primaryBinding)
        }
        .padding(.vertical, 4)
    }

    private var organizationNameBinding: Binding<String> {
        Binding(
            get: { affiliation.organization?.name ?? "" },
            set: { newValue in
                affiliation.organization?.name = newValue
            }
        )
    }

    private var organizationKindBinding: Binding<OrganizationKind> {
        Binding(
            get: { affiliation.organization?.kind ?? .other },
            set: { newValue in
                affiliation.organization?.kind = newValue
            }
        )
    }

    private var orchestraStatusBinding: Binding<OrchestraMemberStatus?> {
        Binding(
            get: { affiliation.orchestraStatus },
            set: { affiliation.orchestraStatus = $0 }
        )
    }

    private var primaryBinding: Binding<Bool> {
        Binding(
            get: { affiliation.isPrimary },
            set: { isPrimary in
                affiliation.isPrimary = isPrimary
                guard isPrimary else { return }
                for otherAffiliation in affiliation.recipient?.affiliations ?? [] where otherAffiliation !== affiliation {
                    otherAffiliation.isPrimary = false
                }
            }
        )
    }
}
