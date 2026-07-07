import AppKit

@Observable
@MainActor
final class CursorTracker {
    private(set) var position: CGPoint = .zero
    private var globalMonitor: Any?
    private var localMonitor: Any?

    private let lock = NSLock()
    private var atomicPos: CGPoint = .zero
    private var smoothedPos: CGPoint = .zero
    private var atomicSmoothing: CGFloat = 0

    var smoothing: CGFloat = 0 {
        didSet {
            lock.lock()
            atomicSmoothing = smoothing
            lock.unlock()
        }
    }

    var isActive: Bool { globalMonitor != nil }

    func start() {
        guard globalMonitor == nil else { return }

        let initial = Self.currentPosition()
        position = initial
        lock.lock()
        atomicPos = initial
        smoothedPos = initial
        lock.unlock()

        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.handleEvent(event.locationInWindow)
        }

        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            self?.handleEvent(event.locationInWindow)
            return event
        }
    }

    func stop() {
        if let monitor = globalMonitor {
            NSEvent.removeMonitor(monitor)
            globalMonitor = nil
        }
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    static func currentPosition() -> CGPoint {
        convert(NSEvent.mouseLocation)
    }

    func currentPosition() -> CGPoint {
        lock.lock()
        defer { lock.unlock() }
        return atomicPos
    }

    private func handleEvent(_ locationInWindow: NSPoint) {
        let target = Self.convert(locationInWindow)
        lock.lock()
        let alpha = max(0, min(1, atomicSmoothing))
        if alpha <= 0 {
            smoothedPos = target
        } else {
            smoothedPos = CGPoint(
                x: smoothedPos.x + (target.x - smoothedPos.x) * alpha,
                y: smoothedPos.y + (target.y - smoothedPos.y) * alpha
            )
        }
        let result = smoothedPos
        atomicPos = result
        lock.unlock()

        Task { @MainActor in
            self.position = result
        }
    }

    private static func convert(_ appKitPoint: NSPoint) -> CGPoint {
        guard let screen = NSScreen.screens.first else { return .zero }
        return CGPoint(x: appKitPoint.x, y: screen.frame.height - appKitPoint.y)
    }
}
