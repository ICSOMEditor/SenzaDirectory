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
        let affiliation = Affiliation(
            isPrimary: recipient.affiliations?.isEmpty != false
        )
        if recipient.affiliations == nil {
            recipient.affiliations = [affiliation]
        } else {
            recipient.affiliations?.append(affiliation)
        }
        affiliation.recipient = recipient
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
    @Environment(\.modelContext) private var modelContext
    @Bindable var affiliation: Affiliation
    @State private var isChoosingOrganization = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                isChoosingOrganization = true
            } label: {
                HStack {
                    if let organization = affiliation.organization {
                        Text(organization.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                    } else {
                        Text("Choose organization…")
                            .font(.headline)
                    }
                    Spacer()
                    if let organization = affiliation.organization {
                        Text(organization.kind.displayName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .buttonStyle(.plain)
            .sheet(isPresented: $isChoosingOrganization, onDismiss: discardIfEmpty) {
                OrganizationPicker(excluding: otherOrganizations) { organization in
                    if affiliation.organization !== organization {
                        affiliation.orchestraStatus = nil
                    }
                    affiliation.organization = organization
                }
            }

            if affiliation.organization == nil {
                Text("Pick an existing organization or type to create a new one.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            TextField("Title or role", text: $affiliation.title)
            if affiliation.organization?.kind == .orchestra {
                Picker("Orchestra status", selection: orchestraStatusBinding) {
                    Text("Not set").tag(OrchestraMemberStatus?.none)
                    ForEach(OrchestraMemberStatus.allCases) { status in
                        Text(status.displayName).tag(OrchestraMemberStatus?.some(status))
                    }
                }
            }
            Toggle("Primary affiliation", isOn: primaryBinding)
            Button("Remove Affiliation", role: .destructive) {
                affiliation.recipient?.affiliations?.removeAll { $0 === affiliation }
                modelContext.delete(affiliation)
            }
            .font(.caption)
        }
        .padding(.vertical, 4)
        .onAppear {
            if affiliation.organization == nil {
                isChoosingOrganization = true
            }
        }
    }

    /// Organizations the recipient is already affiliated with through other
    /// affiliations, so the picker cannot create a duplicate.
    private var otherOrganizations: [Organization] {
        (affiliation.recipient?.affiliations ?? [])
            .filter { $0 !== affiliation }
            .compactMap(\.organization)
    }

    /// Cancelling the picker on a never-assigned affiliation removes it, so no
    /// empty primary affiliation is left behind.
    private func discardIfEmpty() {
        guard affiliation.organization == nil else { return }
        affiliation.recipient?.affiliations?.removeAll { $0 === affiliation }
        modelContext.delete(affiliation)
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
