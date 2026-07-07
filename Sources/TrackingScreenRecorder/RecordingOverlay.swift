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

    var body: some View {
        GeometryReader { geometry in
            let region = cropModel.region

            ZStack {
                Rectangle()
                    .fill(.ultraThinMaterial.opacity(0.15))
                    .frame(
                        width: region.rect.width,
                        height: region.rect.height
                    )
                    .position(
                        x: region.rect.midX,
                        y: region.rect.midY
                    )

                Rectangle()
                    .stroke(Color.white.opacity(0.8), lineWidth: 2)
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

        // point is in screen coordinates (top-left origin)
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
            // Outer ring
            Circle()
                .stroke(Color.white.opacity(0.9), lineWidth: 3)
                .frame(width: 120, height: 120)
                .scaleEffect(phase == .expand ? 1.0 : 0.3)
                .opacity(opacity)

            // Inner ring
            Circle()
                .stroke(Color.white.opacity(0.6), lineWidth: 2)
                .frame(width: 80, height: 80)
                .scaleEffect(phase == .expand ? 1.2 : 0.5)
                .opacity(opacity * 0.7)

            // Center dot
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
