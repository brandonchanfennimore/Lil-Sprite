import SwiftUI

/// User-adjustable values: UserDefaults keys, defaults and slider ranges.
enum PetSettings {
    static let heightKey = "walkHeight"
    static let height = 0.0                     // 0 = on the Dock, 1 = top of the screen

    static let speedKey = "walkSpeed"
    static let speed = 60.0                     // points per second
    static let speedRange = 20.0...120.0        // 120 = one walk frame per 60 Hz tick, the most possible

    static let transparencyKey = "hoverTransparency"
    static let transparency = 0.65              // 0 = solid, 1 = invisible

    static let marginKey = "idleMargin"
    static let margin = 150.0                   // points from each edge
    static let marginRange = 75.0...700.0       // below 75 he could cross it between activity checks
}

struct SettingsView: View {
    @AppStorage(PetSettings.heightKey) private var height = PetSettings.height
    @AppStorage(PetSettings.speedKey) private var speed = PetSettings.speed
    @AppStorage(PetSettings.transparencyKey) private var transparency = PetSettings.transparency
    @AppStorage(PetSettings.marginKey) private var margin = PetSettings.margin

    var body: some View {
        Form {
            row("Height", "How high up the screen he walks", $height, 0...1,
                height.formatted(.percent.precision(.fractionLength(0))))
            row("Walking speed", "His steps speed up to match", $speed, PetSettings.speedRange,
                "\(Int(speed)) pt/s")
            row("Hover transparency", "How see-through he gets under your cursor", $transparency, 0...1,
                transparency.formatted(.percent.precision(.fractionLength(0))))
            row("Idle margins", "How far from the left and right edges he may stop", $margin, PetSettings.marginRange,
                "\(Int(margin)) pt")
        }
        .formStyle(.grouped)
        .frame(width: 620)
        .fixedSize()
    }

    private func row(_ title: String, _ help: String, _ value: Binding<Double>,
                     _ range: ClosedRange<Double>, _ readout: String) -> some View {
        LabeledContent {
            HStack {
                Slider(value: value, in: range) { Text(title) }
                    .labelsHidden()
                Text(readout)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 60, alignment: .trailing)
            }
            .frame(width: 230)
        } label: {
            Text(title)
            Text(help)
        }
    }
}
