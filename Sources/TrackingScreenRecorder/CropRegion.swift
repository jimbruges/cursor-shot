import CoreGraphics

struct CropRegion {
    let rect: CGRect
    let screenClip: CGRect

    init(rect: CGRect, screenClip: CGRect? = nil) {
        self.rect = rect
        self.screenClip = screenClip ?? rect
    }

    static func calculate(
        cursorPosition: CGPoint,
        screenSize: CGSize,
        aspectRatio: AspectRatio,
        zoomLevel: CGFloat,
        cursorOffset: CursorOffset,
        zoomBehavior: ZoomBehavior = .clamp
    ) -> CropRegion {
        let minDimension: CGFloat = 200
        let ratioW = aspectRatio.width
        let ratioH = aspectRatio.height

        // Max dimension that fits within BOTH screen axes
        let maxDimension: CGFloat
        if ratioW >= ratioH {
            // Landscape crop: width is the long side
            maxDimension = min(screenSize.width, screenSize.height * ratioW / ratioH)
        } else {
            // Portrait crop: height is the long side
            maxDimension = min(screenSize.height, screenSize.width * ratioH / ratioW)
        }

        let zoom = max(0, min(1, zoomLevel))
        let dimension = maxDimension - (maxDimension - minDimension) * zoom

        var width: CGFloat
        var height: CGFloat

        if ratioW >= ratioH {
            width = dimension
            height = dimension * ratioH / ratioW
        } else {
            height = dimension
            width = dimension * ratioW / ratioH
        }

        let halfW = width / 2
        let halfH = height / 2

        let minX: CGFloat
        let maxX: CGFloat
        let minY: CGFloat
        let maxY: CGFloat

        switch cursorOffset {
        case .center:
            minX = halfW
            maxX = screenSize.width - halfW
            minY = halfH
            maxY = screenSize.height - halfH
        case .top:
            minX = halfW
            maxX = screenSize.width - halfW
            minY = height
            maxY = screenSize.height
        case .bottom:
            minX = halfW
            maxX = screenSize.width - halfW
            minY = 0
            maxY = screenSize.height - height
        case .left:
            minX = width
            maxX = screenSize.width
            minY = halfH
            maxY = screenSize.height - halfH
        case .right:
            minX = 0
            maxX = screenSize.width - width
            minY = halfH
            maxY = screenSize.height - halfH
        }

        let clampedCursorX = max(minX, min(cursorPosition.x, maxX))
        let clampedCursorY = max(minY, min(cursorPosition.y, maxY))

        let x: CGFloat
        let y: CGFloat

        switch cursorOffset {
        case .center:
            x = clampedCursorX - halfW
            y = clampedCursorY - halfH
        case .top:
            x = clampedCursorX - halfW
            y = clampedCursorY - height
        case .bottom:
            x = clampedCursorX - halfW
            y = clampedCursorY
        case .left:
            x = clampedCursorX - width
            y = clampedCursorY - halfH
        case .right:
            x = clampedCursorX
            y = clampedCursorY - halfH
        }

        let fullRect = CGRect(x: x, y: y, width: width, height: height)

        if zoomBehavior == .clamp {
            let clampedX = max(0, min(fullRect.origin.x, screenSize.width - fullRect.width))
            let clampedY = max(0, min(fullRect.origin.y, screenSize.height - fullRect.height))
            return CropRegion(rect: CGRect(x: clampedX, y: clampedY, width: fullRect.width, height: fullRect.height))
        }

        let screenBounds = CGRect(origin: .zero, size: screenSize)
        let clipped = fullRect.intersection(screenBounds)

        guard !clipped.isEmpty else {
            return CropRegion(rect: fullRect, screenClip: fullRect)
        }

        return CropRegion(rect: fullRect, screenClip: clipped)
    }
}
