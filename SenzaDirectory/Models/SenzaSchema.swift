import Foundation
import SwiftData

enum SenzaSchema {
    static let models: [any PersistentModel.Type] = [
        Recipient.self,
        Organization.self,
        Affiliation.self,
        MailReturn.self
    ]

    static var schema: Schema {
        Schema(models)
    }

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let configuration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: inMemory
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }
}
