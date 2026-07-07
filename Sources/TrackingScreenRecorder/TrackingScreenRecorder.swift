import SwiftUI
import AppKit

@Observable
final class AppManager {
    static let shared = AppManager()

    var isRecording = false
    var onToggleRecording: (() -> Void)?
}

@main
struct TrackingScreenRecorderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var manager = AppManager.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
        } label: {
            if manager.isRecording {
                Label("TrackingScreenRecorder", systemImage: "record.circle.fill")
                    .foregroundStyle(.red)
            } else {
                Label("TrackingScreenRecorder", systemImage: "record.circle")
            }
        }

        Settings {
            SettingsView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = AppSettings.shared
    private let cursorTracker = CursorTracker()
    private let screenRecorder = ScreenRecorder()
    private let hotkeyManager = HotkeyManager()
    private var overlayPanel: RecordingOverlayPanel?
    private var scrollMonitor: Any?
    private let manager = AppManager.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        manager.onToggleRecording = { [weak self] in
            self?.toggleRecording()
        }

        hotkeyManager.onClick = { [weak self] point in
            guard let self else { return }
            switch self.settings.clickAnimation {
            case .circle:
                self.overlayPanel?.showZoomAnimation(at: point)
            case .bounce:
                self.overlayPanel?.showBounceAnimation()
                self.screenRecorder.triggerBounce()
            case .none:
                break
            }
        }

        hotkeyManager.onToggleRecording = { [weak self] _ in
            self?.toggleRecording()
        }

        if settings.hotkeyEnabled {
            hotkeyManager.start()
        }

        cursorTracker.smoothing = settings.smoothing
        cursorTracker.start()
        showOverlay()
        setupScrollMonitor()
    }

    func toggleRecording() {
        if manager.isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func playStartSound() {
        NSSound(named: "Glass")?.play()
    }

    private func playStopSound() {
        NSSound(named: "Ping")?.play()
    }

    private func startRecording() {
        guard !manager.isRecording else { return }

        manager.isRecording = true
        playStartSound()

        let outputDims = settings.outputResolution.dimensions(for: settings.aspectRatio)

        screenRecorder.cropRegionProvider = { [weak self] in
            guard let self else { return (CropRegion(rect: .zero), .zero) }
            let pos = self.cursorTracker.currentPosition()
            let screen = NSScreen.main?.frame.size ?? .zero
            let region = CropRegion.calculate(
                cursorPosition: pos,
                screenSize: screen,
                aspectRatio: self.settings.aspectRatio,
                zoomLevel: self.settings.zoomLevel,
                cursorOffset: self.settings.cursorOffset
            )
            let bs = self.screenRecorder.currentBounceScale
            if bs != 1.0 {
                let r = region.rect
                let scaled = CGRect(
                    x: r.origin.x + r.width * (1 - bs) / 2,
                    y: r.origin.y + r.height * (1 - bs) / 2,
                    width: r.width * bs,
                    height: r.height * bs
                )
                return (CropRegion(rect: scaled), pos)
            }
            return (region, pos)
        }

        Task {
            do {
                try await screenRecorder.startRecording(
                    cursorMode: settings.cursorMode,
                    saveDirectory: settings.saveDirectory,
                    outputWidth: outputDims.width,
                    outputHeight: outputDims.height
                )
            } catch {
                stopRecording()
                showError(error)
            }
        }
    }

    private func stopRecording() {
        guard manager.isRecording else { return }

        manager.isRecording = false
        playStopSound()

        Task {
            await screenRecorder.stopRecording()
        }
    }

    private func showOverlay() {
        let panel = RecordingOverlayPanel()

        if let screen = NSScreen.main {
            panel.update(for: screen)
        }

        overlayPanel = panel
        panel.orderFrontRegardless()

        startOverlayUpdates()
    }

    private func hideOverlay() {
        overlayPanel?.orderOut(nil)
        overlayPanel = nil
    }

    private func startOverlayUpdates() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            while true {
                let cursorPos = cursorTracker.position

                if settings.cursorMode == .drawn {
                    screenRecorder.updateCursorCache(at: cursorPos)
                }

                guard let screen = NSScreen.main else { break }
                let screenSize = screen.frame.size

                let region = CropRegion.calculate(
                    cursorPosition: cursorPos,
                    screenSize: screenSize,
                    aspectRatio: settings.aspectRatio,
                    zoomLevel: settings.zoomLevel,
                    cursorOffset: settings.cursorOffset
                )

                overlayPanel?.updateRegion(region)
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func setupScrollMonitor() {
        let handler: (NSEvent) -> Void = { [weak self] event in
            guard let self else { return }

            let hasFn = event.modifierFlags.contains(.function)
            guard hasFn else { return }

            let delta = event.scrollingDeltaY
            Task { @MainActor in
                self.settings.zoomLevel = max(0, min(1, self.settings.zoomLevel + delta * 0.005))
            }
        }

        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel, handler: handler)
    }

    private func removeScrollMonitor() {
        if let monitor = scrollMonitor {
            NSEvent.removeMonitor(monitor)
            scrollMonitor = nil
        }
    }

    private func showError(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Recording Error"
        alert.informativeText = error.localizedDescription
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

struct MenuBarView: View {
    @Environment(\.openSettings) private var openSettings
    private let manager = AppManager.shared

    var body: some View {
        Button(manager.isRecording ? "Stop Recording" : "Start Recording") {
            manager.onToggleRecording?()
        }
        .keyboardShortcut("r", modifiers: [.command, .shift])

        Divider()

        Button("Settings...") {
            openSettings()
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Text("Fn+Click to start/stop recording")
            .foregroundStyle(.secondary)
            .font(.caption)

        Divider()

        Button("Quit") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}
