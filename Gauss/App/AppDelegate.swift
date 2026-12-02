import Cocoa
import GaussEngine
import KeyboardShortcuts

extension KeyboardShortcuts.Name {
    static let toggleGauss = Self("toggleGauss", default: .init(.space, modifiers: .control))
}


class AppDelegate: NSObject, NSApplicationDelegate {

    private var menuBarController: MenuBarController!
    private var calculatorWindow: CalculatorWindowController!
    private var currencyUpdater: CurrencyUpdater!
    private var preferencesWindow: PreferencesWindowController?
    private var helpWindow: HelpWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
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
        debugLog("MenuBarController created")

        // Create the calculator window controller
        calculatorWindow = CalculatorWindowController(engine: engine)
        debugLog("CalculatorWindowController created")

        // Create the currency updater and hook it up to the menu bar
        currencyUpdater = CurrencyUpdater(currencyConverter: engine.currencyConverter)
        currencyUpdater.onRatesUpdated = { [weak self] statusText in
            self?.menuBarController.updateCurrencyStatus(statusText)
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
            self?.calculatorWindow.window?.isVisible ?? false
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

        NSApp.mainMenu = makeApplicationMenu()
        applyAppVisibility()

        // Show the calculator window
        calculatorWindow.showWindow(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showCalculator()
        return true
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        // Command+Tab should restore the calculator, but should not put it in
        // front of an already-open Preferences or Help window.
        guard Settings.shared.appVisibility.showsDock,
              calculatorWindow != nil,
              calculatorWindow.window?.isVisible != true,
              preferencesWindow?.window?.isVisible != true,
              helpWindow?.window?.isVisible != true else { return }
        showCalculator()
    }

    private func showCalculator() {
        guard calculatorWindow != nil else { return }
        calculatorWindow.showWindow(nil)
        calculatorWindow.window?.makeKeyAndOrderFront(nil)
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
        guard let window = calculatorWindow.window else { return }
        switch WindowTogglePolicy.action(
            isVisible: window.isVisible,
            isKey: window.isKeyWindow,
            isAppActive: NSApp.isActive
        ) {
        case .hide:
            window.orderOut(nil)
        case .show:
            calculatorWindow.showWindow(nil)
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func newCalculation() {
        calculatorWindow.clearDocument()
        calculatorWindow.showWindow(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        calculatorWindow.applySettings()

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
        calculatorWindow.window?.level = WindowLevelPolicy.calculator(alwaysOnTop: alwaysOnTop)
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
