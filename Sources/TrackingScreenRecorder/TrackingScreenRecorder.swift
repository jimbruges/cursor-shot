import SwiftUI
import AppKit

@Observable
final class AppManager {
    static let shared = AppManager()

    var isRecording = false
    var isFollowing = true
    var onToggleRecording: (() -> Void)?
    var onToggleFollowing: (() -> Void)?
}

let buildVersion = "16"

@main
struct CursorShotApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var manager = AppManager.shared

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
        } label: {
            if manager.isRecording {
                Label("CursorShot", systemImage: "record.circle.fill")
                    .foregroundStyle(.red)
            } else {
                Label("CursorShot", systemImage: "record.circle")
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
    private var frozenCursorPos: CGPoint = .zero
    private var transitionFromPos: CGPoint = .zero
    private var transitionToPos: CGPoint = .zero
    private var transitionStartTime: CFTimeInterval = 0
    private var isTransitioning: Bool = false

    private static let transparentCursor: NSCursor = {
        let img = NSImage(size: NSSize(width: 1, height: 1))
        return NSCursor(image: img, hotSpot: .zero)
    }()

    private func applyCursorVisibility() {
        let shouldHide = settings.cursorMode == .drawn || settings.cursorMode == .none
        if shouldHide {
            Self.transparentCursor.set()
        } else {
            NSCursor.arrow.set()
        }
    }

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

        manager.onToggleFollowing = { [weak self] in
            self?.toggleFollowing()
        }

        hotkeyManager.onToggleFollowing = { [weak self] _ in
            self?.toggleFollowing()
        }

        if settings.hotkeyEnabled {
            hotkeyManager.start()
        }

        cursorTracker.smoothing = settings.smoothing
        cursorTracker.start()
        applyCursorVisibility()
        showOverlay()
        setupScrollMonitor()
    }

    func applicationWillTerminate(_ notification: Notification) {
    }

    func toggleRecording() {
        if manager.isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    func toggleFollowing() {
        if manager.isFollowing {
            frozenCursorPos = effectiveCursorPos()
            manager.isFollowing = false
            overlayPanel?.setFrozen(true)
            isTransitioning = false
        } else {
            let currentPos = cursorTracker.position
            let speed = settings.transitionSpeed
            if speed > 0.01 {
                transitionFromPos = effectiveCursorPos()
                transitionToPos = currentPos
                transitionStartTime = CACurrentMediaTime()
                isTransitioning = true
            } else {
                isTransitioning = false
            }
            manager.isFollowing = true
            overlayPanel?.setFrozen(false)
        }
    }

    private func effectiveCursorPos() -> CGPoint {
        if isTransitioning {
            let speed = settings.transitionSpeed
            let duration = speed * 0.4
            let elapsed = CACurrentMediaTime() - transitionStartTime
            let t = min(elapsed / max(duration, 0.001), 1.0)
            let eased = 1 - pow(1 - t, 3)
            let pos = CGPoint(
                x: transitionFromPos.x + (transitionToPos.x - transitionFromPos.x) * eased,
                y: transitionFromPos.y + (transitionToPos.y - transitionFromPos.y) * eased
            )
            if t >= 1.0 {
                isTransitioning = false
            }
            return pos
        }
        return manager.isFollowing ? cursorTracker.position : frozenCursorPos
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
        overlayPanel?.setRecording(true)

        let outputDims = settings.outputResolution.dimensions(for: settings.aspectRatio)

        screenRecorder.cropRegionProvider = { [weak self] in
            guard let self else { return (CropRegion(rect: .zero), .zero) }
            let pos = self.effectiveCursorPos()
            let actualPos = self.cursorTracker.position
            let screen = NSScreen.main?.frame.size ?? .zero
            let region = CropRegion.calculate(
                cursorPosition: pos,
                screenSize: screen,
                aspectRatio: self.settings.aspectRatio,
                zoomLevel: self.settings.zoomLevel,
                cursorOffset: self.settings.cursorOffset,
                zoomBehavior: self.settings.zoomBehavior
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
                return (CropRegion(rect: scaled), actualPos)
            }
            return (region, actualPos)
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
        overlayPanel?.setRecording(false)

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
            var lastCursorMode: CursorMode?
            while true {
                let cursorPos = effectiveCursorPos()

                if settings.cursorMode != .none {
                    screenRecorder.updateCursorCache(at: cursorTracker.position)
                }

                if settings.cursorMode != lastCursorMode {
                    applyCursorVisibility()
                    lastCursorMode = settings.cursorMode
                }

                guard let screen = NSScreen.main else { break }
                let screenSize = screen.frame.size

                let region = CropRegion.calculate(
                    cursorPosition: cursorPos,
                    screenSize: screenSize,
                    aspectRatio: settings.aspectRatio,
                    zoomLevel: settings.zoomLevel,
                    cursorOffset: settings.cursorOffset,
                    zoomBehavior: settings.zoomBehavior
                )

                overlayPanel?.updateRegion(region)
                overlayPanel?.updateCursorPosition(cursorTracker.position)
                overlayPanel?.updateCursorMode(settings.cursorMode)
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

        Button(manager.isFollowing ? "Freeze Position" : "Resume Following") {
            manager.onToggleFollowing?()
        }

        Divider()

        Button("Settings...") {
            NSApp.activate(ignoringOtherApps: true)
            openSettings()
        }
        .keyboardShortcut(",", modifiers: .command)

        Divider()

        Text("CursorShot \(buildVersion)")
            .font(.caption)
            .foregroundStyle(.secondary)

        Text("Fn+Click to start/stop recording")
            .foregroundStyle(.secondary)
            .font(.caption)

        Text("Fn+Right Click to freeze/resume position")
            .foregroundStyle(.secondary)
            .font(.caption)

        Divider()

        Button("Quit") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}
