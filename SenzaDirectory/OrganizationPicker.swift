import SwiftUI
import SwiftData

/// Searchable picker for reusing existing organizations instead of typing
/// them again. Orchestras (the common case) sort first, then everything else
/// by member count. When the search text matches nothing exactly, a
/// "create new organization" row appears.
struct OrganizationPicker: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.dismiss) private var dismiss
    @Query(sort: [SortDescriptor(\Organization.name)])
    private var organizations: [Organization]

    @State private var searchText = ""

    /// Organizations hidden from the list (e.g. ones the recipient already
    /// belongs to through another affiliation).
    var excluding: [Organization] = []

    /// Called with the chosen organization, or a freshly created one.
    let onSelect: (Organization) -> Void

    var body: some View {
        NavigationStack {
            List {
                if !orchestras.isEmpty {
                    Section("Orchestras") {
                        organizationRows(orchestras)
                    }
                }
                if !others.isEmpty {
                    Section("Other Organizations") {
                        organizationRows(others)
                    }
                }
                if showsCreateRow {
                    Section {
                        Button {
                            createAndSelect()
                        } label: {
                            Label("Create \"\(trimmedSearch)\"", systemImage: "plus.circle.fill")
                        }
                    }
                }
            }
            .navigationTitle("Choose Organization")
#if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
#endif
            .searchable(text: $searchText, prompt: "Search or create")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }

    @ViewBuilder
    private func organizationRows(_ organizations: [Organization]) -> some View {
        ForEach(organizations) { organization in
            Button {
                select(organization)
            } label: {
                HStack {
                    Text(organization.name)
                        .foregroundStyle(.primary)
                    Spacer()
                    if organization.memberCount > 0 {
                        Text("\(organization.memberCount)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var trimmedSearch: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var matching: [Organization] {
        let available = organizations.filter { candidate in
            !excluding.contains { $0.persistentModelID == candidate.persistentModelID }
        }
        guard !trimmedSearch.isEmpty else { return available }
        let query = trimmedSearch.lowercased()
        return available.filter { $0.name.lowercased().contains(query) }
    }

    private var orchestras: [Organization] {
        matching.filter { $0.kind == .orchestra }
    }

    private var others: [Organization] {
        matching
            .filter { $0.kind != .orchestra }
            .sorted { lhs, rhs in
                if lhs.memberCount != rhs.memberCount {
                    return lhs.memberCount > rhs.memberCount
                }
                return lhs.name < rhs.name
            }
    }

    private var showsCreateRow: Bool {
        guard !trimmedSearch.isEmpty else { return false }
        let key = ICSOMOrchestras.normalize(trimmedSearch)
        return !organizations.contains { ICSOMOrchestras.normalize($0.name) == key }
    }

    private func select(_ organization: Organization) {
        onSelect(organization)
        dismiss()
    }

    private func createAndSelect() {
        let organization = Organization(name: trimmedSearch, kind: .other)
        modelContext.insert(organization)
        select(organization)
    }
}
