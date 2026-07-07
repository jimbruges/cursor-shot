import AppKit

@Observable
@MainActor
final class HotkeyManager {
    private var globalMonitor: Any?

    var onClick: ((CGPoint) -> Void)?
    var onToggleRecording: ((CGPoint) -> Void)?

    func start() {
        guard globalMonitor == nil else { return }

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown]) { [weak self] event in
            guard let self else { return }

            let screen = NSScreen.screens.first
            let screenH = screen?.frame.height ?? 0
            let point = CGPoint(x: event.locationInWindow.x, y: screenH - event.locationInWindow.y)

            let hasFn = event.modifierFlags.contains(.function)

            Task { @MainActor in
                if hasFn {
                    self.onToggleRecording?(point)
                } else {
                    self.onClick?(point)
                }
            }
        }
    }

    func stop() {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
    }
}
