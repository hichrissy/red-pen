// Red Pen: tap left Control (or press ⌃⌥D), talk and draw on the screen, then tap again.
// The marked-up screenshot and the words you spoke are pasted into the app you were in.
import Cocoa
import Carbon.HIToolbox
import Speech
import AVFoundation
import ScreenCaptureKit

let outDir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("RedPen")

// MARK: - Drawing layer

final class OverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

final class DrawView: NSView {
    var strokes: [(path: NSBezierPath, colour: NSColor)] = []
    var onFinish: (() -> Void)?
    var onCancel: (() -> Void)?

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }

    override func mouseDown(with e: NSEvent) {
        let p = NSBezierPath()
        p.lineWidth = Prefs.penWidth
        p.lineCapStyle = .round
        p.lineJoinStyle = .round
        p.move(to: convert(e.locationInWindow, from: nil))
        strokes.append((p, Prefs.penColour))
        needsDisplay = true
    }

    override func mouseDragged(with e: NSEvent) {
        strokes.last?.path.line(to: convert(e.locationInWindow, from: nil))
        needsDisplay = true
    }

    override func keyDown(with e: NSEvent) {
        switch Int(e.keyCode) {
        case kVK_Escape: onCancel?()
        case kVK_Return: onFinish?()
        case kVK_ANSI_Z where e.modifierFlags.contains(.command):
            if !strokes.isEmpty { strokes.removeLast(); needsDisplay = true }
        default: break
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // A faint tint shows that Red Pen is on and catches every click.
        NSColor(calibratedRed: 1, green: 0, blue: 0, alpha: 0.03).setFill()
        bounds.fill()
        let border = NSBezierPath(rect: bounds.insetBy(dx: 2, dy: 2))
        border.lineWidth = 4
        NSColor.systemRed.withAlphaComponent(0.6).setStroke()
        border.stroke()
        drawStrokes()
    }

    /// Marker look: a thin white edge under a thick, bright red line.
    func drawStrokes() {
        for s in strokes {
            let edge = s.path.copy() as! NSBezierPath
            edge.lineWidth = s.path.lineWidth + 3
            NSColor.white.withAlphaComponent(0.8).setStroke()
            edge.stroke()
        }
        for s in strokes {
            s.colour.setStroke()
            s.path.stroke()
        }
    }
}

// MARK: - Listening bar

final class ListeningBar: NSView {
    private let dot = NSView()
    private let words = NSTextField(wrappingLabelWithString: "")
    private let hint = NSTextField(labelWithString: "")

    init(width: CGFloat) {
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: 86))
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 0.88).cgColor
        layer?.cornerRadius = 18
        layer?.borderWidth = 1
        layer?.borderColor = NSColor(calibratedWhite: 1, alpha: 0.12).cgColor

        dot.wantsLayer = true
        dot.layer?.backgroundColor = NSColor.systemRed.cgColor
        dot.layer?.cornerRadius = 6
        dot.frame = NSRect(x: 22, y: 51, width: 12, height: 12)
        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0.25
        pulse.duration = 0.8
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        dot.layer?.add(pulse, forKey: "pulse")
        addSubview(dot)

        words.font = .systemFont(ofSize: 17, weight: .medium)
        words.textColor = .white
        words.maximumNumberOfLines = 2
        words.lineBreakMode = .byTruncatingHead
        words.frame = NSRect(x: 48, y: 34, width: width - 70, height: 44)
        addSubview(words)

        hint.font = .systemFont(ofSize: 12)
        hint.textColor = NSColor(calibratedWhite: 1, alpha: 0.55)
        hint.frame = NSRect(x: 48, y: 12, width: width - 70, height: 16)
        addSubview(hint)

        show("")
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ spoken: String) {
        words.stringValue = spoken.isEmpty ? "Listening. Talk and draw." : spoken
        words.textColor = spoken.isEmpty ? NSColor(calibratedWhite: 1, alpha: 0.7) : .white
        let send = held ? "Let go of \(keyName) to send" : "Tap \(keyName) to send"
        hint.stringValue = "\(send)  ·  Esc to cancel  ·  ⌘Z to undo"
    }

    /// True while the trigger key is held down for this session.
    var held = false { didSet { show(words.stringValue == "Listening. Talk and draw." ? "" : words.stringValue) } }

    private var keyName: String {
        switch Prefs.triggerKey {
        case kVK_RightControl: return "right Control"
        case kVK_RightCommand: return "right Command"
        default: return "left Control"
        }
    }
}

// MARK: - Speech

final class Listener {
    private let recogniser = SFSpeechRecognizer(locale: Locale(identifier: "en-GB"))
    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var finished: ((String) -> Void)?
    private(set) var text = ""
    var onUpdate: ((String) -> Void)?
    /// After a pause the recogniser starts a new stretch with only the new words,
    /// so finished stretches are kept here.
    private var said = ""
    /// The recogniser's text when the last stretch finished, in case it keeps the old words.
    private var heardBefore = ""

    func start() {
        text = ""
        said = ""
        heardBefore = ""
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        req.addsPunctuation = true
        if recogniser?.supportsOnDeviceRecognition == true { req.requiresOnDeviceRecognition = true }
        request = req

        let input = engine.inputNode
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0)) { buf, _ in
            req.append(buf)
        }
        engine.prepare()
        do { try engine.start() } catch { NSLog("Red Pen: mic failed: \(error)") }

        task = recogniser?.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self else { return }
                if let result { self.take(result) }
                if result?.isFinal == true || error != nil { self.complete() }
            }
        }
    }

    private func take(_ result: SFSpeechRecognitionResult) {
        let heard = result.bestTranscription.formattedString
        var stretch = heard
        if !heardBefore.isEmpty, heard.hasPrefix(heardBefore) {
            stretch = String(heard.dropFirst(heardBefore.count)).trimmingCharacters(in: .whitespaces)
        }
        text = [said, stretch].filter { !$0.isEmpty }.joined(separator: " ")
        onUpdate?(text)
        // Metadata comes with the last result of each stretch of speech.
        if result.speechRecognitionMetadata != nil {
            said = text
            heardBefore = heard
        }
    }

    /// Stops the mic and waits briefly for the last words.
    func stop(_ done: @escaping (String) -> Void) {
        finished = done
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.complete() }
    }

    func cancel() {
        finished = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        task?.cancel()
    }

    private func complete() {
        guard let done = finished else { return }
        finished = nil
        task?.cancel()
        done(text)
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var shared: AppDelegate!

    private var statusItem: NSStatusItem!
    private var window: OverlayWindow?
    private var drawView: DrawView?
    private var bar: ListeningBar?
    private var previousApp: NSRunningApplication?
    private let listener = Listener()
    private var hotKeyRef: EventHotKeyRef?

    func applicationDidFinishLaunching(_ n: Notification) {
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let icon = NSImage(systemSymbolName: "pencil.and.scribble", accessibilityDescription: "Red Pen")
        icon?.isTemplate = true
        statusItem.button?.image = icon
        let menu = NSMenu()
        menu.addItem(withTitle: "Start drawing", action: #selector(toggle), keyEquivalent: "")
        menu.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        menu.addItem(withTitle: "Open screenshots folder", action: #selector(openFolder), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Red Pen", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.items.forEach { $0.target = $0.action == #selector(NSApplication.terminate(_:)) ? NSApp : self }
        statusItem.menu = menu

        registerHotKey()
        watchControlKey()
        askPermissions()
        NSLog("RedPen: started. accessibility=\(AXIsProcessTrusted()) input=\(CGPreflightListenEventAccess()) screen=\(CGPreflightScreenCaptureAccess())")
        listener.onUpdate = { [weak self] t in self?.bar?.show(t) }
        if !Prefs.defaults.bool(forKey: "seenSettings") {
            Prefs.defaults.set(true, forKey: "seenSettings")
            SettingsWindow.show()
        }
    }

    @objc func openSettings() { SettingsWindow.show() }

    /// Opening the app again (for example from Applications) shows the settings.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsWindow.show()
        return true
    }

    private func askPermissions() {
        SFSpeechRecognizer.requestAuthorization { _ in }
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        if !CGPreflightScreenCaptureAccess() { CGRequestScreenCaptureAccess() }
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }

    private func registerHotKey() {
        let id = EventHotKeyID(signature: OSType(0x5343_5242), id: 1)
        RegisterEventHotKey(UInt32(kVK_ANSI_D), UInt32(controlKey | optionKey), id,
                            GetApplicationEventTarget(), 0, &hotKeyRef)
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            DispatchQueue.main.async { AppDelegate.shared.toggle() }
            return noErr
        }, 1, &spec, nil, nil)
    }

    // Hold the trigger key to talk and draw, let go to send. A quick tap starts, a second tap sends.
    private var controlDownAt: Date?
    private var holdStart: DispatchWorkItem?
    private var heldSession = false

    private var eventTap: CFMachPort?

    /// Listens to every key press with an event tap (needs Input Monitoring).
    private func watchControlKey() {
        if !CGPreflightListenEventAccess() { CGRequestListenEventAccess() }
        let mask = (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.keyDown.rawValue)
        eventTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                     eventsOfInterest: CGEventMask(mask), callback: { _, type, event, _ in
            if let e = NSEvent(cgEvent: event) {
                DispatchQueue.main.async { AppDelegate.shared.handle(e) }
            } else if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                DispatchQueue.main.async { AppDelegate.shared.reenableTap() }
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: nil)
        guard let tap = eventTap else { NSLog("RedPen: event tap failed (Input Monitoring off?)"); return }
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        NSLog("RedPen: event tap on")
    }

    func reenableTap() { if let tap = eventTap { CGEvent.tapEnable(tap: tap, enable: true) } }

    func handle(_ e: NSEvent) {
        if e.type == .keyDown {
            // Trigger used with another key, such as ⌃C: not a tap or a hold.
            controlDownAt = nil
            holdStart?.cancel()
            holdStart = nil
            return
        }
        guard Int(e.keyCode) == Prefs.triggerKey else { return }

        if e.modifierFlags.contains(Prefs.triggerFlag) {
            controlDownAt = Date()
            guard window == nil else { return }
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.window == nil else { return }
                self.heldSession = true
                self.begin()
            }
            holdStart = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            return
        }

        holdStart?.cancel()
        holdStart = nil
        if heldSession {
            controlDownAt = nil
            finish()
            return
        }
        guard let downAt = controlDownAt, Date().timeIntervalSince(downAt) < 0.3 else { controlDownAt = nil; return }
        controlDownAt = nil
        if window == nil { begin() } else { finish() }
    }

    @objc func openFolder() { NSWorkspace.shared.open(outDir) }

    private var lastToggle = Date.distantPast

    @objc func toggle() {
        // Holding ⌃⌥D repeats the hotkey; ignore presses within 1 s.
        guard Date().timeIntervalSince(lastToggle) > 1 else { return }
        lastToggle = Date()
        if window == nil { begin() } else { finish() }
    }

    // MARK: Session

    private func begin() {
        previousApp = NSWorkspace.shared.frontmostApplication
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!

        let w = OverlayWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.level = .screenSaver
        w.ignoresMouseEvents = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        w.setFrame(screen.frame, display: false)

        let view = DrawView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.onFinish = { [weak self] in self?.finish() }
        view.onCancel = { [weak self] in self?.cancel() }
        w.contentView = view

        let width = min(760, screen.frame.width - 80)
        let listening = ListeningBar(width: width)
        listening.setFrameOrigin(NSPoint(x: (screen.frame.width - width) / 2, y: 48))
        view.addSubview(listening)

        window = w
        drawView = view
        bar = listening
        listening.held = heldSession

        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(view)
        listener.start()
    }

    private func cancel() {
        heldSession = false
        listener.cancel()
        teardown()
        previousApp?.activate()
    }

    private func finish() {
        guard let w = window, let view = drawView else { return }
        heldSession = false
        bar?.isHidden = true
        // No marks, no screenshot: only the words are sent.
        guard !view.strokes.isEmpty else { send(image: nil); return }
        composite(window: w, view: view) { [weak self] image in self?.send(image: image) }
    }

    private func send(image: NSBitmapImageRep?) {
        listener.stop { [weak self] spoken in
            guard let self else { return }
            self.teardown()
            let words = spoken.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = image.flatMap(self.save)
            guard !words.isEmpty || url != nil else { self.previousApp?.activate(); return }
            let target = self.pasteTarget()
            if let url, !Self.terminals.contains(target?.bundleIdentifier ?? "") {
                // Chat apps cannot open a file path, so they get the image itself, then the words.
                self.paste(image: url, then: words, into: target)
            } else {
                // Claude Code in a terminal reads the screenshot from its path.
                let note = url.map { "(Screenshot with my marks: \($0.path))" } ?? ""
                self.paste([words, note].filter { !$0.isEmpty }.joined(separator: " "), into: target)
            }
        }
    }

    private static let terminals: Set<String> = [
        "com.apple.Terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable",
    ]

    private func teardown() {
        window?.orderOut(nil)
        window = nil
        drawView = nil
        bar = nil
    }

    // MARK: Capture

    /// Captures the screen under the overlay, then draws the strokes on top at 1x.
    /// ScreenCaptureKit leaves out Red Pen's own windows, so the shot is the screen under the overlay.
    private func composite(window w: NSWindow, view: DrawView, done: @escaping (NSBitmapImageRep?) -> Void) {
        let frame = w.frame
        let scale = w.backingScaleFactor
        let primaryHeight = NSScreen.screens[0].frame.height
        let cgRect = CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        let finish: (CGImage?) -> Void = { shot in
            DispatchQueue.main.async { done(shot.flatMap { self.draw(shot: $0, size: frame.size, view: view) }) }
        }
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, _ in
            guard let content,
                  let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: cgRect.midX, y: cgRect.midY)) })
            else { finish(nil); return }
            let mine = content.applications.filter { $0.processID == ProcessInfo.processInfo.processIdentifier }
            let filter = SCContentFilter(display: display, excludingApplications: mine, exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.sourceRect = cgRect.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            config.width = Int(frame.width * scale)
            config.height = Int(frame.height * scale)
            config.showsCursor = false
            SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) { shot, _ in finish(shot) }
        }
    }

    private func draw(shot: CGImage, size: NSSize, view: DrawView) -> NSBitmapImageRep? {
        let frame = NSRect(origin: .zero, size: size)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(frame.width), pixelsHigh: Int(frame.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(cgImage: shot, size: frame.size).draw(in: NSRect(origin: .zero, size: frame.size))
        view.drawStrokes()
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private func save(_ rep: NSBitmapImageRep) -> URL? {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let url = outDir.appendingPathComponent("redpen-\(f.string(from: Date())).png")
        guard let data = rep.representation(using: .png, properties: [:]), (try? data.write(to: url)) != nil else { return nil }
        return url
    }

    // MARK: Paste

    /// Terminal (where Claude Code runs) by default, or the app that was in front when drawing started.
    private func pasteTarget() -> NSRunningApplication? {
        if Prefs.pasteInto == "terminal",
           let terminal = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Terminal").first {
            return terminal
        }
        return previousApp
    }

    private func paste(_ text: String, into target: NSRunningApplication?) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
        target?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            // Without Accessibility access the text stays on the clipboard for ⌘V.
            guard AXIsProcessTrusted() else { return }
            Self.press(kVK_ANSI_V, flags: .maskCommand)
            guard Prefs.autoSend else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { Self.press(kVK_Return) }
        }
    }

    /// Pastes the screenshot as an image (and as a file, for apps that take attachments), then the words.
    private func paste(image url: URL, then words: String, into target: NSRunningApplication?) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let image = NSImage(contentsOf: url) { pb.writeObjects([url as NSURL, image]) }
        target?.activate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            // Without Accessibility access the image stays on the clipboard for ⌘V.
            guard AXIsProcessTrusted() else { return }
            Self.press(kVK_ANSI_V, flags: .maskCommand)
            guard !words.isEmpty else {
                if Prefs.autoSend { DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { Self.press(kVK_Return) } }
                return
            }
            // Chat apps need a moment to take the image before the words go in.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { self.paste(words, into: nil) }
        }
    }

    private static func press(_ key: Int, flags: CGEventFlags = []) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(key), keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
AppDelegate.shared = delegate
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
