import SwiftUI
import Carbon.HIToolbox
import ServiceManagement

/// User choices, kept in UserDefaults.
enum Prefs {
    static let defaults = UserDefaults.standard

    static var triggerKey: Int { defaults.object(forKey: "triggerKey") as? Int ?? kVK_Control }
    static var penColour: NSColor { PenColour(rawValue: defaults.string(forKey: "penColour") ?? "")?.nsColor ?? PenColour.red.nsColor }
    static var penWidth: CGFloat { CGFloat(defaults.object(forKey: "penWidth") as? Double ?? 9) }
    static var autoSend: Bool { defaults.bool(forKey: "autoSend") }
    static var pasteInto: String { defaults.string(forKey: "pasteInto") ?? "terminal" }

    /// The modifier flag that the trigger key sets while it is down.
    static var triggerFlag: NSEvent.ModifierFlags {
        triggerKey == kVK_RightCommand ? .command : .control
    }
}

enum PenColour: String, CaseIterable, Identifiable {
    case red, yellow, blue, green
    var id: String { rawValue }
    var nsColor: NSColor {
        switch self {
        case .red: return NSColor(calibratedRed: 1, green: 0.1, blue: 0.1, alpha: 0.95)
        case .yellow: return NSColor(calibratedRed: 1, green: 0.82, blue: 0, alpha: 0.95)
        case .blue: return NSColor(calibratedRed: 0.1, green: 0.45, blue: 1, alpha: 0.95)
        case .green: return NSColor(calibratedRed: 0.1, green: 0.78, blue: 0.3, alpha: 0.95)
        }
    }
}

struct SettingsView: View {
    @AppStorage("triggerKey") private var triggerKey = kVK_Control
    @AppStorage("penColour") private var penColour = PenColour.red.rawValue
    @AppStorage("penWidth") private var penWidth = 9.0
    @AppStorage("autoSend") private var autoSend = false
    @AppStorage("pasteInto") private var pasteInto = "terminal"
    // @AppStorage, not @State: the Command Line Tools on macOS 27 ship without the SwiftUI macro plugin.
    @AppStorage("openAtLogin") private var openAtLogin = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Red Pen").font(.title2.weight(.semibold))
                    Text("Talk and draw on your screen. Red Pen pastes your words, and a screenshot if you drew on it, into Claude Code or any other app.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(20)

            Form {
                Section {
                    Picker("Start and send", selection: $triggerKey) {
                        Text("Left Control").tag(kVK_Control)
                        Text("Right Control").tag(kVK_RightControl)
                        Text("Right Command").tag(kVK_RightCommand)
                    }
                    LabeledContent("How") {
                        Text("Hold to talk and draw, let go to send. Or tap to start and tap to send.")
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Also") { Text("⌃⌥D").foregroundStyle(.secondary) }
                }

                Section("Pen") {
                    Picker("Colour", selection: $penColour) {
                        ForEach(PenColour.allCases) { c in
                            Text(c.rawValue.capitalized).tag(c.rawValue)
                        }
                    }
                    .pickerStyle(.segmented)
                    LabeledContent("Size") {
                        HStack {
                            Slider(value: $penWidth, in: 4...20)
                            Capsule()
                                .fill(Color(nsColor: PenColour(rawValue: penColour)?.nsColor ?? .red))
                                .frame(width: 40, height: penWidth)
                                .frame(width: 44, height: 22)
                        }
                    }
                }

                Section {
                    Picker("Paste into", selection: $pasteInto) {
                        Text("Terminal").tag("terminal")
                        Text("The app you were using").tag("front")
                    }
                    .help("Terminal sends every note to your Claude Code window, even when you draw on another app.")
                    Toggle("Send straight away", isOn: $autoSend)
                        .help("Red Pen presses Return after it pastes. Turn off to add to the message first.")
                    Toggle("Open at login", isOn: $openAtLogin)
                        .onAppear { openAtLogin = SMAppService.mainApp.status == .enabled }
                        .onChange(of: openAtLogin) { _, on in
                            do {
                                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            } catch {
                                openAtLogin = SMAppService.mainApp.status == .enabled
                            }
                        }
                }

                Section {
                    LabeledContent("Screenshots") {
                        Button("Open folder") { NSWorkspace.shared.open(outDir) }
                    }
                    LabeledContent("While drawing") {
                        Text("⌘Z removes the last mark. Esc cancels.").foregroundStyle(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
        }
        .frame(width: 460)
        .fixedSize()
    }
}

final class SettingsWindow {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView()))
            w.title = "Red Pen"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
