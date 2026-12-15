import AppKit
import UniformTypeIdentifiers

/// Owns the control window and the app lifecycle. There is no menu bar item: LiveWall runs in the
/// background, and opening it again (Spotlight, Launchpad, Finder) brings the window back.
@MainActor
public final class LiveWallApplication: NSObject {
    private let model = LiveWallModel()
    private var glass: GlassWindow<ControlView>?

    public override init() {
        super.init()
        NSApp.mainMenu = makeMainMenu()
    }

    /// Called once launching has finished.
    public func start() {
        // Right after login the saved wallpaper just starts, with no window (and nothing at all if
        // there is no wallpaper). Any other launch (Finder, Spotlight, Launchpad, Dock) shows the window.
        if LaunchContext.isLoginLaunch {
            if model.hasVideo {
                NSApp.setActivationPolicy(.accessory)
            } else {
                NSApp.terminate(nil)
            }
        } else {
            showWindow()
        }
    }

    /// Finder "Open With", or a video dropped on the app icon.
    public func open(urls: [URL]) {
        guard let url = urls.first else { return }
        Task { await model.setVideo(from: url) }
    }

    public func showWindow() {
        NSApp.setActivationPolicy(.regular)
        let glass = self.glass ?? makeWindow()
        self.glass = glass
        if !glass.panel.isVisible {
            let size = glass.fittingCardSize()
            let screen = NSScreen.main?.visibleFrame ?? NSScreen.screens[0].visibleFrame
            let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
            glass.place(cardFrame: NSRect(origin: origin, size: size))
            glass.show(makeKey: true)
        } else {
            glass.panel.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
    }

    private func makeWindow() -> GlassWindow<ControlView> {
        let view = ControlView(
            model: model,
            onChoose: { [weak self] in self?.chooseVideo() },
            onClose: { [weak self] in self?.closeWindow() },
            onQuit: { NSApp.terminate(nil) }
        )
        let glass = GlassWindow(rootView: view)
        glass.panel.onEscapePressed = { [weak self] in self?.closeWindow() }
        return glass
    }

    @objc func closeWindow() {
        glass?.hide()
        NSApp.setActivationPolicy(.accessory)
        // With no wallpaper there is nothing left to run in the background.
        if !model.hasVideo { NSApp.terminate(nil) }
    }

    @objc func chooseVideo() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.movie]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.title = "Choose a video"
        panel.prompt = "Set as Wallpaper"
        panel.begin { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { self?.open(urls: [url]) }
        }
    }

    private func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let appItem = NSMenuItem()
        main.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Hide LiveWall", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit LiveWall", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let fileItem = NSMenuItem()
        main.addItem(fileItem)
        let fileMenu = NSMenu(title: "File")
        fileItem.submenu = fileMenu
        let choose = fileMenu.addItem(withTitle: "Choose Video…", action: #selector(chooseVideo), keyEquivalent: "o")
        choose.target = self
        let close = fileMenu.addItem(withTitle: "Close", action: #selector(closeWindow), keyEquivalent: "w")
        close.target = self

        return main
    }
}
