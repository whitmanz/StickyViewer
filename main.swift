// StickyViewer — transparent borderless floating window that loads the interview prep HTML.
// Editable build: the page can edit its own DATA and post it back to be saved to disk.
//
// Build:  swiftc -O main.swift DocxParser.swift -o StickyViewer
// Usage:  ./StickyViewer [path-to-html]
//         If no path is given, looks for Interview_Prep.html in the app bundle,
//         then in the current working directory.

import Cocoa
import WebKit
import UniformTypeIdentifiers

let args = CommandLine.arguments
let htmlPath: String = {
    if args.count > 1 { return args[1] }
    if let bundled = Bundle.main.path(forResource: "Interview_Prep", ofType: "html") { return bundled }
    return "Interview_Prep.html"
}()
let htmlURL = URL(fileURLWithPath: htmlPath)

let app = NSApplication.shared
app.setActivationPolicy(.regular)

final class Coordinator: NSObject, NSApplicationDelegate, WKScriptMessageHandler {
    var window: NSWindow!
    var webView: WKWebView!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let config = WKWebViewConfiguration()
        let contentController = WKUserContentController()
        contentController.add(self, name: "stickyBridge")
        config.userContentController = contentController

        webView = WKWebView(frame: .zero, configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        if #available(macOS 13.0, *) {
            webView.underPageBackgroundColor = .clear
        }

        window = NSWindow(
            contentRect: NSRect(origin: CGPoint(x: 220, y: 160), size: CGSize(width: 640, height: 700)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.level = .floating
        window.contentView = webView
        window.makeKeyAndOrderFront(nil)

        webView.loadFileURL(htmlURL, allowingReadAccessTo: htmlURL.deletingLastPathComponent())

        // Menu bar: Cmd+Q plus the standard Edit commands that WKWebView relies on.
        // Without these items, Cmd+C/V/A/X/Z and the right-click menu do not work.
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit StickyViewer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu()
        editMenu.addItem(withTitle: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: NSSelectorFromString("redo:"), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: NSSelectorFromString("cut:"), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: NSSelectorFromString("copy:"), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: NSSelectorFromString("paste:"), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Delete", action: NSSelectorFromString("delete:"), keyEquivalent: "")
        editMenu.addItem(withTitle: "Select All", action: NSSelectorFromString("selectAll:"), keyEquivalent: "a")
        editItem.submenu = editMenu

        app.mainMenu = mainMenu

        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - JS bridge
    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "stickyBridge",
              let body = message.body as? [String: Any],
              let action = body["action"] as? String else { return }
        if action == "save", let data = body["data"] as? String {
            saveData(data)
        } else if action == "import" {
            chooseDocx()
        }
    }

    // MARK: - Import Word
    private func chooseDocx() {
        let panel = NSOpenPanel()
        panel.title = "Import Word document"
        panel.message = "Choose a .docx with Heading 1 = theme, Heading 2 = question, body = answer."
        if #available(macOS 12.0, *) {
            panel.allowedContentTypes = [UTType(filenameExtension: "docx")!]
        } else {
            panel.allowedFileTypes = ["docx"]
        }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] result in
            guard result == .OK, let url = panel.url, let self = self else { return }
            let data = parseDocx(url.path)
            if data.isEmpty {
                self.evalJS("window.importFailed('No questions found. Use Heading 1/2 styles in Word.')")
                return
            }
            do {
                let jsonData = try JSONSerialization.data(withJSONObject: data, options: [])
                let json = String(data: jsonData, encoding: .utf8) ?? "[]"
                // Escape anything that could break a JS string literal inside a JSON value.
                let safe = json.replacingOccurrences(of: "</", with: "<\\/")
                              .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
                              .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
                self.evalJS("window.loadImportedData(\(safe))")
            } catch {
                let reason = error.localizedDescription.replacingOccurrences(of: "'", with: "\\'")
                self.evalJS("window.importFailed('Could not read document: \(reason)')")
            }
        }
    }

    private func evalJS(_ js: String) {
        DispatchQueue.main.async { self.webView.evaluateJavaScript(js, completionHandler: nil) }
    }

    private func saveData(_ newDataJSON: String) {
        do {
            // If an answer contains a literal </script> it would terminate the <script>
            // block when the HTML is parsed again. Escape the slash; JS reads it as "/".
            let safeJSON = newDataJSON.replacingOccurrences(of: "</", with: "<\\/")
            let original = try String(contentsOf: htmlURL, encoding: .utf8)
            let startTag = "/*DATA_START*/"
            let endTag = "/*DATA_END*/"
            guard let sRange = original.range(of: startTag),
                  let eRange = original.range(of: endTag, range: sRange.upperBound..<original.endIndex) else {
                callback(ok: false, msg: "markers not found")
                return
            }
            // Replace only the array literal between the two markers; keep the `let DATA = ` prefix intact.
            // Start at the `let DATA = ` (or legacy `const DATA = `) immediately before the start marker.
            let letRange = original.range(of: "let DATA = ", range: original.startIndex..<sRange.lowerBound)
            let constRange = original.range(of: "const DATA = ", range: original.startIndex..<sRange.lowerBound)
            let prefixRange = letRange ?? constRange
            let fullStart = prefixRange?.lowerBound ?? sRange.lowerBound
            let fullRange = fullStart..<eRange.upperBound
            let replacement = "let DATA = " + startTag + safeJSON + endTag
            var updated = original
            updated.replaceSubrange(fullRange, with: replacement)

            // Backup with timestamp before overwriting.
            let fm = FileManager.default
            let df = DateFormatter()
            df.dateFormat = "yyyyMMdd-HHmmss"
            let stamp = df.string(from: Date())
            let backupURL = htmlURL.deletingPathExtension()
                .appendingPathExtension("bak-\(stamp).html")
            if fm.fileExists(atPath: backupURL.path) {
                try? fm.removeItem(at: backupURL)
            }
            try fm.copyItem(at: htmlURL, to: backupURL)

            try updated.write(to: htmlURL, atomically: true, encoding: .utf8)
            callback(ok: true, msg: "")
        } catch {
            callback(ok: false, msg: error.localizedDescription)
        }
    }

    private func callback(ok: Bool, msg: String) {
        let flag = ok ? "true" : "false"
        let escaped = msg.replacingOccurrences(of: "'", with: "\\'")
        let js = "window.savedToDisk(\(flag), '\(escaped)')"
        DispatchQueue.main.async {
            self.webView.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let delegate = Coordinator()
app.delegate = delegate
app.run()
