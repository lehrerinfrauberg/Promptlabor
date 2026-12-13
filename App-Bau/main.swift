// Promptlabor – kleine Mac-App. Lädt die Online-Fassung (immer aktuell);
// ohne Internet startet automatisch die mitgelieferte Kopie.
import Cocoa
import WebKit

let ONLINE = URL(string: "https://lehrerinfrauberg.github.io/Promptlabor/")!

final class AppDelegate: NSObject, NSApplicationDelegate, WKUIDelegate, WKNavigationDelegate, WKDownloadDelegate {
    var window: NSWindow!
    var web: WKWebView!
    var offline = false

    func applicationDidFinishLaunching(_ note: Notification) {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        if #available(macOS 12.3, *) { cfg.preferences.isElementFullscreenEnabled = true }

        web = WKWebView(frame: .zero, configuration: cfg)
        web.uiDelegate = self
        web.navigationDelegate = self

        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: min(1180, vis.width), height: min(860, vis.height)),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Promptlabor"
        window.collectionBehavior = [.fullScreenPrimary]
        window.contentView = web
        window.center()
        window.setFrameAutosaveName("Hauptfenster")
        window.makeKeyAndOrderFront(nil)

        web.load(URLRequest(url: ONLINE, cachePolicy: .reloadRevalidatingCacheData, timeoutInterval: 8))
        buildMenu()
        NSApp.activate(ignoringOtherApps: true)
    }

    func ladeOffline() {
        guard !offline else { return }
        offline = true
        let url = Bundle.main.url(forResource: "index", withExtension: "html")!
        web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: Error) { ladeOffline() }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: Error) {
        if (e as NSError).code != NSURLErrorCancelled { ladeOffline() }
    }

    // Links zu anderen Seiten im normalen Browser öffnen; Downloads (QR-Code-Bild) erlauben
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if a.shouldPerformDownload { decisionHandler(.download); return }
        if let u = a.request.url, a.navigationType == .linkActivated, u.host != ONLINE.host, u.scheme != "file", u.scheme != "data" {
            NSWorkspace.shared.open(u); decisionHandler(.cancel); return
        }
        decisionHandler(.allow)
    }
    func webView(_ w: WKWebView, navigationAction a: WKNavigationAction, didBecome d: WKDownload) { d.delegate = self }
    func download(_ d: WKDownload, decideDestinationUsing r: URLResponse, suggestedFilename name: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name.isEmpty ? "QR-Code.png" : name
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        panel.beginSheetModal(for: window) { r in
            if r == .OK, let u = panel.url { try? FileManager.default.removeItem(at: u); completionHandler(u) }
            else { completionHandler(nil) }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }

    func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String,
                 initiatedByFrame f: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = m; a.addButton(withTitle: "OK")
        a.beginSheetModal(for: window) { _ in completionHandler() }
    }
    func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String,
                 initiatedByFrame f: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = m
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Abbrechen")
        a.beginSheetModal(for: window) { r in completionHandler(r == .alertFirstButtonReturn) }
    }

    @objc func neuLaden(_ s: Any?) { offline = false; web.load(URLRequest(url: ONLINE, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)) }

    func buildMenu() {
        let main = NSMenu()
        func sub(_ title: String, _ items: [NSMenuItem]) {
            let it = NSMenuItem(); let m = NSMenu(title: title)
            items.forEach { m.addItem($0) }; it.submenu = m; main.addItem(it)
        }
        func item(_ t: String, _ a: Selector?, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem {
            let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i
        }
        sub("Promptlabor", [
            item("Promptlabor ausblenden", #selector(NSApplication.hide(_:)), "h"),
            .separator(),
            item("Promptlabor beenden", #selector(NSApplication.terminate(_:)), "q")])
        sub("Bearbeiten", [
            item("Widerrufen", Selector(("undo:")), "z"),
            item("Wiederholen", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Ausschneiden", #selector(NSText.cut(_:)), "x"),
            item("Kopieren", #selector(NSText.copy(_:)), "c"),
            item("Einsetzen", #selector(NSText.paste(_:)), "v"),
            item("Alles auswählen", #selector(NSText.selectAll(_:)), "a")])
        let laden = item("Neu laden (aktuelle Version)", #selector(neuLaden(_:)), "r"); laden.target = self
        sub("Darstellung", [laden, .separator(),
            item("Vollbild", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
        sub("Fenster", [
            item("Im Dock ablegen", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Schließen", #selector(NSWindow.performClose(_:)), "w")])
        NSApp.mainMenu = main
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
