import SwiftUI
import AppKit

struct SettingsView: View {
    @Bindable private var settings = AppSettings.shared

    var body: some View {
        Form {
            Section("Recording") {
                Picker("Aspect Ratio", selection: $settings.aspectRatio) {
                    ForEach(AspectRatio.allCases) { ratio in
                        Text(ratio.rawValue).tag(ratio)
                    }
                }

                Picker("Output Resolution", selection: $settings.outputResolution) {
                    ForEach(OutputResolution.allCases) { res in
                        Text(res.rawValue).tag(res)
                    }
                }

                Picker("Cursor Position", selection: $settings.cursorOffset) {
                    ForEach(CursorOffset.allCases) { offset in
                        Text(offset.rawValue).tag(offset)
                    }
                }

                Picker("Cursor", selection: $settings.cursorMode) {
                    ForEach(CursorMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }

                Picker("Zoom Out", selection: $settings.zoomBehavior) {
                    ForEach(ZoomBehavior.allCases) { behavior in
                        Text(behavior.rawValue).tag(behavior)
                    }
                }
            }

            Section("Save Location") {
                HStack {
                    Text(settings.saveDirectory.path)
                        .lineLimit(1)
                        .foregroundStyle(.secondary)
                        .font(.caption)

                    Spacer()

                    Button("Choose...") {
                        chooseDirectory()
                    }
                }
            }

            Section("Controls") {
                Toggle("Fn+Click to Start/Stop Recording", isOn: $settings.hotkeyEnabled)
                Picker("Click Animation", selection: $settings.clickAnimation) {
                    ForEach(ClickAnimation.allCases) { anim in
                        Text(anim.rawValue).tag(anim)
                    }
                }

                VStack(alignment: .leading) {
                    HStack {
                        Text("Cursor Smoothing")
                        Spacer()
                        Text("\(Int(settings.smoothing * 100))%")
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: $settings.smoothing, in: 0...1, step: 0.05)
                    Text("0% = instant, 100% = very smooth")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 420, height: 420)
    }

    private func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Choose Save Location"
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = settings.saveDirectory

        if panel.runModal() == .OK, let url = panel.url {
            settings.saveDirectory = url
        }
    }
}
