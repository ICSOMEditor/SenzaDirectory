import Foundation
import Observation
import SwiftData

/// Value copy of what the recipient table shows, searches and sorts.
///
/// Table cells must not read `Recipient` objects: SwiftUI's table keeps tracking
/// every model property its cells have read, so scrolling slows down with each
/// new row until it stutters.
struct RecipientTableRow: Identifiable, Equatable {
    let id: PersistentIdentifier
    let firstName: String
    let lastName: String
    let displayNameOverride: String
    let fullName: String
    let mailingCompany: String
    let email: String
    let city: String
    let state: String
    let postalCode: String
    let isEligibleForMailing: Bool

    init(_ recipient: Recipient) {
        id = recipient.persistentModelID
        firstName = recipient.firstName
        lastName = recipient.lastName
        displayNameOverride = recipient.displayNameOverride
        fullName = recipient.fullName
        mailingCompany = recipient.mailingCompany
        email = recipient.email
        city = recipient.city
        state = recipient.state
        postalCode = recipient.postalCode
        isEligibleForMailing = recipient.isEligibleForMailing
    }

    func matches(_ lowercaseQuery: String) -> Bool {
        [fullName, mailingCompany, email, city, state].contains {
            $0.lowercased().contains(lowercaseQuery)
        }
    }
}

/// The filtered and sorted rows of the directory.
///
/// Each row is copied from its model once, then copied again only when a
/// property it read changes. Membership and ordering settle after edits pause,
/// so a row does not jump away on every keystroke.
@Observable
final class RecipientDirectory {
    private(set) var rows: [RecipientTableRow] = []

    @ObservationIgnored private var orderedIDs: [PersistentIdentifier] = []
    @ObservationIgnored private var recipientsByID: [PersistentIdentifier: Recipient] = [:]
    @ObservationIgnored private var snapshots: [PersistentIdentifier: RecipientTableRow] = [:]
    @ObservationIgnored private var changedIDs: Set<PersistentIdentifier> = []
    @ObservationIgnored private var query = ""
    @ObservationIgnored private var sortOrder: [KeyPathComparator<RecipientTableRow>] = []
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private let settleDelay: Duration

    init(settleDelay: Duration = .milliseconds(600)) {
        self.settleDelay = settleDelay
    }

    var visibleRecipients: [Recipient] {
        rows.compactMap { recipientsByID[$0.id] }
    }

    func recipient(for id: PersistentIdentifier) -> Recipient? {
        recipientsByID[id]
    }

    /// Call when recipients may have been added or removed. When only their
    /// order differs, records the new tie-breaking order without immediately
    /// rearranging rows so that edits can settle first.
    func update(recipients: [Recipient]) {
        let isUnchanged = recipients.count == recipientsByID.count && recipients.allSatisfy {
            recipientsByID[$0.persistentModelID] === $0
        }
        if isUnchanged {
            orderedIDs = recipients.map(\.persistentModelID)
            return
        }

        var byID: [PersistentIdentifier: Recipient] = [:]
        var kept: [PersistentIdentifier: RecipientTableRow] = [:]
        orderedIDs = recipients.map { recipient in
            let id = recipient.persistentModelID
            byID[id] = recipient
            kept[id] = recipientsByID[id] === recipient ? snapshots[id] : snapshot(recipient)
            return id
        }
        recipientsByID = byID
        snapshots = kept
        arrangeRows()
    }

    func arrange(searchText: String, sortOrder: [KeyPathComparator<RecipientTableRow>]) {
        query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.sortOrder = sortOrder
        arrangeRows()
    }

    /// Shows pending edits in their rows now, without moving any row.
    func commitChanges() {
        refreshChangedSnapshots()
        let current = rows.map { snapshots[$0.id] ?? $0 }
        if current != rows {
            rows = current
        }
    }

    private func arrangeRows() {
        settleTask?.cancel()
        refreshChangedSnapshots()
        var arranged = orderedIDs.compactMap { snapshots[$0] }
        if !query.isEmpty {
            arranged = arranged.filter { $0.matches(query) }
        }
        rows = arranged.sorted(using: sortOrder)
    }

    private func snapshot(_ recipient: Recipient) -> RecipientTableRow {
        let id = recipient.persistentModelID
        return withObservationTracking {
            RecipientTableRow(recipient)
        } onChange: { [weak self] in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.noteChange(to: id) }
            } else {
                Task { @MainActor [weak self] in self?.noteChange(to: id) }
            }
        }
    }

    private func noteChange(to id: PersistentIdentifier) {
        let isFirstChange = changedIDs.isEmpty
        changedIDs.insert(id)
        // Observation reports a change before the new value is stored.
        if isFirstChange {
            Task { applyChanges() }
        }
    }

    private func applyChanges() {
        // Organization and mailing eligibility are edited outside the table, so
        // they show immediately; text typed in a cell is already on screen.
        let needsRedraw = refreshChangedSnapshots()
        if needsRedraw {
            commitChanges()
        }

        settleTask?.cancel()
        settleTask = Task { [settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            arrangeRows()
        }
    }

    /// Returns whether a value that cells cannot edit changed.
    @discardableResult
    private func refreshChangedSnapshots() -> Bool {
        var changedReadOnlyValue = false
        let ids = changedIDs
        changedIDs = []
        for id in ids {
            guard let recipient = recipientsByID[id],
                  !recipient.isDeleted, recipient.modelContext != nil else { continue }
            let previous = snapshots[id]
            let current = snapshot(recipient)
            snapshots[id] = current
            if previous?.mailingCompany != current.mailingCompany ||
                previous?.isEligibleForMailing != current.isEligibleForMailing {
                changedReadOnlyValue = true
            }
        }
        return changedReadOnlyValue
    }
}
