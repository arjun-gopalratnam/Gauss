import Cocoa
import GaussEngine

/// Owns open calculators; each controller has its own engine and document.
final class CalculatorWorkspaceController {
    private(set) var calculators: [CalculatorWindowController] = []
    private(set) var activeWindowID: UUID?
    private let store: WorkspaceStore
    private let makeEngine: () throws -> GaussEngine
    private var nextWindowNumber = 1
    private var restoring = false
    private var terminating = false
    var onError: ((Error) -> Void)?

    init(store: WorkspaceStore, makeEngine: @escaping () throws -> GaussEngine = { try GaussEngine() }) {
        self.store = store
        self.makeEngine = makeEngine
        store.onSaveError = { [weak self] error in self?.onError?(error) }
    }

    var activeCalculator: CalculatorWindowController? {
        if let key = calculators.first(where: { $0.window?.isKeyWindow == true }) { return key }
        return calculators.first(where: { $0.documentID == activeWindowID }) ?? calculators.last
    }

    var hasVisibleCalculator: Bool {
        calculators.contains { $0.window?.isVisible == true && $0.window?.isMiniaturized != true }
    }

    func restore(legacyFrame: String? = nil) throws {
        guard calculators.isEmpty else { return }
        let saved = try store.load(legacyFrame: legacyFrame)
        restoring = true
        defer { restoring = false }
        for document in saved.windows { _ = try addWindow(document) }
        activeWindowID = saved.activeWindowID
        for (controller, document) in zip(calculators, saved.windows) {
            controller.window?.orderBack(nil)
            if document.isMiniaturized { controller.window?.miniaturize(nil) }
        }
    }

    @discardableResult
    func newWindow() throws -> CalculatorWindowController {
        let controller = try addWindow(SavedCalculatorWindow())
        if let previous = activeCalculator?.window, previous !== controller.window {
            controller.window?.cascadeTopLeft(from: NSPoint(x: previous.frame.minX + 24, y: previous.frame.maxY - 24))
        }
        activeWindowID = controller.documentID
        controller.focusEditor()
        scheduleSave()
        return controller
    }

    /// Explicit launch/reopen/hotkey: reuse a window, unminimize it and focus typing.
    func present(activate: Bool = true) throws {
        let controller: CalculatorWindowController
        if let current = activeCalculator { controller = current }
        else { controller = try newWindow() }
        activeWindowID = controller.documentID
        if activate { NSApp.activate(ignoringOtherApps: true) }
        controller.focusEditor()
        scheduleSave()
    }

    func hideAll() { calculators.forEach { $0.window?.orderOut(nil) } }

    func prepareToQuit() throws {
        try store.save(snapshot())
        terminating = true
    }

    func applySettings() { calculators.forEach { $0.applySettings() } }

    func updateCurrencyRates(_ rates: [String: Double]) {
        calculators.forEach { $0.updateCurrencyRates(rates) }
    }

    private func addWindow(_ document: SavedCalculatorWindow) throws -> CalculatorWindowController {
        let controller = CalculatorWindowController(engine: try makeEngine(), document: document)
        controller.window?.title = "Gauss \(nextWindowNumber)"
        nextWindowNumber += 1
        controller.onDocumentChanged = { [weak self] in self?.scheduleSave() }
        controller.onBecameKey = { [weak self, weak controller] in
            guard let self, let controller, !self.restoring else { return }
            self.activeWindowID = controller.documentID
            self.scheduleSave()
        }
        controller.onNewWindow = { [weak self] in
            guard let self else { return }
            do { _ = try self.newWindow(); NSApp.activate(ignoringOtherApps: true) }
            catch { self.onError?(error) }
        }
        controller.onShouldClose = { [weak self, weak controller] in
            guard let self, let controller else { return true }
            if self.terminating { return true }
            let remaining = self.calculators.filter { $0 !== controller }
            let active = self.activeWindowID == controller.documentID ? remaining.last?.documentID : self.activeWindowID
            do {
                try self.store.archive(controller.savedState)
                try self.store.save(SavedWorkspace(windows: remaining.map(\.savedState), activeWindowID: active))
                self.calculators = remaining
                self.activeWindowID = active
                return true
            } catch {
                self.onError?(error)
                return false
            }
        }
        controller.window?.level = WindowLevelPolicy.calculator(alwaysOnTop: Settings.shared.alwaysOnTop)
        calculators.append(controller)
        return controller
    }

    private func snapshot() -> SavedWorkspace {
        SavedWorkspace(windows: calculators.map(\.savedState), activeWindowID: activeWindowID)
    }

    private func scheduleSave() {
        guard !restoring, !terminating else { return }
        store.scheduleSave(snapshot())
    }
}
