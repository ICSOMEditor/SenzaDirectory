import SwiftUI
import SwiftData
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(\.modelContext) private var modelContext
#if !os(macOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
#endif
    @Query(sort: [SortDescriptor(\Recipient.lastName), SortDescriptor(\Recipient.firstName)])
    private var recipients: [Recipient]

    @State private var selectedRecipientID: PersistentIdentifier?
    @State private var searchText = ""
    @State private var sortOrder = [KeyPathComparator(\Recipient.lastName), KeyPathComparator(\Recipient.firstName)]
    @State private var isImportingCSV = false
    @State private var importMessage: String?
    /// Memoized filter+sort of `recipients`. Recomputed only when the search
    /// text, sort order, or recipient count changes — not on every model edit —
    /// so typing in a cell doesn't re-sort thousands of rows per keystroke.
    /// Row content stays current regardless because `Recipient` is `@Observable`.
    @State private var displayedRecipients: [Recipient] = []

    var body: some View {
        NavigationSplitView {
            recipientBrowser
            .navigationTitle("Directory")
            .searchable(text: $searchText, prompt: "Search recipients")
#if os(macOS)
            .navigationSplitViewColumnWidth(min: 680, ideal: 900)
#endif
            .toolbar {
#if os(iOS)
                if !usesTable {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        EditButton()
                    }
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
            if let selectedRecipientID,
               let recipient = recipients.first(where: { $0.persistentModelID == selectedRecipientID }) {
                RecipientDetailView(recipient: recipient)
            } else {
                ContentUnavailableView(
                    "Select a Recipient",
                    systemImage: "person.crop.rectangle",
                    description: Text("Choose someone from the directory, add a recipient, or import a CSV file.")
                )
            }
        }
        .fileImporter(
            isPresented: $isImportingCSV,
            allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText],
            allowsMultipleSelection: false
        ) { result in
            handleCSVImport(result)
        }
        .onAppear {
            ICSOMOrchestras.seed(into: modelContext)
            recomputeDisplayedRecipients()
        }
        .onChange(of: searchText) { _, _ in recomputeDisplayedRecipients() }
        .onChange(of: sortOrder) { _, _ in recomputeDisplayedRecipients() }
        .onChange(of: usesTable) { _, _ in recomputeDisplayedRecipients() }
        .onChange(of: recipients.count) { _, _ in recomputeDisplayedRecipients() }
        .onChange(of: recipientsFingerprint) { _, _ in scheduleDebouncedRecompute() }
        .alert("CSV Import", isPresented: importMessageIsPresented) {
            Button("OK", role: .cancel) {
                importMessage = nil
            }
        } message: {
            Text(importMessage ?? "")
        }
    }

    @ViewBuilder
    private var recipientBrowser: some View {
        if usesTable {
            recipientTable
        } else {
            recipientList
        }
    }

    private var usesTable: Bool {
#if os(macOS)
        true
#else
        horizontalSizeClass == .regular
#endif
    }

    private var recipientList: some View {
        List(selection: $selectedRecipientID) {
            ForEach(displayedRecipients) { recipient in
                NavigationLink(value: recipient.persistentModelID) {
                    RecipientRow(recipient: recipient)
                }
                .tag(recipient.persistentModelID)
            }
            .onDelete(perform: deleteRecipients)
        }
    }

    private var recipientTable: some View {
        Table(of: Recipient.self, selection: $selectedRecipientID, sortOrder: $sortOrder) {
            TableColumn("First", value: \.firstName) { recipient in
                editableTextField("First name", recipient: recipient, keyPath: \.firstName)
            }
            TableColumn("Last", value: \.lastName) { recipient in
                editableTextField("Last name", recipient: recipient, keyPath: \.lastName)
            }
            TableColumn("Addressee", value: \.displayNameOverride) { recipient in
                editableTextField("Display name override", recipient: recipient, keyPath: \.displayNameOverride)
            }
            TableColumn("Organization", value: \.mailingCompany) { recipient in
                Text(recipient.mailingCompany)
                    .foregroundStyle(.secondary)
            }
            TableColumn("Email", value: \.email) { recipient in
                editableTextField("Email", recipient: recipient, keyPath: \.email)
            }
            TableColumn("City", value: \.city) { recipient in
                editableTextField("City", recipient: recipient, keyPath: \.city)
            }
            TableColumn("State", value: \.state) { recipient in
                editableTextField("State", recipient: recipient, keyPath: \.state)
            }
            TableColumn("ZIP", value: \.postalCode) { recipient in
#if os(macOS)
                InlineEditableTextCell(
                    label: "ZIP/postal code",
                    text: postalCodeBinding(for: recipient),
                    isSelected: selectedRecipientID == recipient.persistentModelID,
                    select: { selectedRecipientID = recipient.persistentModelID }
                )
#else
                Text(recipient.postalCode)
#endif
            }
            TableColumn("Mailing") { recipient in
                if recipient.isEligibleForMailing {
                    Text("Eligible")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Review")
                        .foregroundStyle(.orange)
                }
            }
        } rows: {
            ForEach(displayedRecipients) { recipient in
                TableRow(recipient)
            }
        }
    }

    @ViewBuilder
    private func editableTextField(
        _ label: String,
        recipient: Recipient,
        keyPath: ReferenceWritableKeyPath<Recipient, String>
    ) -> some View {
#if os(macOS)
        InlineEditableTextCell(
            label: label,
            text: recipientTextBinding(for: recipient, keyPath: keyPath),
            isSelected: selectedRecipientID == recipient.persistentModelID,
            select: { selectedRecipientID = recipient.persistentModelID }
        )
#else
        Text(recipient[keyPath: keyPath])
#endif
    }

    private func recipientTextBinding(
        for recipient: Recipient,
        keyPath: ReferenceWritableKeyPath<Recipient, String>
    ) -> Binding<String> {
        Binding(
            get: { recipient[keyPath: keyPath] },
            set: { newValue in
                recipient[keyPath: keyPath] = newValue
                recipient.updatedAt = Date()
            }
        )
    }

    private func postalCodeBinding(for recipient: Recipient) -> Binding<String> {
        Binding(
            get: { recipient.postalCode },
            set: { newValue in
                recipient.postalCode = AddressNormalization.normalizePostalCode(newValue)
                recipient.updatedAt = Date()
            }
        )
    }

    /// Cheap fingerprint of the fields search and sorting depend on, used to
    /// detect content edits (the array itself compares equal element-by-element
    /// because its elements are the same object identities before and after a
    /// mutation). Excludes relationships, which would fault thousands of rows.
    private var recipientsFingerprint: Int {
        var hasher = Hasher()
        for recipient in recipients {
            hasher.combine(recipient.firstName)
            hasher.combine(recipient.lastName)
            hasher.combine(recipient.displayNameOverride)
            hasher.combine(recipient.email)
            hasher.combine(recipient.city)
            hasher.combine(recipient.state)
            hasher.combine(recipient.postalCode)
        }
        return hasher.finalize()
    }

    @State private var debouncedRecomputeTask: Task<Void, Never>?

    /// Edits recompute membership and ordering only after typing pauses, so a
    /// rename that changes search matches or sort order does settle, but not on
    /// every keystroke.
    private func scheduleDebouncedRecompute() {
        debouncedRecomputeTask?.cancel()
        debouncedRecomputeTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            recomputeDisplayedRecipients()
        }
    }

    private func recomputeDisplayedRecipients() {
        if usesTable {
            displayedRecipients = filteredRecipients.sorted(using: sortOrder)
        } else {
            // The compact list has no sort control; always use name order
            // rather than leaking the table's column sort into it.
            displayedRecipients = filteredRecipients.sorted(using: [
                KeyPathComparator(\Recipient.lastName),
                KeyPathComparator(\Recipient.firstName),
            ])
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
                modelContext.delete(displayedRecipients[index])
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

private struct InlineEditableTextCell: View {
    let label: String
    let text: Binding<String>
    let isSelected: Bool
    let select: () -> Void

    @FocusState private var isFocused: Bool

    // Only the selected row renders a live TextField; every other row is a
    // cheap Text. With thousands of rows, a TextField per cell per column is
    // what made the table unresponsive.
    var body: some View {
        ZStack {
            if isSelected {
                TextField(label, text: text)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
            } else {
                Text(text.wrappedValue)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if !isSelected {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        select()
                        DispatchQueue.main.async {
                            isFocused = true
                        }
                    }
                    .accessibilityLabel("Edit \(label)")
            }
        }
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

#Preview {
    ContentView()
        .modelContainer(try! SenzaSchema.makeContainer(inMemory: true))
}
