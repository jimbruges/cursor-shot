import AppKit
import SwiftUI

final class RecordingOverlayPanel: NSPanel {
    let cropModel = CropRegionModel()
    private var zoomIndicator: ZoomIndicator?

    init() {
        super.init(
            contentRect: NSScreen.main?.frame ?? .zero,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .floating
        isFloatingPanel = true
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        sharingType = .none
        titlebarAppearsTransparent = true
        titleVisibility = .hidden

        contentView = NSHostingView(rootView: OverlayView(cropModel: cropModel))
    }

    func update(for screen: NSScreen) {
        setFrame(screen.frame, display: true)
    }

    func updateRegion(_ region: CropRegion) {
        cropModel.region = region
    }

    func setRecording(_ recording: Bool) {
        cropModel.isRecording = recording
    }

    func setFrozen(_ frozen: Bool) {
        cropModel.isFrozen = frozen
    }

    func updateCursorPosition(_ position: CGPoint) {
        cropModel.cursorPosition = position
    }

    func updateCursorMode(_ mode: CursorMode) {
        cropModel.cursorMode = mode
        DispatchQueue.main.async { self.resetCursorRects() }
    }

    func showZoomAnimation(at point: CGPoint) {
        zoomIndicator?.dismiss()
        zoomIndicator = ZoomIndicator(screenFrame: frame)
        zoomIndicator?.show(at: point)
    }

    func showBounceAnimation() {
        withAnimation(.easeOut(duration: 0.125)) {
            cropModel.bounceScale = 1.07
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.125) { [weak self] in
            withAnimation(.easeIn(duration: 0.125)) {
                self?.cropModel.bounceScale = 1.0
            }
        }
    }
}

struct OverlayView: View {
    let cropModel: CropRegionModel

    private var borderColor: Color {
        if cropModel.isRecording {
            return Color(red: 1.0, green: 0.4, blue: 0.4)
        } else if cropModel.isFrozen {
            return Color(red: 0.5, green: 0.7, blue: 1.0)
        } else {
            return .white
        }
    }

    private var borderOpacity: Double {
        if cropModel.isRecording {
            return 0.7
        } else if cropModel.isFrozen {
            return 0.5
        } else {
            return 0.6
        }
    }

    private var fillOpacity: Double {
        cropModel.isFrozen ? 0.08 : 0.15
    }

    var body: some View {
        GeometryReader { geometry in
            let region = cropModel.region

            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial.opacity(fillOpacity))
                    .frame(
                        width: region.rect.width,
                        height: region.rect.height
                    )
                    .position(
                        x: region.rect.midX,
                        y: region.rect.midY
                    )

                Rectangle()
                    .stroke(borderColor.opacity(borderOpacity), lineWidth: 2)
                    .frame(
                        width: region.rect.width,
                        height: region.rect.height
                    )
                    .position(
                        x: region.rect.midX,
                        y: region.rect.midY
                    )
            }
            .scaleEffect(cropModel.bounceScale, anchor: .init(
                x: region.rect.midX / geometry.size.width,
                y: region.rect.midY / geometry.size.height
            ))
        }
        .ignoresSafeArea()
    }
}

@Observable
@MainActor
final class CropRegionModel {
    var region: CropRegion = CropRegion(rect: .zero)
    var bounceScale: CGFloat = 1.0
    var isRecording: Bool = false
    var isFrozen: Bool = false
    var cursorPosition: CGPoint = .zero
    var cursorMode: CursorMode = .drawn
}

// MARK: - Cursor Overlay

struct CursorOverlayView: View {
    let position: CGPoint
    let cursorMode: CursorMode

    var body: some View {
        if cursorMode == .system {
            SystemCursorShape()
                .position(x: position.x, y: position.y)
        } else if cursorMode == .drawn {
            DrawnCursorShape()
                .position(x: position.x, y: position.y)
        }
    }
}

struct SystemCursorShape: View {
    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 0, y: 0))
            path.addLine(to: CGPoint(x: 0, y: 18))
            path.addLine(to: CGPoint(x: 4.5, y: 14))
            path.addLine(to: CGPoint(x: 9, y: 21))
            path.addLine(to: CGPoint(x: 12, y: 19.5))
            path.addLine(to: CGPoint(x: 7.5, y: 12.5))
            path.addLine(to: CGPoint(x: 13, y: 12.5))
            path.closeSubpath()
        }
        .fill(Color.white)
        .overlay(
            Path { path in
                path.move(to: CGPoint(x: 0, y: 0))
                path.addLine(to: CGPoint(x: 0, y: 18))
                path.addLine(to: CGPoint(x: 4.5, y: 14))
                path.addLine(to: CGPoint(x: 9, y: 21))
                path.addLine(to: CGPoint(x: 12, y: 19.5))
                path.addLine(to: CGPoint(x: 7.5, y: 12.5))
                path.addLine(to: CGPoint(x: 13, y: 12.5))
                path.closeSubpath()
            }
            .stroke(Color.black, lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.3), radius: 1)
    }
}

struct DrawnCursorShape: View {
    var body: some View {
        ZStack {
            Path { path in
                path.move(to: CGPoint(x: 10, y: 0))
                path.addLine(to: CGPoint(x: 10, y: 7))
                path.move(to: CGPoint(x: 10, y: 13))
                path.addLine(to: CGPoint(x: 10, y: 20))
                path.move(to: CGPoint(x: 0, y: 10))
                path.addLine(to: CGPoint(x: 7, y: 10))
                path.move(to: CGPoint(x: 13, y: 10))
                path.addLine(to: CGPoint(x: 20, y: 10))
            }
            .stroke(Color.white, lineWidth: 2)
            .overlay(
                Path { path in
                    path.move(to: CGPoint(x: 10, y: 0))
                    path.addLine(to: CGPoint(x: 10, y: 7))
                    path.move(to: CGPoint(x: 10, y: 13))
                    path.addLine(to: CGPoint(x: 10, y: 20))
                    path.move(to: CGPoint(x: 0, y: 10))
                    path.addLine(to: CGPoint(x: 7, y: 10))
                    path.move(to: CGPoint(x: 13, y: 10))
                    path.addLine(to: CGPoint(x: 20, y: 10))
                }
                .stroke(Color.black, lineWidth: 1)
            )

            Circle()
                .fill(Color.white)
                .frame(width: 4, height: 4)
                .overlay(
                    Circle()
                        .stroke(Color.black, lineWidth: 1)
                )
        }
        .shadow(color: .black.opacity(0.3), radius: 1)
    }
}

// MARK: - Zoom Animation

private final class ZoomIndicator {
    private var panel: NSPanel?
    private var timer: Timer?

    init(screenFrame: CGRect) {
        let p = NSPanel(
            contentRect: screenFrame,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .statusBar + 1
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        p.sharingType = .none
        self.panel = p
    }

    func show(at point: CGPoint) {
        guard let panel else { return }
        guard let screen = NSScreen.main else { return }

        let host = NSHostingView(rootView: ZoomAnimationView(center: point))
        panel.contentView = host
        panel.setFrame(screen.frame, display: true)
        panel.orderFrontRegardless()

        timer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] _ in
            self?.dismiss()
        }
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

private struct ZoomAnimationView: View {
    let center: CGPoint
    @State private var phase: ZoomPhase = .idle
    @State private var opacity: Double = 0

    enum ZoomPhase {
        case idle
        case expand
        case contract
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.9), lineWidth: 3)
                .frame(width: 120, height: 120)
                .scaleEffect(phase == .expand ? 1.0 : 0.3)
                .opacity(opacity)

            Circle()
                .stroke(Color.white.opacity(0.6), lineWidth: 2)
                .frame(width: 80, height: 80)
                .scaleEffect(phase == .expand ? 1.2 : 0.5)
                .opacity(opacity * 0.7)

            Circle()
                .fill(Color.white)
                .frame(width: 12, height: 12)
                .scaleEffect(phase == .expand ? 1.0 : 0.3)
                .opacity(opacity)
        }
        .position(x: center.x, y: center.y)
        .onAppear {
            withAnimation(.easeOut(duration: 0.3)) {
                phase = .expand
                opacity = 1.0
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                withAnimation(.easeIn(duration: 0.5)) {
                    phase = .contract
                    opacity = 0.0
                }
            }
        }
        .allowsHitTesting(false)
    }
}
