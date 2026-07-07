import Foundation
import SwiftUI

enum AspectRatio: String, CaseIterable, Identifiable, Codable {
    case portrait9x16 = "9:16"
    case landscape16x9 = "16:9"
    case square1x1 = "1:1"
    case portrait3x4 = "3:4"
    case landscape4x3 = "4:3"

    var id: String { rawValue }

    var width: CGFloat {
        switch self {
        case .portrait9x16: return 9
        case .landscape16x9: return 16
        case .square1x1: return 1
        case .portrait3x4: return 3
        case .landscape4x3: return 4
        }
    }

    var height: CGFloat {
        switch self {
        case .portrait9x16: return 16
        case .landscape16x9: return 9
        case .square1x1: return 1
        case .portrait3x4: return 4
        case .landscape4x3: return 3
        }
    }

    var isPortrait: Bool { height > width }
}

enum OutputResolution: String, CaseIterable, Identifiable, Codable {
    case hd720 = "720p"
    case hd1080 = "1080p"
    case uhd4K = "4K"

    var id: String { rawValue }

    var width: Int {
        switch self {
        case .hd720: return 1280
        case .hd1080: return 1920
        case .uhd4K: return 3840
        }
    }

    var height: Int {
        switch self {
        case .hd720: return 720
        case .hd1080: return 1080
        case .uhd4K: return 2160
        }
    }

    func dimensions(for aspectRatio: AspectRatio) -> (width: Int, height: Int) {
        let ratioW = aspectRatio.width
        let ratioH = aspectRatio.height

        let outW: CGFloat
        let outH: CGFloat

        if aspectRatio.isPortrait {
            outH = CGFloat(height)
            outW = outH * ratioW / ratioH
        } else {
            outW = CGFloat(width)
            outH = outW * ratioH / ratioW
        }

        return (width: Int(outW) & ~1, height: Int(outH) & ~1)
    }
}

enum CursorOffset: String, CaseIterable, Identifiable, Codable {
    case center = "Center"
    case top = "Top"
    case bottom = "Bottom"
    case left = "Left"
    case right = "Right"

    var id: String { rawValue }
}

@Observable
final class AppSettings {
    static let shared = AppSettings()

    var aspectRatio: AspectRatio = .portrait9x16 {
        didSet { save() }
    }

    var outputResolution: OutputResolution = .hd1080 {
        didSet { save() }
    }

    var showCursor: Bool = true {
        didSet { save() }
    }

    var cursorOffset: CursorOffset = .center {
        didSet { save() }
    }

    var saveDirectory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop") {
        didSet { save() }
    }

    var zoomLevel: CGFloat = 0.5 {
        didSet { save() }
    }

    var hotkeyEnabled: Bool = true {
        didSet { save() }
    }

    var showClickAnimation: Bool = true {
        didSet { save() }
    }

    var smoothing: CGFloat = 0 {
        didSet { save() }
    }

    private let defaults = UserDefaults.standard

    private init() {
        load()
    }

    func load() {
        if let data = defaults.data(forKey: "aspectRatio"),
           let ratio = try? JSONDecoder().decode(AspectRatio.self, from: data) {
            aspectRatio = ratio
        }
        if let data = defaults.data(forKey: "outputResolution"),
           let res = try? JSONDecoder().decode(OutputResolution.self, from: data) {
            outputResolution = res
        }
        if defaults.object(forKey: "showCursor") != nil {
            showCursor = defaults.bool(forKey: "showCursor")
        }
        if let data = defaults.data(forKey: "cursorOffset"),
           let offset = try? JSONDecoder().decode(CursorOffset.self, from: data) {
            cursorOffset = offset
        }
        if let data = defaults.data(forKey: "saveDirectory") {
            saveDirectory = (try? JSONDecoder().decode(URL.self, from: data)) ?? saveDirectory
        }
        if defaults.object(forKey: "zoomLevel") != nil {
            zoomLevel = CGFloat(defaults.double(forKey: "zoomLevel"))
        }
        if defaults.object(forKey: "hotkeyEnabled") != nil {
            hotkeyEnabled = defaults.bool(forKey: "hotkeyEnabled")
        }
        if defaults.object(forKey: "showClickAnimation") != nil {
            showClickAnimation = defaults.bool(forKey: "showClickAnimation")
        }
        if defaults.object(forKey: "smoothing") != nil {
            smoothing = CGFloat(defaults.double(forKey: "smoothing"))
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(aspectRatio) {
            defaults.set(data, forKey: "aspectRatio")
        }
        if let data = try? JSONEncoder().encode(outputResolution) {
            defaults.set(data, forKey: "outputResolution")
        }
        defaults.set(showCursor, forKey: "showCursor")
        if let data = try? JSONEncoder().encode(cursorOffset) {
            defaults.set(data, forKey: "cursorOffset")
        }
        if let data = try? JSONEncoder().encode(saveDirectory) {
            defaults.set(data, forKey: "saveDirectory")
        }
        defaults.set(Double(zoomLevel), forKey: "zoomLevel")
        defaults.set(hotkeyEnabled, forKey: "hotkeyEnabled")
        defaults.set(showClickAnimation, forKey: "showClickAnimation")
        defaults.set(Double(smoothing), forKey: "smoothing")
    }
}
