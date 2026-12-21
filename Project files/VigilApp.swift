//
//  VigilApp.swift
//  Vigil
//
//  CHANGES IN THIS REVISION
//  - Right-click (or ctrl-click) the menu bar icon: Open, Full Window, Settings, New conversation,
//    Launch at login, About, Quit. Left click still toggles the popover.
//  - Selected text is captured BEFORE the popover activates Vigil (while the other app is still focused).
//  - Popover can be "pinned" so it doesn't vanish while a file picker is open.
//  - WindowManager: Full View and Settings are real windows opened from AppKit, so they work from the
//    menu bar menu, the popover and the keyboard. The Dock icon appears only while a window is open.
//  - History is flushed to disk on quit.
//  - The app sets its own accessory activation policy (no Dock icon even without LSUIElement).
//  - Hotkey registration problems are surfaced in the menu and the icon tooltip.
//

import SwiftUI
import AppKit
import Combine

// MARK: - Helpers

/// `activate(ignoringOtherApps:)` is deprecated on macOS 14+.
func activateVigil() {
    if #available(macOS 14.0, *) {
        NSApp.activate()
    } else {
        NSApp.activate(ignoringOtherApps: true)
    }
}

// MARK: - Window roots

private struct FullWindowRoot: View {
    var body: some View {
        ContentView(isFullWindow: true)
    }
}

private struct SettingsRoot: View {
    @AppStorage("uiFont") private var uiFontRaw: String = UIFontChoice.system.rawValue

    var body: some View {
        SettingsView()
            .fontDesign((UIFontChoice(rawValue: uiFontRaw) ?? .system).fontDesign)
    }
}

// MARK: - Window manager

/// Owns the Full View and Settings windows. Call from anywhere:
///   WindowManager.shared.showFull()
///   WindowManager.shared.showSettings()
final class WindowManager: NSObject, NSWindowDelegate {
    static let shared = WindowManager()

    private var fullWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func showFull() {
        AppDelegate.sharedMenuBar?.closePopover()

        if let window = fullWindow {
            bringToFront(window)
            return
        }

        let host = NSHostingController(rootView: FullWindowRoot())
        host.sizingOptions = []

        let window = NSWindow(contentViewController: host)
        window.title = "Vigil"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 920, height: 680))
        window.contentMinSize = NSSize(width: 680, height: 500)
        window.isReleasedWhenClosed = false
        window.delegate = self
        if !window.setFrameUsingName("VigilFullWindow") { window.center() }
        window.setFrameAutosaveName("VigilFullWindow")

        fullWindow = window
        bringToFront(window)
    }

    func showSettings() {
        AppDelegate.sharedMenuBar?.closePopover()

        if let window = settingsWindow {
            bringToFront(window)
            return
        }

        let host = NSHostingController(rootView: SettingsRoot())
        host.sizingOptions = []

        let window = NSWindow(contentViewController: host)
        window.title = "Vigil Settings"
        window.styleMask = [.titled, .closable]
        window.setContentSize(NSSize(width: 740, height: 530))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()

        settingsWindow = window
        bringToFront(window)
    }

    func closeSettings() {
        settingsWindow?.close()
    }

    private func bringToFront(_ window: NSWindow) {
        // A regular policy gives the window a Dock icon and lets it come to the front properly.
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        activateVigil()
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === fullWindow { fullWindow = nil }
        if window === settingsWindow { settingsWindow = nil }

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.fullWindow == nil && self.settingsWindow == nil {
                NSApp.setActivationPolicy(.accessory)
            }
        }
    }
}

// MARK: - Menu bar controller

final class MenuBarController: NSObject, ObservableObject, NSPopoverDelegate {
    private var statusItem: NSStatusItem?
    private var popover: NSPopover?
    private var cancellables = Set<AnyCancellable>()
    private var hotkeyProblem: String?

    func setup(contentView: AnyView) {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.statusItem = item

        let pop = NSPopover()
        pop.contentSize = NSSize(width: 380, height: 500)
        pop.behavior = .transient
        pop.animates = true
        pop.delegate = self
        pop.contentViewController = NSHostingController(rootView: contentView)
        self.popover = pop

        if let button = item.button {
            button.image = NSImage(systemSymbolName: "eye.fill", accessibilityDescription: "Vigil")
            button.image?.isTemplate = true
            button.toolTip = "Vigil"
            button.target = self
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        AppState.shared.$streamingThreadIDs
            .map { !$0.isEmpty }
            .removeDuplicates()
            .combineLatest(AppState.shared.$unread)            .receive(on: DispatchQueue.main)
            .sink { [weak self] isStreaming, unread in
                self?.updateIcon(isStreaming: isStreaming, unread: unread)
            }
            .store(in: &cancellables)

        HotKeyManager.shared.$registrationError
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in
                self?.hotkeyProblem = message
                self?.statusItem?.button?.toolTip = message ?? "Vigil"
            }
            .store(in: &cancellables)
    }

    func updateIcon(isStreaming: Bool, unread: Bool) {
        guard let button = statusItem?.button else { return }
        let symbolName = isStreaming ? "sparkles" : (unread ? "eye.circle.fill" : "eye.fill")
        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Vigil")
        button.image?.isTemplate = true
    }

    // MARK: Popover

    /// `.transient` closes when focus moves (for example to a file picker).
    /// Pin it around anything that steals focus, then unpin:
    ///   AppDelegate.sharedMenuBar?.setPopoverPinned(true)
    func setPopoverPinned(_ pinned: Bool) {
        popover?.behavior = pinned ? .applicationDefined : .transient
    }

    func closePopover() {
        guard let popover, popover.isShown else { return }
        popover.performClose(nil)
        AppState.shared.popoverVisible = false
    }

    @objc func togglePopover(_ sender: AnyObject?) {
        guard let button = statusItem?.button, let popover else { return }
        if popover.isShown {
            popover.performClose(sender)
            AppState.shared.popoverVisible = false
        } else {
            // Read the selection while the previous app still has focus.
            if !NSApp.isActive {
                AppState.shared.captureSelectionFromFrontApp()
            }
            AppState.shared.unread = false
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            activateVigil()
            AppState.shared.popoverVisible = true
        }
    }

    func popoverDidClose(_ notification: Notification) {
        AppState.shared.popoverVisible = false
        // Never leave the popover pinned by accident.
        popover?.behavior = .transient
    }

    // MARK: Status item click / context menu

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if isSecondary {
            showContextMenu()
        } else {
            togglePopover(sender)
        }
    }

    private func showContextMenu() {
        closePopover()

        let menu = NSMenu()
        menu.autoenablesItems = false

        func add(_ title: String, _ action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = [.command]) {
            let entry = NSMenuItem(title: title, action: action, keyEquivalent: key)
            entry.keyEquivalentModifierMask = modifiers
            entry.target = self
            menu.addItem(entry)
        }

        add("Open Vigil", #selector(menuOpenPopover))
        add("Open Full Window", #selector(menuOpenFull), key: "w", modifiers: [.command, .shift])
        add("New Conversation", #selector(menuNewConversation), key: "n")
        menu.addItem(.separator())
        add("Settings…", #selector(menuOpenSettings), key: ",")

        let login = NSMenuItem(title: "Launch at Login", action: #selector(menuToggleLogin), keyEquivalent: "")
        login.target = self
        login.state = LaunchAtLogin.isEnabled ? .on : .off
        menu.addItem(login)

        if hotkeyProblem != nil {
            menu.addItem(.separator())
            let warning = NSMenuItem(title: "⚠︎ Global shortcut unavailable. Change it in Settings.",
                                     action: nil, keyEquivalent: "")
            warning.isEnabled = false
            menu.addItem(warning)
        }

        menu.addItem(.separator())
        add("About Vigil", #selector(menuAbout))
        add("Quit Vigil", #selector(menuQuit), key: "q")

        // Attach the menu only for this click so left-click keeps toggling the popover.
        statusItem?.menu = menu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    @objc private func menuOpenPopover() {
        if !(popover?.isShown ?? false) { togglePopover(nil) }
    }

    @objc private func menuOpenFull() {
        WindowManager.shared.showFull()
    }

    @objc private func menuOpenSettings() {
        WindowManager.shared.showSettings()
    }

    @objc private func menuNewConversation() {
        AppState.shared.startNewThread()
        menuOpenPopover()
    }

    @objc private func menuToggleLogin() {
        LaunchAtLogin.set(!LaunchAtLogin.isEnabled)
    }

    @objc private func menuAbout() {
        activateVigil()
        NSApp.orderFrontStandardAboutPanel(nil)
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}

// MARK: - App delegate

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var sharedMenuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar app: no Dock icon until a window is opened.
        NSApp.setActivationPolicy(.accessory)

        let controller = MenuBarController()
        controller.setup(contentView: AnyView(ContentView(isFullWindow: false)))
        Self.sharedMenuBar = controller

        HotKeyManager.shared.onTrigger = {
            controller.togglePopover(nil)
        }
        HotKeyManager.shared.register(Prefs.hotkey)

        if Prefs.completionNotify != .off {
            NotificationService.requestPermissionIfNeeded()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Saves any partial reply and forces the debounced write to disk.
        AppState.shared.saveThread()
        ThreadStore.flush()
    }
}

// MARK: - App

@main
struct VigilApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // All real UI lives in the status item popover and WindowManager windows.
        // SwiftUI still needs one scene, so this one is empty; its commands drive our windows.
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { WindowManager.shared.showSettings() }
                    .keyboardShortcut(",", modifiers: .command)
                Button("Open Full Window") { WindowManager.shared.showFull() }
                    .keyboardShortcut("w", modifiers: [.command, .shift])
            }
        }
    }
}

