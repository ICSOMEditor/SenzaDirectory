import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\Recipient.lastName), SortDescriptor(\Recipient.firstName)])
    private var recipients: [Recipient]

    @State private var selectedRecipientID: PersistentIdentifier?
    @State private var searchText = ""
    @State private var isImportingCSV = false
    @State private var importMessage: String?

    var body: some View {
        NavigationSplitView {
            List(selection: $selectedRecipientID) {
                ForEach(filteredRecipients) { recipient in
                    NavigationLink(value: recipient.persistentModelID) {
                        RecipientRow(recipient: recipient)
                    }
                    .tag(recipient.persistentModelID)
                }
                .onDelete(perform: deleteRecipients)
            }
            .navigationTitle("Directory")
            .searchable(text: $searchText, prompt: "Search recipients")
            .navigationDestination(for: PersistentIdentifier.self) { recipientID in
                RecipientDetailDestination(recipientID: recipientID)
            }
#if os(macOS)
            .navigationSplitViewColumnWidth(min: 240, ideal: 300)
#endif
            .toolbar {
#if os(iOS)
                ToolbarItem(placement: .navigationBarTrailing) {
                    EditButton()
                }
#endif
                ToolbarItem {
                    Button {
                        isImportingCSV = true
                    } label: {
                        Label("Import CSV", systemImage: "square.and.arrow.down")
                    }
                }
                ToolbarItem {
                    Button(action: addRecipient) {
                        Label("Add Recipient", systemImage: "plus")
                    }
                }
            }
        } detail: {
            ContentUnavailableView(
                "Select a Recipient",
                systemImage: "person.crop.rectangle",
                description: Text("Choose someone from the directory, add a recipient, or import a CSV file.")
            )
        }
        .fileImporter(
            isPresented: $isImportingCSV,
            allowedContentTypes: [.commaSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            handleCSVImport(result)
        }
        .alert("CSV Import", isPresented: importMessageIsPresented) {
            Button("OK", role: .cancel) {
                importMessage = nil
            }
        } message: {
            Text(importMessage ?? "")
        }
    }

    private var filteredRecipients: [Recipient] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return recipients }
        let lowercaseQuery = query.lowercased()
        return recipients.filter { recipient in
            recipient.fullName.lowercased().contains(lowercaseQuery) ||
            recipient.mailingCompany.lowercased().contains(lowercaseQuery) ||
            recipient.email.lowercased().contains(lowercaseQuery) ||
            recipient.city.lowercased().contains(lowercaseQuery) ||
            recipient.state.lowercased().contains(lowercaseQuery)
        }
    }

    private var importMessageIsPresented: Binding<Bool> {
        Binding(
            get: { importMessage != nil },
            set: { isPresented in
                if !isPresented {
                    importMessage = nil
                }
            }
        )
    }

    private func addRecipient() {
        withAnimation {
            let recipient = Recipient(firstName: "New", lastName: "Recipient")
            modelContext.insert(recipient)
            try? modelContext.save()
            selectedRecipientID = recipient.persistentModelID
        }
    }

    private func deleteRecipients(offsets: IndexSet) {
        withAnimation {
            for index in offsets {
                modelContext.delete(filteredRecipients[index])
            }
        }
    }

    private func handleCSVImport(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            try importCSV(from: url)
        } catch {
            importMessage = error.localizedDescription
        }
    }

    private func importCSV(from url: URL) throws {
        let didAccessSecurityScope = url.startAccessingSecurityScopedResource()
        defer {
            if didAccessSecurityScope {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) else {
            throw CSVImportError.unreadableFile
        }
        let table = try RecipientCSVParser.parse(text)
        let summary = try RecipientCSVImporter.importRows(table.rows, into: modelContext)
        importMessage = summary.displayMessage
    }
}

private struct RecipientRow: View {
    let recipient: Recipient

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(recipient.fullName.isEmpty ? recipient.mailingCompany : recipient.fullName)
                    .font(.headline)
                if !recipient.isEligibleForMailing {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityLabel("Not eligible for mailing")
                }
            }
            if !recipient.mailingCompany.isEmpty && !recipient.fullName.isEmpty {
                Text(recipient.mailingCompany)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if recipient.hasMailingAddress {
                Text("\(recipient.city), \(recipient.state)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct RecipientDetailDestination: View {
    @Environment(\.modelContext) private var modelContext
    let recipientID: PersistentIdentifier

    var body: some View {
        if let recipient = registeredRecipient {
            RecipientDetailView(recipient: recipient)
        } else {
            ContentUnavailableView(
                "Recipient Not Found",
                systemImage: "person.crop.circle.badge.questionmark",
                description: Text("The selected recipient may have been deleted.")
            )
        }
    }

    private var registeredRecipient: Recipient? {
        modelContext.registeredModel(for: recipientID)
    }
}

#Preview {
    ContentView()
        .modelContainer(try! SenzaSchema.makeContainer(inMemory: true))
}
