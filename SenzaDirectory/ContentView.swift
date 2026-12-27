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
    @State private var sortOrder = Self.nameOrder
    @State private var isImportingCSV = false
    @State private var importMessage: String?
    @State private var directory = RecipientDirectory()

    private static let nameOrder = [
        KeyPathComparator(\RecipientTableRow.lastName),
        KeyPathComparator(\RecipientTableRow.firstName),
    ]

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
            arrangeRows()
            directory.update(recipients: recipients)
        }
        .onChange(of: searchText) { _, _ in arrangeRows() }
        .onChange(of: sortOrder) { _, _ in arrangeRows() }
        .onChange(of: usesTable) { _, _ in arrangeRows() }
        .onChange(of: recipients) { _, _ in directory.update(recipients: recipients) }
        .onChange(of: selectedRecipientID) { _, _ in directory.commitChanges() }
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
            ForEach(directory.visibleRecipients) { recipient in
                NavigationLink(value: recipient.persistentModelID) {
                    RecipientRow(recipient: recipient)
                }
                .tag(recipient.persistentModelID)
            }
            .onDelete(perform: deleteRecipients)
        }
    }

    private var recipientTable: some View {
        Table(of: RecipientTableRow.self, selection: $selectedRecipientID, sortOrder: $sortOrder) {
            TableColumn("First", value: \.firstName) { row in
                editableTextField("First name", row: row, value: row.firstName, keyPath: \.firstName)
            }
            TableColumn("Last", value: \.lastName) { row in
                editableTextField("Last name", row: row, value: row.lastName, keyPath: \.lastName)
            }
            TableColumn("Addressee", value: \.displayNameOverride) { row in
                editableTextField("Display name override", row: row, value: row.displayNameOverride, keyPath: \.displayNameOverride)
            }
            TableColumn("Organization", value: \.mailingCompany) { row in
                Text(row.mailingCompany)
                    .foregroundStyle(.secondary)
            }
            TableColumn("Email", value: \.email) { row in
                editableTextField("Email", row: row, value: row.email, keyPath: \.email)
            }
            TableColumn("City", value: \.city) { row in
                editableTextField("City", row: row, value: row.city, keyPath: \.city)
            }
            TableColumn("State", value: \.state) { row in
                editableTextField("State", row: row, value: row.state, keyPath: \.state)
            }
            TableColumn("ZIP", value: \.postalCode) { row in
#if os(macOS)
                InlineEditableTextCell(
                    label: "ZIP/postal code",
                    value: row.postalCode,
                    editingText: editedRecipient(for: row).map(postalCodeBinding(for:)),
                    select: { selectedRecipientID = row.id }
                )
#else
                Text(row.postalCode)
#endif
            }
            TableColumn("Mailing") { row in
                if row.isEligibleForMailing {
                    Text("Eligible")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Review")
                        .foregroundStyle(.orange)
                }
            }
        } rows: {
            ForEach(directory.rows) { row in
                TableRow(row)
            }
        }
    }

    @ViewBuilder
    private func editableTextField(
        _ label: String,
        row: RecipientTableRow,
        value: String,
        keyPath: ReferenceWritableKeyPath<Recipient, String>
    ) -> some View {
#if os(macOS)
        InlineEditableTextCell(
            label: label,
            value: value,
            editingText: editedRecipient(for: row).map { recipientTextBinding(for: $0, keyPath: keyPath) },
            select: { selectedRecipientID = row.id }
        )
#else
        Text(value)
#endif
    }

    /// The model behind a row, only for the selected row: cells must not read
    /// models for any other row (see `RecipientTableRow`).
    private func editedRecipient(for row: RecipientTableRow) -> Recipient? {
        selectedRecipientID == row.id ? directory.recipient(for: row.id) : nil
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

    private func arrangeRows() {
        // The compact list has no sort control; always use name order rather
        // than leaking the table's column sort into it.
        directory.arrange(searchText: searchText, sortOrder: usesTable ? sortOrder : Self.nameOrder)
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
        let visibleRecipients = directory.visibleRecipients
        withAnimation {
            for index in offsets {
                modelContext.delete(visibleRecipients[index])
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
    let value: String
    /// Non-nil only for the selected row.
    let editingText: Binding<String>?
    let select: () -> Void

    @FocusState private var isFocused: Bool

    // Only the selected row renders a live TextField; every other row is a
    // cheap Text. With thousands of rows, a TextField per cell per column is
    // what made the table unresponsive.
    var body: some View {
        ZStack {
            if let editingText {
                TextField(label, text: editingText)
                    .textFieldStyle(.plain)
                    .focused($isFocused)
            } else {
                Text(value)
                    .frame(maxWidth: .infinity, alignment: .leading)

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
