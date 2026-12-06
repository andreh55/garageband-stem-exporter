import SwiftUI
import AppKit
import ApplicationServices
import Carbon

// MARK: - Carbon Global Hotkey Manager (Works from any app without Input Monitoring)

private var globalCancelHandler: (() -> Void)?

private let carbonHotKeyCallback: EventHandlerUPP = { _, _, _ in
    DispatchQueue.main.async {
        globalCancelHandler?()
    }
    return noErr
}

final class GlobalHotKeyManager {
    private var eventHandlerRef: EventHandlerRef?
    private var hotKeyRef1: EventHotKeyRef?
    private var hotKeyRef2: EventHotKeyRef?

    init(onTrigger: @escaping () -> Void) {
        globalCancelHandler = onTrigger

        var eventType = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        InstallEventHandler(
            GetApplicationEventTarget(),
            carbonHotKeyCallback,
            1,
            &eventType,
            nil,
            &eventHandlerRef
        )

        // Shortcut 1: Control + Option + Command + .
        let id1 = EventHotKeyID(signature: OSType(0x5354454D), id: 1)
        RegisterEventHotKey(
            UInt32(kVK_ANSI_Period),
            UInt32(controlKey | optionKey | cmdKey),
            id1,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef1
        )

        // Shortcut 2: Control + Option + Esc
        let id2 = EventHotKeyID(signature: OSType(0x5354454D), id: 2)
        RegisterEventHotKey(
            UInt32(kVK_Escape),
            UInt32(controlKey | optionKey),
            id2,
            GetApplicationEventTarget(),
            0,
            &hotKeyRef2
        )
    }

    deinit {
        if let ref = hotKeyRef1 { UnregisterEventHotKey(ref) }
        if let ref = hotKeyRef2 { UnregisterEventHotKey(ref) }
        if let handler = eventHandlerRef { RemoveEventHandler(handler) }
        globalCancelHandler = nil
    }
}

// MARK: - App Entry

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct StemStudioApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var vm = ExporterViewModel()

    var body: some Scene {
        WindowGroup {
            ContentView(vm: vm)
                .frame(width: 430)
                .fixedSize()
        }
        .windowResizability(.contentSize)
    }
}

// MARK: - Palette

enum StudioPalette {
    static let bgTop = Color(red: 0.99, green: 0.95, blue: 0.97)
    static let bgBottom = Color(red: 0.93, green: 0.91, blue: 0.98)
    static let cardFill = Color.white.opacity(0.76)
    static let cardBorder = Color(red: 0.80, green: 0.72, blue: 0.88).opacity(0.55)
    static let ink = Color(red: 0.17, green: 0.14, blue: 0.23)
    static let muted = Color(red: 0.45, green: 0.40, blue: 0.54)
    static let accentRose = Color(red: 0.74, green: 0.37, blue: 0.56)
    static let accentLavender = Color(red: 0.51, green: 0.38, blue: 0.72)
    static let dangerRose = Color(red: 0.78, green: 0.26, blue: 0.36)
    static let badgeFill = Color(red: 0.92, green: 0.86, blue: 0.96)
}

// MARK: - ViewModel

@MainActor
final class ExporterViewModel: ObservableObject {
    @Published var destURL: URL?
    @Published var trackCount: Int = 8
    @Published var splitDrums: Bool = true
    @Published var isExporting: Bool = false
    @Published var isCancelling: Bool = false
    @Published var isDetecting: Bool = false
    @Published var isRecovering: Bool = false
    @Published var hasAccessibility: Bool = AXIsProcessTrusted()

    @Published var completedSteps: Int = 0
    @Published var totalSteps: Int = 1
    @Published var statusText: String = "Ready"
    @Published var errorMessage: String?
    @Published var lastFinishedSummary: String?

    private var activeProcess: Process?
    private var hotKeyManager: GlobalHotKeyManager?
    private var localKeyMonitor: Any?
    private let cancelFilePath = "/tmp/stem_studio_cancel.flag"
    private let recoveryFilePath = "/tmp/stem_studio_recovery.txt"

    init() {
        setupShortcutMonitors()
    }

    var progressFraction: Double {
        guard totalSteps > 0 else { return 0 }
        return min(max(Double(completedSteps) / Double(totalSteps), 0), 1)
    }

    var isBusy: Bool {
        isExporting || isDetecting || isRecovering
    }

    func refreshPermissions() {
        hasAccessibility = AXIsProcessTrusted()
    }

    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Select Output Folder"
        panel.prompt = "Select"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            destURL = url
            errorMessage = nil
        }
    }

    func openOutputFolder() {
        guard let url = destURL else { return }
        NSWorkspace.shared.open(url)
    }

    func detectTracks() {
        refreshPermissions()
        guard hasAccessibility else {
            errorMessage = "Enable Accessibility access for Stem Studio in System Settings first."
            return
        }
        guard let scriptPath = bundledScriptPath() else {
            errorMessage = "stem_exporter.applescript is missing from the app bundle."
            return
        }

        isDetecting = true
        errorMessage = nil
        statusText = "Scanning GarageBand..."

        runOsaScript(scriptPath: scriptPath, env: ["STEM_CLI_MODE": "detect"]) { [weak self] line in
            guard let self else { return }
            if line.hasPrefix("DETECTED|"),
               let count = Int(line.replacingOccurrences(of: "DETECTED|", with: "").trimmingCharacters(in: .whitespacesAndNewlines)),
               count > 0 {
                self.trackCount = count
                self.statusText = "Detected \(count) tracks"
            } else if line.hasPrefix("ERROR|") {
                self.errorMessage = line.replacingOccurrences(of: "ERROR|", with: "")
                self.statusText = "Ready"
            }
        } onExit: { [weak self] _ in
            self?.isDetecting = false
        }
    }

    func runRecoveryMode() {
        refreshPermissions()
        guard hasAccessibility else {
            errorMessage = "Enable Accessibility access for Stem Studio in System Settings first."
            return
        }
        guard let scriptPath = bundledScriptPath() else {
            errorMessage = "stem_exporter.applescript is missing from the app bundle."
            return
        }

        isRecovering = true
        errorMessage = nil
        statusText = "Running Recovery Mode..."

        let env: [String: String] = [
            "STEM_CLI_MODE": "recover",
            "STEM_RECOVERY_FILE": recoveryFilePath
        ]

        runOsaScript(scriptPath: scriptPath, env: env) { [weak self] line in
            guard let self else { return }
            if line.hasPrefix("RECOVERED|") {
                self.statusText = "Recovered"
                self.lastFinishedSummary = line.replacingOccurrences(of: "RECOVERED|", with: "")
            } else if line.hasPrefix("ERROR|") {
                self.errorMessage = line.replacingOccurrences(of: "ERROR|", with: "")
            }
        } onExit: { [weak self] _ in
            guard let self else { return }
            self.isRecovering = false
            NSApplication.shared.activate(ignoringOtherApps: true)
        }
    }

    func startExport() {
        refreshPermissions()
        guard hasAccessibility else {
            errorMessage = "Enable Accessibility access for Stem Studio in System Settings first."
            return
        }
        guard let folder = destURL else {
            errorMessage = "Select an output folder first."
            return
        }
        guard let scriptPath = bundledScriptPath() else {
            errorMessage = "stem_exporter.applescript is missing from the app bundle."
            return
        }

        try? FileManager.default.removeItem(atPath: cancelFilePath)
        errorMessage = nil
        lastFinishedSummary = nil
        isExporting = true
        isCancelling = false
        completedSteps = 0
        totalSteps = trackCount
        statusText = "Starting export..."

        let env: [String: String] = [
            "STEM_CLI_MODE": "export",
            "STEM_DEST_PATH": folder.path,
            "STEM_TRACK_COUNT": "\(trackCount)",
            "STEM_SPLIT_DRUMS": splitDrums ? "1" : "0",
            "STEM_CANCEL_FILE": cancelFilePath,
            "STEM_RECOVERY_FILE": recoveryFilePath
        ]

        runOsaScript(scriptPath: scriptPath, env: env) { [weak self] line in
            guard let self else { return }
            if line.hasPrefix("PROGRESS|") {
                let parts = line.split(separator: "|", maxSplits: 3, omittingEmptySubsequences: false)
                if parts.count >= 4 {
                    self.completedSteps = Int(parts[1]) ?? self.completedSteps
                    self.totalSteps = max(Int(parts[2]) ?? self.totalSteps, 1)
                    self.statusText = String(parts[3])
                }
            } else if line.hasPrefix("DONE|") {
                let parts = line.split(separator: "|", omittingEmptySubsequences: false)
                let stems = parts.count > 1 ? String(parts[1]) : "?"
                let secs = parts.count > 2 ? String(parts[2]) : "?"
                self.completedSteps = self.totalSteps
                self.statusText = "Export complete"
                self.lastFinishedSummary = "Saved \(stems) aligned WAV stem(s) in \(secs)s"
                NSApplication.shared.activate(ignoringOtherApps: true)
            } else if line.hasPrefix("CANCELLED|") {
                let stems = line.replacingOccurrences(of: "CANCELLED|", with: "")
                self.statusText = "Cancelled & reverted"
                self.lastFinishedSummary = "Reverted GarageBand state (\(stems) stem(s) saved before cancel)"
                NSApplication.shared.activate(ignoringOtherApps: true)
            } else if line.hasPrefix("ERROR|") {
                self.errorMessage = line.replacingOccurrences(of: "ERROR|", with: "")
                self.statusText = "Stopped & reverted"
                NSApplication.shared.activate(ignoringOtherApps: true)
            }
        } onExit: { [weak self] _ in
            guard let self else { return }
            self.isExporting = false
            self.isCancelling = false
            self.activeProcess = nil
            try? FileManager.default.removeItem(atPath: self.cancelFilePath)
        }
    }

    func requestCancel() {
        guard isExporting else { return }
        if !isCancelling {
            // First press: graceful cancel + full state revert
            isCancelling = true
            statusText = "Cancelling and reverting GarageBand state..."
            FileManager.default.createFile(atPath: cancelFilePath, contents: nil)
        } else {
            // Second press: force-terminate process, then immediately run Recovery Mode
            activeProcess?.terminate()
            activeProcess = nil
            isExporting = false
            isCancelling = false
            try? FileManager.default.removeItem(atPath: cancelFilePath)
            runRecoveryMode()
        }
    }

    private func setupShortcutMonitors() {
        hotKeyManager = GlobalHotKeyManager { [weak self] in
            Task { @MainActor in
                self?.requestCancel()
            }
        }

        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let isCmdDot = (event.keyCode == 47 && flags.contains(.command))
            let isEsc = (event.keyCode == 53)
            if isCmdDot || isEsc {
                Task { @MainActor in
                    if self?.isExporting == true {
                        self?.requestCancel()
                    }
                }
                return nil
            }
            return event
        }
    }

    private func bundledScriptPath() -> String? {
        if let res = Bundle.main.path(forResource: "stem_exporter", ofType: "applescript") {
            return res
        }
        let localFallback = FileManager.default.currentDirectoryPath + "/stem_exporter.applescript"
        return FileManager.default.fileExists(atPath: localFallback) ? localFallback : nil
    }

    private func runOsaScript(
        scriptPath: String,
        env: [String: String],
        onLine: @escaping @MainActor (String) -> Void,
        onExit: @escaping @MainActor (Int32) -> Void
    ) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        proc.arguments = [scriptPath]

        var mergedEnv = ProcessInfo.processInfo.environment
        for (k, v) in env { mergedEnv[k] = v }
        proc.environment = mergedEnv

        let errPipe = Pipe()
        proc.standardError = errPipe
        proc.standardOutput = Pipe()

        let readQueue = DispatchQueue(label: "stemstudio.stderr")
        var lineBuffer = ""

        errPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty, let chunk = String(data: data, encoding: .utf8) else { return }
            readQueue.async {
                lineBuffer += chunk
                while let range = lineBuffer.range(of: "\n") {
                    let line = String(lineBuffer[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                    lineBuffer = String(lineBuffer[range.upperBound...])
                    if !line.isEmpty {
                        Task { @MainActor in onLine(line) }
                    }
                }
            }
        }

        proc.terminationHandler = { finished in
            errPipe.fileHandleForReading.readabilityHandler = nil
            Task { @MainActor in
                onExit(finished.terminationStatus)
            }
        }

        activeProcess = proc
        do {
            try proc.run()
        } catch {
            errorMessage = "Could not launch osascript: \(error.localizedDescription)"
            isExporting = false
            isDetecting = false
            isRecovering = false
        }
    }
}

// MARK: - Views

struct ContentView: View {
    @ObservedObject var vm: ExporterViewModel

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [StudioPalette.bgTop, StudioPalette.bgBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 14) {
                headerView

                if !vm.hasAccessibility {
                    permissionBanner
                }

                destinationCard
                settingsCard
                checklistStrip
                statusCard
                footerButtons
            }
            .padding(18)
        }
        .foregroundColor(StudioPalette.ink)
        .onAppear { vm.refreshPermissions() }
    }

    private var headerView: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [StudioPalette.accentRose, StudioPalette.accentLavender],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 40, height: 40)

                Image(systemName: "waveform")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Stem Studio")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Text("GarageBand Aligned WAV Exporter")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(StudioPalette.muted)
            }

            Spacer()

            Text("WAV")
                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                .foregroundColor(StudioPalette.accentLavender)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(StudioPalette.badgeFill)
                .clipShape(Capsule())
        }
    }

    private var permissionBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield")
                .foregroundColor(StudioPalette.accentRose)
            Text("Accessibility permission required")
                .font(.system(size: 12, weight: .medium))
            Spacer()
            Button("Settings") { vm.openAccessibilitySettings() }
                .buttonStyle(.bordered)
                .controlSize(.small)
        }
        .padding(10)
        .background(StudioPalette.accentRose.opacity(0.10))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(StudioPalette.accentRose.opacity(0.35), lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var destinationCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("OUTPUT FOLDER")
                .font(.system(size: 10, weight: .bold))
                .tracking(0.8)
                .foregroundColor(StudioPalette.muted)

            HStack(spacing: 10) {
                Image(systemName: "folder.fill")
                    .foregroundColor(StudioPalette.accentRose)

                Text(vm.destURL?.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") ?? "No folder selected")
                    .font(.system(size: 12, design: .monospaced))
                    .foregroundColor(vm.destURL == nil ? StudioPalette.muted : StudioPalette.ink)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Spacer()

                Button("Choose…") { vm.chooseFolder() }
                    .disabled(vm.isBusy)
                    .controlSize(.small)
            }
        }
        .padding(12)
        .background(StudioPalette.cardFill)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(StudioPalette.cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var settingsCard: some View {
        VStack(spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Tracks to Export")
                        .font(.system(size: 13, weight: .medium))
                    Text("Top-down from Track 1")
                        .font(.system(size: 11))
                        .foregroundColor(StudioPalette.muted)
                }

                Spacer()

                Button(vm.isDetecting ? "Scanning…" : "Detect") {
                    vm.detectTracks()
                }
                .disabled(vm.isBusy)
                .controlSize(.small)

                Stepper(value: $vm.trackCount, in: 1...64) {
                    Text("\(vm.trackCount)")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .frame(minWidth: 22, alignment: .trailing)
                }
                .disabled(vm.isBusy)
            }

            Divider().opacity(0.45)

            Toggle(isOn: $vm.splitDrums) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Isolate Drum Kit Pieces")
                        .font(.system(size: 13, weight: .medium))
                    Text("Auto-splits Kick, Snare, Toms, Hi-Hat & Cymbals")
                        .font(.system(size: 11))
                        .foregroundColor(StudioPalette.muted)
                }
            }
            .toggleStyle(.switch)
            .tint(StudioPalette.accentRose)
            .disabled(vm.isBusy)
        }
        .padding(12)
        .background(StudioPalette.cardFill)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(StudioPalette.cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var checklistStrip: some View {
        HStack(spacing: 12) {
            checkPill("Track 1 selected")
            checkPill("Cycle bar (C) on")
            checkPill("Library (Y) closed")
        }
        .frame(maxWidth: .infinity)
    }

    private func checkPill(_ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 10))
                .foregroundColor(StudioPalette.accentLavender)
            Text(text)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundColor(StudioPalette.muted)
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(vm.statusText)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer()
                if vm.isExporting {
                    Text("\(vm.completedSteps)/\(vm.totalSteps)")
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundColor(StudioPalette.accentLavender)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(StudioPalette.badgeFill.opacity(0.85))
                        .frame(height: 6)
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [StudioPalette.accentRose, StudioPalette.accentLavender],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geo.size.width * vm.progressFraction), height: 6)
                        .animation(.easeInOut(duration: 0.25), value: vm.progressFraction)
                }
            }
            .frame(height: 6)

            if let err = vm.errorMessage {
                Text(err)
                    .font(.system(size: 11))
                    .foregroundColor(StudioPalette.dangerRose)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let summary = vm.lastFinishedSummary {
                Text(summary)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(StudioPalette.accentLavender)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text("Global cancel: ⌃⌥⌘. or ⌃⌥Esc (press twice to force-stop & recover).")
                    .font(.system(size: 10.5))
                    .foregroundColor(StudioPalette.muted)
            }
        }
        .padding(12)
        .background(StudioPalette.cardFill)
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(StudioPalette.cardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var footerButtons: some View {
        HStack(spacing: 10) {
            if vm.isExporting {
                Button {
                    vm.requestCancel()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: vm.isCancelling ? "xmark.octagon.fill" : "stop.circle.fill")
                        Text(vm.isCancelling ? "Force Stop & Recover" : "Cancel Export")
                        Text("⌃⌥Esc")
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.white.opacity(0.22))
                            .clipShape(Capsule())
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(StudioPalette.dangerRose)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    vm.runRecoveryMode()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.counterclockwise")
                        Text(vm.isRecovering ? "Recovering…" : "Recover")
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(StudioPalette.ink)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(StudioPalette.cardFill)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(StudioPalette.cardBorder, lineWidth: 1)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(vm.isBusy)

                if vm.lastFinishedSummary != nil && vm.destURL != nil {
                    Button {
                        vm.openOutputFolder()
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(StudioPalette.ink)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(StudioPalette.cardFill)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .stroke(StudioPalette.cardBorder, lineWidth: 1)
                            )
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help("Open Output Folder")
                }

                Button {
                    vm.startExport()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("Export Stems")
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        LinearGradient(
                            colors: [StudioPalette.accentRose, StudioPalette.accentLavender],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .opacity(vm.destURL == nil ? 0.45 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(vm.destURL == nil || vm.isBusy)
            }
        }
    }
}