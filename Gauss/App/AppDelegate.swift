import Cocoa
import GaussEngine
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleGauss = Self("toggleGauss", default: .init(.space, modifiers: .control))
}


class AppDelegate: NSObject, NSApplicationDelegate {

    private var menuBarController: MenuBarController!
    private var workspace: CalculatorWorkspaceController!
    private var workspaceReady = false
    private var currencyUpdater: CurrencyUpdater!
    private var preferencesWindow: PreferencesWindowController?
    private var helpWindow: HelpWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hosted unit tests create isolated workspaces; never migrate or save the user's notebook.
        let environment = ProcessInfo.processInfo.environment
        if environment["XCTestConfigurationFilePath"] != nil || environment["XCTestBundlePath"] != nil
            || NSClassFromString("XCTestCase") != nil { return }
        debugLog("applicationDidFinishLaunching START")

        // Initialize the engine
        let engine: GaussEngine
        do {
            engine = try GaussEngine()
        } catch {
            debugLog("Failed to initialize GaussEngine: \(error)")
            // Show alert so user sees the error
            let alert = NSAlert()
            alert.messageText = "Failed to start Gauss"
            alert.informativeText = "\(error)"
            alert.alertStyle = .critical
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        debugLog("GaussEngine initialized successfully")

        // Create the menu bar controller FIRST (so it shows even if window setup fails)
        menuBarController = MenuBarController()
        NSApp.mainMenu = makeApplicationMenu()
        debugLog("MenuBarController created")

        workspace = CalculatorWorkspaceController(store: WorkspaceStore()) {
            let calculatorEngine = try GaussEngine()
            calculatorEngine.currencyConverter.updateRates(engine.currencyConverter.rates)
            return calculatorEngine
        }
        workspace.onError = { [weak self] error in self?.showWorkspaceError(error) }
        do {
            try workspace.restore(legacyFrame: UserDefaults.standard.string(forKey: "GaussWindowFrame"))
        } catch {
            showWorkspaceError(error)
            NSApp.terminate(nil)
            return
        }

        workspaceReady = true

        // Create the currency updater and hook it up to the menu bar
        currencyUpdater = CurrencyUpdater(currencyConverter: engine.currencyConverter)
        workspace.updateCurrencyRates(engine.currencyConverter.rates) // Include cached offline rates before showing windows.
        currencyUpdater.onRatesUpdated = { [weak self] statusText in
            self?.menuBarController.updateCurrencyStatus(statusText)
            self?.workspace.updateCurrencyRates(engine.currencyConverter.rates)
        }
        debugLog("CurrencyUpdater created")

        menuBarController.onToggleWindow = { [weak self] in
            self?.toggleWindow()
        }
        menuBarController.onNewCalculation = { [weak self] in
            self?.newCalculation()
        }
        menuBarController.onShowPreferences = { [weak self] in
            self?.showPreferences()
        }
        menuBarController.isWindowVisible = { [weak self] in
            self?.workspace.hasVisibleCalculator ?? false
        }

        // Register global hotkey
        KeyboardShortcuts.onKeyUp(for: .toggleGauss) { [weak self] in
            self?.toggleWindow()
        }

        // Apply initial settings to engine formatter
        applyFormatterSettings(engine: engine)

        // Apply initial appearance mode
        applyAppearance()

        applyWindowLevels()

        // Apply initial currency update interval
        currencyUpdater.updateInterval = Settings.shared.currencyUpdateInterval

        // Listen for settings changes
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: Settings.didChangeNotification,
            object: nil
        )

        applyAppVisibility()

        // Defer foreground activation until launch and the visibility policy are ready.
        DispatchQueue.main.async { [weak self] in self?.showCalculator() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showCalculator()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard workspaceReady, Settings.shared.appVisibility.showsDock,
              !workspace.hasVisibleCalculator,
              preferencesWindow?.window?.isVisible != true,
              helpWindow?.window?.isVisible != true else { return }
        do { try workspace.present(activate: false) }
        catch { showWorkspaceError(error) }
    }

    private func showCalculator() {
        guard workspaceReady else { return }
        do { try workspace.present() }
        catch { showWorkspaceError(error) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard workspaceReady else { return .terminateNow }
        do {
            try workspace.prepareToQuit()
            return .terminateNow
        } catch {
            showWorkspaceError(error)
            return .terminateCancel
        }
    }

    private func showWorkspaceError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Unable to save or restore Gauss windows"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.runModal()
    }

    // MARK: - Application Menu

    /// Dock mode has a regular application menu, so Preferences and Quit remain
    /// reachable even when the status item is hidden.
    func makeApplicationMenu() -> NSMenu {
        let mainMenu = NSMenu()
        let appMenu = NSMenu(title: "Gauss")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        func add(_ title: String, action: Selector, key: String, target: AnyObject?, to menu: NSMenu) {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.target = target
            menu.addItem(item)
        }

        add("About Gauss", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), key: "", target: NSApp, to: appMenu)
        appMenu.addItem(.separator())
        add("Preferences…", action: #selector(preferencesMenuAction(_:)), key: ",", target: self, to: appMenu)
        appMenu.addItem(.separator())
        add("Hide Gauss", action: #selector(NSApplication.hide(_:)), key: "h", target: NSApp, to: appMenu)
        add("Show All", action: #selector(NSApplication.unhideAllApplications(_:)), key: "", target: NSApp, to: appMenu)
        appMenu.addItem(.separator())
        add("Quit Gauss", action: #selector(NSApplication.terminate(_:)), key: "q", target: NSApp, to: appMenu)

        let fileMenu = NSMenu(title: "File")
        let fileItem = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        fileItem.submenu = fileMenu
        mainMenu.addItem(fileItem)
        add("New Calculation", action: #selector(newCalculationMenuAction(_:)), key: "n", target: self, to: fileMenu)
        add("Show Calculator", action: #selector(showCalculatorMenuAction(_:)), key: "", target: self, to: fileMenu)
        add("Close Window", action: #selector(NSWindow.performClose(_:)), key: "w", target: nil, to: fileMenu)

        let editMenu = NSMenu(title: "Edit")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        add("Undo", action: Selector(("undo:")), key: "z", target: nil, to: editMenu)
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redo)
        editMenu.addItem(.separator())
        add("Cut", action: #selector(NSText.cut(_:)), key: "x", target: nil, to: editMenu)
        add("Copy", action: #selector(NSText.copy(_:)), key: "c", target: nil, to: editMenu)
        add("Paste", action: #selector(NSText.paste(_:)), key: "v", target: nil, to: editMenu)
        add("Select All", action: #selector(NSText.selectAll(_:)), key: "a", target: nil, to: editMenu)

        let windowMenu = NSMenu(title: "Window")
        let windowItem = NSMenuItem(title: "Window", action: nil, keyEquivalent: "")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)
        add("Minimize", action: #selector(NSWindow.performMiniaturize(_:)), key: "m", target: nil, to: windowMenu)
        add("Zoom", action: #selector(NSWindow.performZoom(_:)), key: "", target: nil, to: windowMenu)
        windowMenu.addItem(.separator())
        add("Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), key: "", target: NSApp, to: windowMenu)
        NSApp.windowsMenu = windowMenu

        let helpMenu = NSMenu(title: "Help")
        let helpItem = NSMenuItem(title: "Help", action: nil, keyEquivalent: "")
        helpItem.submenu = helpMenu
        mainMenu.addItem(helpItem)
        add("Gauss Help", action: #selector(helpMenuAction(_:)), key: "?", target: self, to: helpMenu)
        return mainMenu
    }

    @objc private func preferencesMenuAction(_ sender: Any?) { showPreferences() }
    @objc private func newCalculationMenuAction(_ sender: Any?) { newCalculation() }
    @objc private func showCalculatorMenuAction(_ sender: Any?) { showCalculator() }
    @objc private func helpMenuAction(_ sender: Any?) { showHelp() }

    // MARK: - Window Management

    func toggleWindow() {
        guard let controller = workspace.activeCalculator, let window = controller.window else {
            showCalculator()
            return
        }
        switch WindowTogglePolicy.action(isVisible: window.isVisible && !window.isMiniaturized,
                                         isKey: window.isKeyWindow, isAppActive: NSApp.isActive) {
        case .hide: workspace.hideAll()
        case .show: showCalculator()
        }
    }

    private func newCalculation() {
        do { _ = try workspace.newWindow(); NSApp.activate(ignoringOtherApps: true) }
        catch { showWorkspaceError(error) }
    }

    // MARK: - Preferences

    func showPreferences() {
        if preferencesWindow == nil {
            preferencesWindow = PreferencesWindowController()
        }
        applyWindowLevels()
        preferencesWindow?.showWindow(nil)
        preferencesWindow?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Help

    func showHelp() {
        if helpWindow == nil {
            helpWindow = HelpWindowController()
        }
        applyWindowLevels()
        helpWindow?.showWindow(nil)
        helpWindow?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Settings

    @objc private func settingsDidChange() {
        let settings = Settings.shared

        applyWindowLevels()
        applyAppVisibility()

        // Update formatter on the engine
        workspace.applySettings()

        // Update currency update interval
        currencyUpdater.updateInterval = settings.currencyUpdateInterval

        // Apply appearance mode
        applyAppearance()
    }

    private func applyAppVisibility() {
        let visibility = Settings.shared.appVisibility
        let policy: NSApplication.ActivationPolicy = visibility.showsDock ? .regular : .accessory
        if NSApp.activationPolicy() != policy {
            NSApp.setActivationPolicy(policy)
        }
        menuBarController.setVisible(visibility.showsMenuBar)
    }

    private func applyWindowLevels() {
        let alwaysOnTop = Settings.shared.alwaysOnTop
        workspace.calculators.forEach { $0.window?.level = WindowLevelPolicy.calculator(alwaysOnTop: alwaysOnTop) }
        preferencesWindow?.window?.level = WindowLevelPolicy.preferences(alwaysOnTop: alwaysOnTop)
        helpWindow?.window?.level = WindowLevelPolicy.help(alwaysOnTop: alwaysOnTop)
    }

    private func applyAppearance() {
        let mode = Settings.shared.appearanceMode
        switch mode {
        case "light":
            NSApp.appearance = NSAppearance(named: .aqua)
        case "dark":
            NSApp.appearance = NSAppearance(named: .darkAqua)
        default:
            NSApp.appearance = nil // follow system
        }
    }

    private func applyFormatterSettings(engine: GaussEngine) {
        engine.formatter.maxDecimalPlaces = Settings.shared.precision
        engine.formatter.dateFormatString = Settings.shared.dateFormat
    }
}
enum WindowLevelPolicy {
    static func calculator(alwaysOnTop: Bool) -> NSWindow.Level {
        alwaysOnTop ? .floating : .normal
    }

    static func preferences(alwaysOnTop: Bool) -> NSWindow.Level {
        accessory(alwaysOnTop: alwaysOnTop)
    }

    static func help(alwaysOnTop: Bool) -> NSWindow.Level {
        accessory(alwaysOnTop: alwaysOnTop)
    }

    static func accessory(alwaysOnTop: Bool) -> NSWindow.Level {
        alwaysOnTop
            ? NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
            : .normal
    }
}

enum WindowTogglePolicy {
    enum Action {
        case hide
        case show
    }

    static func action(isVisible: Bool, isKey: Bool, isAppActive: Bool) -> Action {
        isVisible && isKey && isAppActive ? .hide : .show
    }
}
