import SwiftUI
import SwiftData

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\Recipient.lastName), SortDescriptor(\Recipient.firstName)])
    private var recipients: [Recipient]

    var body: some View {
        NavigationSplitView {
            List {
                ForEach(recipients) { recipient in
                    NavigationLink {
                        RecipientDetailView(recipient: recipient)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(recipient.fullName.isEmpty ? recipient.mailingCompany : recipient.fullName)
                                .font(.headline)
                            if !recipient.mailingCompany.isEmpty && !recipient.fullName.isEmpty {
                                Text(recipient.mailingCompany)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .onDelete(perform: deleteRecipients)
            }
            .navigationTitle("Directory")
#if os(macOS)
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
#endif
            .toolbar {
#if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
#endif
                ToolbarItem {
                    Button(action: addRecipient) {
                        Label("Add Recipient", systemImage: "plus")
                    }
                }
            }
        } detail: {
            Text("Select a recipient")
                .foregroundStyle(.secondary)
        }
    }

    private func addRecipient() {
        withAnimation {
            let recipient = Recipient(firstName: "New", lastName: "Recipient")
            modelContext.insert(recipient)
        }
    }

    private func deleteRecipients(offsets: IndexSet) {
        withAnimation {
            for index in offsets {
                modelContext.delete(recipients[index])
            }
        }
    }
}

private struct RecipientDetailView: View {
    let recipient: Recipient

    var body: some View {
        Form {
            Section("Recipient") {
                LabeledContent("Name", value: recipient.fullName)
                LabeledContent("Source", value: recipient.source.displayName)
                LabeledContent("Delivery", value: recipient.deliveryPreference.displayName)
                LabeledContent("Mailable", value: recipient.isEligibleForMailing ? "Yes" : "No")
            }

            if recipient.hasMailingAddress {
                Section("Mailing Address") {
                    Text(recipient.street1)
                    if !recipient.street2.isEmpty {
                        Text(recipient.street2)
                    }
                    Text("\(recipient.city), \(recipient.state) \(recipient.postalCode)")
                }
            }

            if let affiliations = recipient.affiliations, !affiliations.isEmpty {
                Section("Affiliations") {
                    ForEach(affiliations) { affiliation in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(affiliation.organization?.name ?? "Unknown Organization")
                            if !affiliation.title.isEmpty {
                                Text(affiliation.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            if let status = affiliation.orchestraStatus {
                                Text(status.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            if let returns = recipient.mailReturns, !returns.isEmpty {
                Section("Returned Mail") {
                    ForEach(returns) { mailReturn in
                        LabeledContent(mailReturn.issueCode, value: mailReturn.street1)
                    }
                }
            }
        }
        .navigationTitle(recipient.fullName.isEmpty ? recipient.mailingCompany : recipient.fullName)
    }
}

#Preview {
    ContentView()
        .modelContainer(try! SenzaSchema.makeContainer(inMemory: true))
}
