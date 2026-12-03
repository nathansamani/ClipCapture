import AppKit
import ApplicationServices
import Carbon
import ImageIO
import ServiceManagement
import UniformTypeIdentifiers

// The event tap only examines the two screenshot shortcuts; it never records keystrokes.
final class App: NSObject, NSApplicationDelegate {
    var status: NSStatusItem!
    var tap: CFMachPort?
    var source: CFRunLoopSource?
    var capturing = false
    let queue = DispatchQueue(label: "capture.encode", qos: .userInitiated)

    func applicationDidFinishLaunching(_ notification: Notification) {
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "camera.viewfinder", accessibilityDescription: "ClipCapture")
        refreshMenu()
        installTap()
        if !UserDefaults.standard.bool(forKey: "didConfigureLogin") {
            do { try SMAppService.mainApp.register(); UserDefaults.standard.set(true, forKey: "didConfigureLogin") }
            catch { NSLog("Login registration failed: %@", error.localizedDescription) }
        }
        if tap == nil { authorize() }
    }

    func refreshMenu() {
        let menu = NSMenu()
        let title = NSMenuItem(title: tap == nil ? "Raccourcis inactifs" : "Captures compressées actives", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Capturer une zone", action: #selector(captureArea), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Capturer l’écran principal", action: #selector(captureScreen), keyEquivalent: ""))
        if tap == nil {
            menu.addItem(NSMenuItem(title: "Autoriser les raccourcis…", action: #selector(authorize), keyEquivalent: ""))
        }
        let login = NSMenuItem(title: "Ouvrir à la connexion", action: #selector(toggleLogin), keyEquivalent: "")
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quitter ClipCapture", action: #selector(quit), keyEquivalent: "q"))
        status.menu = menu
    }

    func installTap() {
        guard tap == nil, AXIsProcessTrusted() else { refreshMenu(); return }
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let app = Unmanaged<App>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = app.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            let f = event.flags
            let required: CGEventFlags = [.maskCommand, .maskShift]
            let forbidden: CGEventFlags = [.maskAlternate, .maskSecondaryFn]
            guard type == .keyDown, (key == 20 || key == 21), f.contains(required), f.intersection(forbidden).isEmpty,
                  true else { return Unmanaged.passUnretained(event) }
            if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                DispatchQueue.main.async { app.beginCapture(interactive: key == 21) }
            }
            return nil
        }
        tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: callback,
                                userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let tap {
            source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
            if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
            CGEvent.tapEnable(tap: tap, enable: true)
        }
        refreshMenu()
    }

    @objc func authorize() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            if AXIsProcessTrusted() { self.installTap(); if self.tap != nil { timer.invalidate() } }
        }
    }
    @objc func captureArea() { beginCapture(interactive: true) }
    @objc func captureScreen() { beginCapture(interactive: false) }
    @objc func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { alert("Impossible de modifier l’ouverture à la connexion : \(error.localizedDescription)") }
        refreshMenu()
    }
    @objc func quit() { NSApplication.shared.terminate(nil) }
    func alert(_ message: String) { let a = NSAlert(); a.messageText = "ClipCapture"; a.informativeText = message; a.runModal() }

    func beginCapture(interactive: Bool) {
        guard !capturing else { NSSound.beep(); return }
        capturing = true
        let before = NSPasteboard.general.changeCount
        queue.async {
            // Avoid the held Control key redirecting the native selector directly to the clipboard.
            for _ in 0..<100 {
                let held = CGEventSource.flagsState(.combinedSessionState)
                if held.intersection([.maskControl, .maskCommand, .maskShift]).isEmpty { break }
                Thread.sleep(forTimeInterval: 0.02)
            }
            if !CGEventSource.flagsState(.combinedSessionState).intersection([.maskControl, .maskCommand, .maskShift]).isEmpty {
                DispatchQueue.main.async { self.capturing = false; self.alert("Relâche les touches du raccourci avant la capture.") }
                return
            }
            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ClipCapture-\(UUID().uuidString)", isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
                defer { try? FileManager.default.removeItem(at: dir) }
                let file = dir.appendingPathComponent("capture.png")
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                process.arguments = interactive ? ["-i", file.path] : ["-m", file.path]
                try process.run(); process.waitUntilExit()
                guard process.terminationStatus == 0 else {
                    DispatchQueue.main.async { self.capturing = false; self.alert("La capture macOS a échoué. Vérifie l’autorisation d’enregistrement de l’écran dans les réglages macOS.") }
                    return
                }
                guard FileManager.default.fileExists(atPath: file.path) else {
                    DispatchQueue.main.async { self.capturing = false }
                    return
                }
                let image = try Encoder.encode(url: file)
                DispatchQueue.main.async {
                    defer { self.capturing = false }
                    let pb = NSPasteboard.general
                    guard pb.changeCount == before else { self.alert("Le presse-papier a changé pendant la capture. L’image n’a pas remplacé son contenu."); return }
                    let item = NSPasteboardItem()
                    item.setData(image.data, forType: NSPasteboard.PasteboardType(image.type))
                    pb.clearContents()
                    if !pb.writeObjects([item]) { self.alert("Impossible de copier l’image dans le presse-papier.") }
                }
            } catch {
                DispatchQueue.main.async { self.capturing = false; self.alert("La capture a échoué : \(error.localizedDescription)") }
            }
        }
    }
}

enum Encoder {
    struct Result { let data: Data; let type: String }
    enum Failure: Error { case unreadable, encoding }
    static func containsTransparency(_ image: CGImage) -> Bool {
        guard [.first, .last, .premultipliedFirst, .premultipliedLast, .alphaOnly].contains(image.alphaInfo) else { return false }
        let width = image.width, height = image.height
        guard width > 0, height > 0, width <= Int.max / 4 / height else { return true }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { return true }
        for index in stride(from: 3, to: pixels.count, by: 4) where pixels[index] != 255 { return true }
        return false
    }
    static func quantizedPNG(url: URL) -> Data? {
        // Optional: use an existing local pngquant, never require it for the app to work.
        guard let tool = ["/opt/homebrew/bin/pngquant", "/usr/local/bin/pngquant"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return nil }
        let output = url.deletingLastPathComponent().appendingPathComponent("quant-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: output) }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: tool)
        task.arguments = ["--force", "--speed", "5", "--quality=80-95", "--skip-if-larger", "--output", output.path, "--", url.path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
            guard task.terminationStatus == 0 else { return nil }
            return try Data(contentsOf: output)
        } catch { return nil }
    }
    static func encode(url: URL) throws -> Result {
        let original = try Data(contentsOf: url)
        guard let source = CGImageSourceCreateWithData(original as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw Failure.unreadable }
        // Keep actual transparency unchanged; palettes can alter alpha values.
        guard !containsTransparency(image) else { return Result(data: original, type: UTType.png.identifier) }
        var best = Result(data: original, type: UTType.png.identifier)
        if let png = quantizedPNG(url: url), png.count < best.data.count {
            best = Result(data: png, type: UTType.png.identifier)
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return best }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.60] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return best }
        if data.length < best.data.count { return Result(data: data as Data, type: UTType.jpeg.identifier) }
        return best
    }
}

if CommandLine.arguments.count == 3 && CommandLine.arguments[1] == "--test-encode" {
    do {
        let input = URL(fileURLWithPath: CommandLine.arguments[2])
        let result = try Encoder.encode(url: input)
        print("type=\(result.type) input=\((try Data(contentsOf: input)).count) output=\(result.data.count)")
        exit(0)
    } catch { fputs("encode failed: \(error)\n", stderr); exit(1) }
}
let app = NSApplication.shared
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
