import Foundation

struct SavedCalculatorWindow: Codable, Equatable {
    var id = UUID()
    var text = ""
    var frame: String?
    var isMiniaturized = false
}

struct SavedWorkspace: Codable, Equatable {
    var version = 1
    var windows: [SavedCalculatorWindow]
    var activeWindowID: UUID?
}

/// One atomic workspace file. The legacy notebook is retained during migration.
final class WorkspaceStore {
    let directory: URL
    private var pending: SavedWorkspace?
    private var timer: Timer?
    var onSaveError: ((Error) -> Void)?

    init(directory: URL = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Gauss")) {
        self.directory = directory
    }

    func load(legacyFrame: String? = nil) throws -> SavedWorkspace {
        let file = directory.appendingPathComponent("workspace.json")
        if FileManager.default.fileExists(atPath: file.path) {
            let workspace = try JSONDecoder().decode(SavedWorkspace.self, from: Data(contentsOf: file))
            guard workspace.version == 1,
                  Set(workspace.windows.map(\.id)).count == workspace.windows.count else {
                throw CocoaError(.fileReadCorruptFile)
            }
            return workspace
        }
        let legacy = directory.appendingPathComponent("current.gauss")
        let text = FileManager.default.fileExists(atPath: legacy.path)
            ? try String(contentsOf: legacy, encoding: .utf8) : ""
        let first = SavedCalculatorWindow(text: text, frame: legacyFrame)
        return SavedWorkspace(windows: [first], activeWindowID: first.id)
    }

    /// Closed windows leave the reopen list, but their notebook remains available in history.
    func archive(_ document: SavedCalculatorWindow) throws {
        guard !document.text.isEmpty else { return }
        let history = directory.appendingPathComponent("history")
        try FileManager.default.createDirectory(at: history, withIntermediateDirectories: true)
        try document.text.write(to: history.appendingPathComponent("\(document.id).gauss"),
                                atomically: true, encoding: .utf8)
    }

    func scheduleSave(_ workspace: SavedWorkspace) {
        pending = workspace
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { [weak self] _ in
            do { try self?.flush() }
            catch { self?.onSaveError?(error) }
        }
    }

    func save(_ workspace: SavedWorkspace) throws {
        pending = workspace
        try flush()
    }

    func flush() throws {
        timer?.invalidate()
        timer = nil
        guard let workspace = pending else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(workspace)
        try data.write(to: directory.appendingPathComponent("workspace.json"), options: .atomic)
        pending = nil
    }

    deinit { timer?.invalidate() }
}
