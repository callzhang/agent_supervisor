import Foundation

struct PersistedSupervisorState: Codable, Sendable {
    let configuration: RunConfiguration
    let iterations: [IterationRecord]
}

enum SupervisorPersistence {
    private static var stateURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex-supervisor-mac-state.json", isDirectory: false)
    }

    static func load() -> PersistedSupervisorState? {
        guard let data = try? Data(contentsOf: stateURL) else {
            return nil
        }
        return try? JSONDecoder().decode(PersistedSupervisorState.self, from: data)
    }

    static func save(_ state: PersistedSupervisorState) {
        guard let data = try? JSONEncoder().encode(state) else {
            return
        }
        try? data.write(to: stateURL, options: .atomic)
    }

    static func clear() {
        try? FileManager.default.removeItem(at: stateURL)
    }
}
