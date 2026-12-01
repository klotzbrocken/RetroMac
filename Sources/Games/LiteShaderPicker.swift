import SwiftUI

/// Reusable picker for Lite overlay shaders. Used in Quake sections and ROM rows.
struct LiteShaderPicker: View {
    @Binding var selection: String

    /// The registry's Lite overlays, so this menu cannot fall behind it.
    static let liteShaders: [(name: String, id: String)] =
        PresetRegistry.builtinPresets.filter { PresetRegistry.liteIDs.contains($0.id) }.map { ($0.displayName, $0.id) }

    var body: some View {
        Picker("Lite shader", selection: $selection) {
            Text("None").tag("none")
            Divider()
            ForEach(Self.liteShaders, id: \.id) { shader in
                Text("⚡ \(shader.name)").tag(shader.id)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()   // the label is for VoiceOver
    }
}
