import SwiftUI
import ServiceManagement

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

    // macOS owns this one, so read it back from the system instead of storing a copy
    @State private var launchStatus = SMAppService.mainApp.status
    @State private var launchError: String?

    var body: some View {
        Form {
            Toggle(isOn: launchOnStart) {
                Text("Launch on start")
                Text(launchNote)
            }
            .toggleStyle(.checkbox)

            row("Height", "How high up the screen he walks", $height, 0...1, PetSettings.height,
                height.formatted(.percent.precision(.fractionLength(0))))
            row("Walking speed", "His steps speed up to match", $speed, PetSettings.speedRange, PetSettings.speed,
                "\(Int(speed)) pt/s")
            row("Hover transparency", "How see-through he gets under your cursor", $transparency, 0...1, PetSettings.transparency,
                transparency.formatted(.percent.precision(.fractionLength(0))))
            row("Idle margins", "How far from the left and right edges he may stop", $margin, PetSettings.marginRange, PetSettings.margin,
                "\(Int(margin)) pt")
        }
        .formStyle(.grouped)
        .frame(width: 620)
        .fixedSize()
        // It can also be changed in System Settings
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launchStatus = SMAppService.mainApp.status
        }
    }

    private var launchNote: String {
        if let launchError { return launchError }
        return launchStatus == .requiresApproval
            ? "Allow it in System Settings > General > Login Items"
            : "Opens by itself when you log in"
    }

    private var launchOnStart: Binding<Bool> {
        Binding {
            launchStatus == .enabled || launchStatus == .requiresApproval
        } set: { on in
            do {
                launchError = nil
                if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                launchError = "Couldn't change this: \(error.localizedDescription)"
            }
            launchStatus = SMAppService.mainApp.status
        }
    }

    private func row(_ title: String, _ help: String, _ value: Binding<Double>,
                     _ range: ClosedRange<Double>, _ standard: Double, _ readout: String) -> some View {
        LabeledContent {
            HStack {
                SnapSlider(title: title, value: value, range: range, standard: standard)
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

/// Native slider with a dot at the default value, which the knob snaps to when dragged close.
private struct SnapSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let standard: Double

    private let knobRadius: CGFloat = 10  // the knob's center stays this far inside the slider's ends
    private let dotSize: CGFloat = 10

    var body: some View {
        SnapSliderControl(title: title, value: $value, range: range, standard: standard)
            .overlay {
                GeometryReader { geo in
                    let dotX = x(of: standard, in: geo.size.width)
                    let covered = abs(x(of: value, in: geo.size.width) - dotX) < knobRadius
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: dotSize, height: dotSize)
                        .position(x: dotX, y: geo.size.height / 2)
                        .opacity(covered ? 0 : 1)  // otherwise it would draw on top of the knob
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }

    private func x(of v: Double, in width: CGFloat) -> CGFloat {
        let fraction = (v - range.lowerBound) / (range.upperBound - range.lowerBound)
        return knobRadius + fraction * (width - 2 * knobRadius)
    }
}

/// After a quick click, NSSlider glides to the raw mouse position even if the action snapped elsewhere.
/// This puts the knob back on the stored value once the press is over.
private final class SettlingSlider: NSSlider {
    var settledValue: (() -> Double)?

    override func mouseDown(with event: NSEvent) {
        super.mouseDown(with: event)  // returns when the button is released
        settle()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.settle() }  // after the glide
    }

    private func settle() {
        if let value = settledValue?(), doubleValue != value { doubleValue = value }
    }
}

/// SwiftUI's Slider lets the knob drift off a snapped value mid-drag, so this drives NSSlider directly.
private struct SnapSliderControl: NSViewRepresentable {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let standard: Double

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSSlider {
        let slider = SettlingSlider(value: value, minValue: range.lowerBound, maxValue: range.upperBound,
                                    target: context.coordinator, action: #selector(Coordinator.changed))
        slider.settledValue = { [coordinator = context.coordinator] in coordinator.parent.value }
        slider.isContinuous = true
        slider.setAccessibilityLabel(title)
        slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
        return slider
    }

    func updateNSView(_ slider: NSSlider, context: Context) {
        context.coordinator.parent = self
        if slider.doubleValue != value { slider.doubleValue = value }
    }

    final class Coordinator: NSObject {
        var parent: SnapSliderControl
        init(_ parent: SnapSliderControl) { self.parent = parent }

        @objc func changed(_ slider: NSSlider) {
            let reach = (parent.range.upperBound - parent.range.lowerBound) * 0.04
            let type = NSApp.currentEvent?.type
            // Mouse only: arrow keys take small steps and could never leave the dot
            let byMouse = type == .leftMouseDown || type == .leftMouseDragged || type == .leftMouseUp
            if byMouse, abs(slider.doubleValue - parent.standard) < reach {
                slider.doubleValue = parent.standard
                if parent.value != parent.standard {
                    NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                }
            }
            parent.value = slider.doubleValue
        }
    }
}
