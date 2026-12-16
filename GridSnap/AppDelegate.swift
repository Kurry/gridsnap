import Cocoa

@NSApplicationMain
class AppDelegate: NSObject, NSApplicationDelegate {

    private let accessibilityAuthorization = AccessibilityAuthorization()
    private(set) var statusItem: NSStatusItem?
    var windowAccess = WindowAccess()
    private var cascadeAppsSubmenu: NSMenu?
    private var tileAppsSubmenu: NSMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        // Hosted tests provide their own menu and windows, without prompting for access.
        if NSClassFromString("XCTestCase") != nil { return }
        #endif
        let trusted = accessibilityAuthorization.checkAccessibility {
            self.installStatusItem()
        }
        if trusted { installStatusItem() }
    }

    func installStatusItem() {
        // AppKit mirrors a single item onto each menu bar with room for it.
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: 18)
        item.autosaveName = "GridSnap"
        if let button = item.button {
            button.setAccessibilityLabel("GridSnap")
            button.toolTip = "GridSnap\nIf the icon is hidden on another display, Command-drag it toward the clock."
            button.imageScaling = .scaleProportionallyDown
            if #available(macOS 11.0, *) {
                button.image = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: "GridSnap")
            }
            if button.image == nil {
                button.image = NSImage(named: "StatusTemplate")
            }
            if button.image == nil {
                button.title = "G"
            }
        }
        item.menu = makeMenu()
        statusItem = item
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // A crowded bar can hide even an item whose isVisible is true.
        guard let menu = statusItem?.menu else { return true }
        menu.popUp(positioning: nil, at: windowAccess.mouseLocation(), in: nil)
        return false
    }

    func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let cascadeItem = NSMenuItem(title: "Cascade", action: nil, keyEquivalent: "")
        let cascadeMenu = NSMenu(title: "Cascade")
        cascadeMenu.delegate = self
        cascadeMenu.autoenablesItems = false
        cascadeAppsSubmenu = cascadeMenu
        cascadeItem.submenu = cascadeMenu
        menu.addItem(cascadeItem)

        let tileItem = NSMenuItem(title: "Tile", action: nil, keyEquivalent: "")
        let tileMenu = NSMenu(title: "Tile")
        tileMenu.delegate = self
        tileMenu.autoenablesItems = false
        tileAppsSubmenu = tileMenu
        tileItem.submenu = tileMenu
        menu.addItem(tileItem)

        let tileAll = NSMenuItem(title: "Tile All Apps", action: #selector(tileAllApps), keyEquivalent: "")
        tileAll.target = self
        menu.addItem(tileAll)

        let review = NSMenuItem(title: "Review Tile All Apps…", action: #selector(reviewTileAllApps), keyEquivalent: "")
        review.target = self
        menu.addItem(review)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quitItem)

        return menu
    }

    private func populateAppSubmenu(_ menu: NSMenu, action: Selector) {
        menu.removeAllItems()
        let windows = windowAccess.windows()
        var seen = Set<pid_t>()
        var apps: [(name: String, pid: pid_t, icon: NSImage?)] = []
        for w in windows {
            guard let pid = w.pid, !seen.contains(pid) else { continue }
            seen.insert(pid)
            let app = NSWorkspace.shared.runningApplications.first { $0.processIdentifier == pid }
            apps.append((name: app?.localizedName ?? "Unknown", pid: pid, icon: app?.icon))
        }
        apps.sort { $0.name < $1.name }
        for info in apps {
            let item = NSMenuItem(title: info.name, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = NSNumber(value: info.pid)
            item.isEnabled = true
            if let icon = info.icon {
                let img = icon.copy() as! NSImage
                img.size = NSSize(width: 16, height: 16)
                item.image = img
            }
            menu.addItem(item)
        }
        if apps.isEmpty {
            let empty = NSMenuItem(title: "No windows on screen", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
    }

    @objc private func cascadeApp(sender: NSMenuItem) {
        guard let pid = sender.representedObject as? NSNumber else { return }
        MultiWindowManager.cascadeWindowsForPID(pid_t(pid.int32Value), access: windowAccess)
    }

    @objc private func tileApp(sender: NSMenuItem) {
        guard let pid = sender.representedObject as? NSNumber else { return }
        MultiWindowManager.tileWindowsForPID(pid_t(pid.int32Value), access: windowAccess)
    }

    @objc private func tileAllApps() {
        runTileAll(review: false)
    }

    @objc private func reviewTileAllApps() {
        runTileAll(review: true)
    }

    private func runTileAll(review: Bool) {
        if let failure = MultiWindowManager.tileAllWindowsOnScreen(access: windowAccess, review: review ? confirmTiling : nil) {
            AlertUtil.oneButtonAlert(question: "GridSnap couldn’t finish tiling", text: failure.rawValue)
        }
    }

    func confirmTiling(on screen: NSScreen, targets: [MultiWindowManager.TileTarget]) -> Bool {
        let alert = NSAlert()
        if targets.isEmpty {
            alert.messageText = "No eligible windows on \(screen.localizedName)"
            alert.runModal()
            return false
        }
        alert.messageText = "Tile \(targets.count) \(targets.count == 1 ? "window" : "windows") on \(screen.localizedName)?"
        alert.informativeText = targets.map { target in
            let app = target.info.processName ?? "Process \(target.info.pid)"
            let title = target.window.title?.components(separatedBy: .newlines).joined(separator: " ") ?? ""
            return "\(app)  ·  \(title.isEmpty ? "Window \(target.info.id)" : title)"
        }.joined(separator: "\n")
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Tile All Apps")
        return alert.runModal() == .alertSecondButtonReturn
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu == cascadeAppsSubmenu {
            populateAppSubmenu(menu, action: #selector(cascadeApp))
        } else if menu == tileAppsSubmenu {
            populateAppSubmenu(menu, action: #selector(tileApp))
        }
    }
}
