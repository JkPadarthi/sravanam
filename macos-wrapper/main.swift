import Cocoa
import WebKit

// Sravanam for macOS — a thin native shell around the web client.
//
// Why a wrapper and not the Flutter app: the Android player IS native Android
// (Media3 behind MethodChannel "sravanam/media"). There is no such channel here,
// so a Flutter macOS build would draw a library that cannot play a single word.
// The web client already plays, already downloads nothing, and already carries
// the whole library — so this gives it a Dock icon, a real window, and a session
// that survives a relaunch.
//
// It is deliberately thin: no bundled library, no second player to keep in step
// with the phone. If the Mac ever becomes a primary listening device, the honest
// next step is a Flutter macOS target with a real AVPlayer backend.

private let homeURL = URL(string: "https://sravanam.98487840.xyz/")!

final class AppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate {
  private var window: NSWindow!
  private var web: WKWebView!

  func applicationDidFinishLaunching(_ note: Notification) {
    let config = WKWebViewConfiguration()
    // Persistent store: cookies survive a relaunch, so the listener signs in once.
    config.websiteDataStore = .default()
    // Audio starts from a tap anyway; do not let the page autoplay behind a window.
    config.mediaTypesRequiringUserActionForPlayback = .audio

    web = WKWebView(frame: .zero, configuration: config)
    web.navigationDelegate = self
    web.uiDelegate = self
    web.allowsBackForwardNavigationGestures = true
    // Match the app's own background, so there is no white flash under the page.
    web.underPageBackgroundColor = NSColor(
      srgbRed: 14.0 / 255, green: 23.0 / 255, blue: 21.0 / 255, alpha: 1)

    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820),
      // NOT .fullSizeContentView: that lets the page draw underneath the
      // close/minimise/zoom buttons, so the site's own శ్ర mark and title
      // collided with the green button, and the traffic lights sat at a 12 pt
      // inset instead of the platform's 17 pt. A real titlebar reserves the
      // strip and the page starts below it.
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false)
    window.title = "Sravanam"
    // The page shows its own brand and title immediately below this strip;
    // printing the name twice was the other half of what looked wrong.
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.backgroundColor = NSColor(
      srgbRed: 14.0 / 255, green: 23.0 / 255, blue: 21.0 / 255, alpha: 1)
    window.contentView = web
    window.minSize = NSSize(width: 760, height: 560)
    window.center()
    window.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)

    logGeometry()

    buildMenu()
    web.load(URLRequest(url: homeURL))
  }

  // Anything that leaves the site opens in the real browser, not in this window.
  func webView(
    _ webView: WKWebView,
    decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    guard let url = action.request.url else { return decisionHandler(.allow) }
    let external = url.host != nil && url.host != homeURL.host
    if external, action.navigationType == .linkActivated {
      NSWorkspace.shared.open(url)
      return decisionHandler(.cancel)
    }
    decisionHandler(.allow)
  }

  // target="_blank" links: hand them to Safari rather than silently dropping them.
  func webView(
    _ webView: WKWebView,
    createWebViewWith configuration: WKWebViewConfiguration,
    for action: WKNavigationAction,
    windowFeatures: WKWindowFeatures
  ) -> WKWebView? {
    if let url = action.request.url { NSWorkspace.shared.open(url) }
    return nil
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }

  // MARK: - menu

  // MARK: - geometry check

  /// Writes the titlebar reservation to ~/Library/Logs/Sravanam.log.
  ///
  /// This is the measurable form of "the buttons have their own strip": with
  /// .fullSizeContentView the content layout reaches the top of the frame (gap
  /// ~0) and the page draws under the traffic lights; with a real titlebar the
  /// gap is the titlebar height and the content starts below.
  private func logGeometry() {
    let gap = window.frame.height - window.contentLayoutRect.height
    // The traffic lights' own frames: the authoritative placement, independent of
    // screen capture, colour profile, or whether the window is focused.
    func frameOf(_ kind: NSWindow.ButtonType) -> String {
      guard let b = window.standardWindowButton(kind) else { return "none" }
      return String(format: "x=%.1f y=%.1f w=%.1f", b.frame.origin.x, b.frame.origin.y, b.frame.width)
    }
    let buttons = "close[\(frameOf(.closeButton))] mini[\(frameOf(.miniaturizeButton))] zoom[\(frameOf(.zoomButton))]"
    let line = String(
      format: "titlebar reserves %.1f pt; contentLayoutRect h=%.1f frame h=%.1f styleMask=%lu; %@\n",
      gap, window.contentLayoutRect.height, window.frame.height,
      window.styleMask.rawValue, buttons)
    let url = FileManager.default.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Logs/Sravanam.log")
    try? FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    if let handle = try? FileHandle(forWritingTo: url) {
      handle.seekToEndOfFile()
      handle.write(Data(line.utf8))
      try? handle.close()
    } else {
      try? Data(line.utf8).write(to: url)
    }
    NSLog("%@", line.trimmingCharacters(in: .whitespacesAndNewlines))
  }

  @objc private func reload(_ sender: Any?) { web.reload() }
  @objc private func goBack(_ sender: Any?) { if web.canGoBack { web.goBack() } }
  @objc private func goForward(_ sender: Any?) { if web.canGoForward { web.goForward() } }
  @objc private func openInBrowser(_ sender: Any?) {
    if let url = web.url { NSWorkspace.shared.open(url) }
  }

  private func buildMenu() {
    let main = NSMenu()

    let appItem = NSMenuItem()
    let appMenu = NSMenu()
    appMenu.addItem(
      withTitle: "About Sravanam",
      action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Hide Sravanam", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
    appMenu.addItem(.separator())
    appMenu.addItem(
      withTitle: "Quit Sravanam", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    appItem.submenu = appMenu
    main.addItem(appItem)

    let viewItem = NSMenuItem()
    let viewMenu = NSMenu(title: "View")
    for (title, sel, key) in [
      ("Reload", #selector(reload(_:)), "r"),
      ("Back", #selector(goBack(_:)), "["),
      ("Forward", #selector(goForward(_:)), "]"),
      ("Open in Browser", #selector(openInBrowser(_:)), ""),
    ] {
      let item = NSMenuItem(title: title, action: sel, keyEquivalent: key)
      item.target = self
      viewMenu.addItem(item)
    }
    viewItem.submenu = viewMenu
    main.addItem(viewItem)

    // Without these, ⌘C/⌘V do nothing inside web content.
    let editItem = NSMenuItem()
    let editMenu = NSMenu(title: "Edit")
    for (title, sel, key) in [
      ("Cut", #selector(NSText.cut(_:)), "x"),
      ("Copy", #selector(NSText.copy(_:)), "c"),
      ("Paste", #selector(NSText.paste(_:)), "v"),
      ("Select All", #selector(NSText.selectAll(_:)), "a"),
    ] {
      editMenu.addItem(withTitle: title, action: sel, keyEquivalent: key)
    }
    editItem.submenu = editMenu
    main.addItem(editItem)

    NSApp.mainMenu = main
  }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
