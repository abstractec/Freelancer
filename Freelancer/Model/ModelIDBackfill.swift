//
//  ModelIDBackfill.swift
//  Freelancer
//

import Foundation
import SwiftData

enum ModelIDBackfill {
    /// Assigns a unique id to any client, project, or task that is missing one
    /// or sharing a migrated default value with another row.
    @MainActor
    static func run(in context: ModelContext) {
        var changed = false
        changed = uniquify(fetch(Client.self, in: context), id: \.id) || changed
        changed = uniquify(fetch(Project.self, in: context), id: \.id) || changed
        changed = uniquify(fetch(Task.self, in: context), id: \.id) || changed
        if changed {
            try? context.save()
        }
    }
    
    @MainActor
    private static func fetch<T: PersistentModel>(_ type: T.Type, in context: ModelContext) -> [T] {
        (try? context.fetch(FetchDescriptor<T>())) ?? []
    }
    
    private static func uniquify<T>(_ items: [T], id: ReferenceWritableKeyPath<T, UUID>) -> Bool {
        var seen = Set<UUID>()
        var changed = false
        let empty = UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))
        
        for item in items {
            let current = item[keyPath: id]
            if current == empty || seen.contains(current) {
                item[keyPath: id] = UUID()
                changed = true
            }
            seen.insert(item[keyPath: id])
        }
        
        return changed
    }
}
