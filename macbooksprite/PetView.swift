import SwiftUI
import AppKit

// Behaviors / states
enum PetState {
    case running
    case idleStanding      // static front pose
    case idleAnimating     // looping idle waddle
    case typing            // you've been typing: sits with a laptop
    case reading           // you've been scrolling: reads a book
    case sleeping          // you've been away: naps
    case waking            // you're back: yawns once, then walks

    /// Asset names, rendered by art/pet.py (counts must match CLIPS there).
    var frames: [String] {
        switch self {
        case .running:       return Self.walk
        case .idleStanding:  return Self.stand
        case .idleAnimating: return Self.idle
        case .typing:        return Self.type
        case .reading:       return Self.read
        case .sleeping:      return Self.sleep
        case .waking:        return Self.wake
        }
    }

    /// 60 Hz ticks each frame stays up. Walking follows the speed setting instead.
    var ticksPerFrame: Int {
        switch self {
        case .running:  return 1  // unused
        case .typing:   return 6
        case .waking:   return 9
        case .reading, .sleeping: return 12
        case .idleStanding, .idleAnimating: return 8
        }
    }

    private static let walk = clip("walk", 14)
    private static let idle = clip("idle", 8)
    private static let stand = ["pet3d_stand"]
    private static let type = clip("type", 8)
    private static let read = clip("read", 16)
    private static let sleep = clip("sleep", 16)
    private static let wake = clip("wake", 12)

    private static func clip(_ name: String, _ count: Int) -> [String] {
        (0..<count).map { "pet3d_\(name)\($0)" }
    }
}

struct PetView: View {
    @EnvironmentObject var model: PetWindowModel

    // Sliders in SettingsView
    @AppStorage(PetSettings.heightKey) private var walkHeight = PetSettings.height
    @AppStorage(PetSettings.speedKey) private var walkSpeed = PetSettings.speed
    @AppStorage(PetSettings.transparencyKey) private var hoverTransparency = PetSettings.transparency
    @AppStorage(PetSettings.marginKey) private var idleMargin = PetSettings.margin

    // Position in window coordinates (NOT screen coords)
    @State private var pos: CGPoint = .zero

    // Distance per walk frame. The legs are animated for exactly this stride, so
    // change it together with STEP in art/pet.py or the feet will slide.
    private let stepPerFrame: CGFloat = 2
    @State private var goingRight: Bool = true

    @State private var isTalking: Bool = false
    @State private var speechText: String = "hi!"

    // State machine
    @State private var state: PetState = .running

    // Index into state.frames
    @State private var frame: Int = 0

    // Progress toward the next frame; it advances each time this reaches 1
    @State private var framePhase: Double = 0

    @State private var frameTick: Int = 0

    // Tick when a random break is over
    @State private var breakEndTick: Int = 0

    // How long you've been typing / scrolling without a real pause, in seconds
    @State private var typingFor: Double = 0
    @State private var scrollingFor: Double = 0

    // Activity thresholds, in seconds
    private let busyAfter: Double = 3      // steady typing or scrolling before he joins in
    private let busyPause: Double = 2      // a longer gap than this restarts that count
    private let busyEnds: Double = 5       // quiet time before he gets up again
    private let sleepAfter: Double = 120   // no input at all

    // Cursor is over the pet
    @State private var hovering: Bool = false

    // Visual sizes
    private let spriteSize: CGFloat = 72   // matches SIZE in art/pet.py
    private let bubbleOffset = CGSize(width: 36, height: -50)

    // Window/canvas size (matches your Rectangle frame)
    private let canvasSize = CGSize(width: 1475, height: 925)

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // Transparent "canvas" for the window content
            Rectangle()
                .fill(Color.white.opacity(0.0001))
                .frame(width: canvasSize.width, height: canvasSize.height)
                // Debug border (optional): uncomment to see bounds
                // .overlay(Rectangle().stroke(Color.red.opacity(0.4), lineWidth: 1))

            petSprite
                .position(x: pos.x, y: pos.y)

            if isTalking {
                let bp = bubblePosition()
                speechBubble(text: speechText)
                    .position(x: bp.x, y: bp.y)
                    .transition(.opacity)
            }
        }
        .onChange(of: walkHeight) { pos.y = groundY() }
        .onAppear {
            // Start centered so you can SEE it roam
            pos.x = canvasSize.width / 2
            startLoop()
            startRunAroundScreenBehavior()
        }
    }

    // MARK: - Sprite

    private var petSprite: some View {
        // Mirrored Zs would read backwards
        let mirrored = !goingRight && state != .sleeping

        return Image(state.frames[frame])
            .interpolation(.none)
            .resizable()
            .frame(width: spriteSize, height: spriteSize)
            .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            .opacity(hovering ? 1 - hoverTransparency : 1)
            .animation(.easeInOut(duration: 0.15), value: hovering)
    }

    // MARK: - Speech bubble

    private func speechBubble(text: String) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .medium, design: .rounded))
            .foregroundColor(.black)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.white.opacity(0.95))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color.black.opacity(0.2), lineWidth: 1)
            )
            .fixedSize()
    }

    @MainActor
    private func bubblePosition() -> CGPoint {
        // desired bubble spot
        // Lean toward the middle so text near an edge isn't cut off
        let desiredX = pos.x + (pos.x > canvasSize.width / 2 ? -bubbleOffset.width : bubbleOffset.width)
        // Above his head, or below his feet when he walks near the top
        let desiredY = pos.y + (pos.y < 110 ? -bubbleOffset.height : bubbleOffset.height)

        // keep bubble roughly in bounds
        let half = spriteSize / 2
        let minX = half
        let maxX = canvasSize.width - half
        let minY = half
        let maxY = canvasSize.height - half

        return CGPoint(
            x: min(max(desiredX, minX), maxX),
            y: min(max(desiredY, minY), maxY)
        )
    }

    // MARK: - Main Loop

    private func startLoop() {
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { _ in
            Task { @MainActor in
                frameTick += 1
                updateHover()

                if frameTick % 15 == 0 { updateActivity(elapsed: 0.25) }

                // Speed changes how fast steps play, never their length, so feet stay planted
                framePhase += state == .running
                    ? walkSpeed / (stepPerFrame * 60)
                    : 1 / Double(state.ticksPerFrame)
                guard framePhase > 0.999 else { return }  // tolerates rounding in the sum
                framePhase = max(0, framePhase - 1)

                if state == .waking, frame == state.frames.count - 1 {
                    startRunAroundScreenBehavior()
                    return
                }
                frame = (frame + 1) % state.frames.count

                // Moves only when the walk frame does, so feet stay planted
                if state == .running { updateRunMovement() }
            }
        }
    }

    // =========================================================
    // 1) BEHAVIOR: run left and right along the ground
    // =========================================================

    @MainActor
    private func startRunAroundScreenBehavior() {
        enter(.running)
        goingRight = Bool.random()
        pos.y = groundY()
    }

    @MainActor
    private func updateRunMovement() {
        pos.x += goingRight ? stepPerFrame : -stepPerFrame

        // Once fully off one side, come back in from the other
        let half = spriteSize / 2
        let lap = canvasSize.width + spriteSize
        if pos.x > canvasSize.width + half {
            pos.x -= lap
            pos.y = groundY()  // the Dock may have moved or resized
        } else if pos.x < -half {
            pos.x += lap
            pos.y = groundY()
        }

        // Take a break on a bit under half of the passes through a side, however wide it is
        let framesInSide = (idleMargin - spriteSize / 2) / stepPerFrame
        if atSide, Double.random(in: 0..<1) < 0.6 / framesInSide {
            takeBreak(Bool.random() ? .idleStanding : .idleAnimating)
        }
    }

    /// The window is click-through, so it gets no hover events; compare the cursor position instead.
    @MainActor
    private func updateHover() {
        guard let frame = model.window?.frame else { return }
        let mouse = NSEvent.mouseLocation
        let cursor = CGPoint(x: mouse.x - frame.minX, y: frame.maxY - mouse.y)
        let body = CGRect(x: pos.x - spriteSize / 2, y: pos.y - spriteSize / 2, width: spriteSize, height: spriteSize)
            .insetBy(dx: 10, dy: 2)
        let inside = body.contains(cursor)
        if inside != hovering { hovering = inside }
    }

    /// Height setting mapped between the Dock (or the window's bottom edge) and the menu bar.
    @MainActor
    private func groundY() -> CGFloat {
        var dock: CGFloat = 0
        var menuBar: CGFloat = 0
        if let window = model.window, let screen = window.screen ?? NSScreen.main {
            dock = max(0, screen.visibleFrame.minY - window.frame.minY)
            menuBar = max(0, window.frame.maxY - screen.visibleFrame.maxY)
        }
        let lowest = canvasSize.height - dock - spriteSize / 2
        let highest = menuBar + spriteSize / 2
        return lowest - (lowest - highest) * walkHeight
    }

    /// Near the left or right edge but fully on screen: the only places he may stop.
    private var atSide: Bool {
        let fromEdge = min(pos.x, canvasSize.width - pos.x)
        return fromEdge >= spriteSize / 2 && fromEdge <= idleMargin
    }

    @MainActor
    private func enter(_ new: PetState) {
        state = new
        frame = 0
        framePhase = 0
    }

    // =========================================================
    // 2) BEHAVIOR: random breaks, 30–60s
    // =========================================================

    @MainActor
    private func takeBreak(_ pose: PetState) {
        enter(pose)
        breakEndTick = frameTick + Int.random(in: 30...60) * 60
        say(["hello", "brb", "nyc vibes", "genki grind", "😄"])
    }

    // =========================================================
    // 3) BEHAVIOR: react to what you're doing
    // =========================================================

    /// Seconds since the last input of a kind. macOS shares only the timing, never which key,
    /// so this needs no permission.
    private func secondsSince(_ type: CGEventType) -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
    }

    @MainActor
    private func updateActivity(elapsed: Double) {
        let sinceKey = secondsSince(.keyDown)
        let sinceScroll = secondsSince(.scrollWheel)
        let sinceAny = secondsSince(CGEventType(rawValue: ~0)!)  // kCGAnyInputEventType
        typingFor = sinceKey < busyPause ? typingFor + elapsed : 0
        scrollingFor = sinceScroll < busyPause ? scrollingFor + elapsed : 0

        // The margin was narrowed while he was resting: he no longer may stop here
        if state != .running, !atSide {
            startRunAroundScreenBehavior()
            return
        }

        switch state {
        case .sleeping:
            if sinceAny < 1 {
                enter(.waking)
                say(["oh! hi", "5 more min...", "i was awake"])
            }
        case .waking:
            break  // ends by itself after one pass
        case .typing:
            if sinceKey > busyEnds { startRunAroundScreenBehavior() }
        case .reading:
            if sinceScroll > busyEnds { startRunAroundScreenBehavior() }
        case .running, .idleStanding, .idleAnimating:
            guard atSide else { return }
            if sinceAny >= sleepAfter {
                enter(.sleeping)
            } else if typingFor - sinceKey >= busyAfter {
                enter(.typing)
                say(["tap tap tap", "in the zone", "me too"])
            } else if scrollingFor - sinceScroll >= busyAfter {
                enter(.reading)
                say(["ooh", "good part", "hmm..."])
            } else if state != .running, frameTick >= breakEndTick {
                startRunAroundScreenBehavior()
            }
        }
    }

    // MARK: - Talk helper

    @MainActor
    private func say(_ lines: [String]) {
        isTalking = true
        speechText = lines.randomElement()!

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            Task { @MainActor in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isTalking = false
                }
            }
        }
    }
}
