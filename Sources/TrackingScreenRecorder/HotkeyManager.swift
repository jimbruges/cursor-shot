import AppKit

@Observable
@MainActor
final class HotkeyManager {
    private var globalMonitor: Any?
    private var rightClickTap: CFMachPort?
    private var rightClickTapSource: CFRunLoopSource?

    var onClick: ((CGPoint) -> Void)?
    var onToggleRecording: ((CGPoint) -> Void)?
    var onToggleFollowing: ((CGPoint) -> Void)?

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

        startRightClickTap()
    }

    func stop() {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        stopRightClickTap()
    }

    // MARK: - CGEvent Tap for Fn+Right Click

    private func startRightClickTap() {
        let mask = (1 << CGEventType.rightMouseDown.rawValue)
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: CGEventMask(mask),
            callback: { _, _, event, userInfo -> Unmanaged<CGEvent>? in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let manager = Unmanaged<HotkeyManager>.fromOpaque(userInfo).takeUnretainedValue()
                return manager.handleRightClickTap(event)
            },
            userInfo: selfPtr
        ) else {
            return
        }

        rightClickTap = tap
        rightClickTapSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetCurrent(), rightClickTapSource, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopRightClickTap() {
        if let tap = rightClickTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = rightClickTapSource {
            CFRunLoopRemoveSource(CFRunLoopGetCurrent(), source, .commonModes)
        }
        rightClickTap = nil
        rightClickTapSource = nil
    }

    private func handleRightClickTap(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let flags = CGEventFlags(rawValue: event.flags.rawValue)
        let hasFn = flags.contains(.maskSecondaryFn)

        if hasFn {
            let point = CGPoint(x: event.location.x, y: event.location.y)
            Task { @MainActor [weak self] in
                self?.onToggleFollowing?(point)
            }
            return nil
        }

        return Unmanaged.passUnretained(event)
    }
}
