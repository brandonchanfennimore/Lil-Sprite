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
    case falling           // opening: drops from above the screen
    case landing           // opening: flattened, springs back up once, then walks

    /// Part of the opening, which nothing may interrupt.
    var isOpening: Bool { self == .falling || self == .landing }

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
        case .falling:       return Self.fall
        case .landing:       return Self.land
        }
    }

    /// 60 Hz ticks each frame stays up. Walking follows the speed setting instead.
    var ticksPerFrame: Int {
        switch self {
        case .running:  return 1  // unused
        case .typing, .landing: return 6
        case .falling:  return 4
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
    private static let fall = clip("fall", 4)
    private static let land = clip("land", 12)

    private static func clip(_ name: String, _ count: Int) -> [String] {
        (0..<count).map { "pet3d_\(name)\($0)" }
    }
}

/// Smoke and cracks around the landing spot, rendered by art/pet.py.
/// Images share the pet's framing, so centering them on the pet lines them up with its feet.
private enum Slam {
    static let size = CGSize(width: 240, height: 120)
    static let smokeFrames = 16
    static let ticksPerSmokeFrame = 4
    static let crackFrames = 3
    static let ticksPerCrackFrame = 2
    static let fadeStart = 180      // cracks stay 3 s,
    static let end = 240            // then fade over 1 s

    static func crack(at age: Int) -> String {
        "pet3d_crack\(min(age / ticksPerCrackFrame, crackFrames - 1))"
    }
    static func crackOpacity(at age: Int) -> Double {
        min(1, Double(end - age) / Double(end - fadeStart))
    }
    /// nil once the smoke has cleared
    static func smoke(_ layer: String, at age: Int) -> String? {
        let frame = age / ticksPerSmokeFrame
        return frame < smokeFrames ? "pet3d_smoke\(layer)\(frame)" : nil
    }
}

/// One hand-drawn bubble. Shapes are sized for a range of text lengths.
struct BubbleStyle {
    let maxCharacters: Int
    let padding: CGSize                     // around the text
    let body: [(x: CGFloat, y: CGFloat)]    // fractions of the bubble's size
    let tail: [(x: CGFloat, y: CGFloat)]    // points from the body's bottom-left (or right) corner; ends tuck inside it
    let tip: CGPoint                        // the tail point that touches him, measured like `tail`
    let target: CGPoint                     // where that tip goes, from his center, with the bubble to his right
    var tailFromRight = false
    var drawnToHisLeft = false              // as drawn, the bubble belongs on his left
    var beside = false                      // level with his face; also used for any text when there's no room above him

    static func fitting(_ text: String, roomAbove: Bool) -> BubbleStyle {
        all.first { roomAbove ? text.count <= $0.maxCharacters : $0.beside }!  // the last one takes any length
    }

    static let all = [
        // above him, tip on top of his head
        BubbleStyle(maxCharacters: 2, padding: CGSize(width: 11, height: 9),
            body: [(0.32, 1), (0.18, 0.96), (0, 0.46), (0.22, 0.08), (0.66, 0), (1, 0.5),
                   (0.8, 1), (0.56, 1)],
            tail: [(12.3, -5), (12.3, 0.5), (14, 8), (13.9, 13), (13, 18.6), (10.3, 24.5),
                   (13.6, 20), (16, 15.5), (18, 9.2), (20.3, 0), (20.3, -5)],
            tip: CGPoint(x: 10.3, y: 24.5), target: CGPoint(x: 10, y: -37)),
        // above and to the side
        BubbleStyle(maxCharacters: 4, padding: CGSize(width: 15, height: 13),
            body: [(0.17, 0.95), (0.03, 0.72), (0, 0.38), (0.27, 0.14), (0.74, 0), (0.95, 0.27),
                   (1, 0.76), (0.5, 1), (0.35, 0.97)],
            tail: [(-14, -7), (-14, -1.7), (-7, 8.3), (-15.7, 12), (-13.5, 25.5), (-19.7, 27.8),
                   (-9.2, 29.2), (-10.6, 15.5), (-4.1, 12.4), (-4.1, 7), (-6, -4.2), (-7, -11)],
            tip: CGPoint(x: -19.7, y: 27.8), target: CGPoint(x: 14, y: -36), tailFromRight: true),
        // above and to the side
        BubbleStyle(maxCharacters: 7, padding: CGSize(width: 16, height: 10),
            body: [(0.42, 0.98), (0.15, 0.94), (0, 0.5), (0.12, 0.1), (0.58, 0), (0.88, 0.1),
                   (1, 0.46), (0.85, 0.96), (0.56, 0.98)],
            tail: [(30.2, -5), (30.2, 0.5), (29.4, 8.6), (27.2, 13.6), (22.9, 19.9), (13.8, 29.2),
                   (19.7, 25.5), (26.6, 19.9), (31.6, 13.6), (36.3, 6), (37.9, 0), (37.9, -5)],
            tip: CGPoint(x: 13.8, y: 29.2), target: CGPoint(x: 20, y: -29)),
        // above and to the side
        BubbleStyle(maxCharacters: 10, padding: CGSize(width: 15, height: 12),
            body: [(0.16, 0.94), (0.09, 0.93), (0, 0.58), (0.08, 0.22), (0.63, 0), (0.93, 0.1),
                   (1, 0.42), (0.92, 0.8), (0.52, 1), (0.27, 0.96)],
            tail: [(9.8, -7), (9.8, -1.7), (7.4, 13.6), (14.9, 18.9), (3.4, 29.9), (23, 21.1),
                   (18, 11.8), (28, 0.8), (28, -5)],
            tip: CGPoint(x: 3.4, y: 29.9), target: CGPoint(x: 19, y: -30)),
        // beside him, tip at his cheek
        BubbleStyle(maxCharacters: 12, padding: CGSize(width: 15, height: 10),
            body: [(0.18, 1), (0.08, 1), (0, 0.56), (0.06, 0.18), (0.5, 0), (0.93, 0.18),
                   (1, 0.5), (0.94, 0.98), (0.28, 1)],
            tail: [(5, -12), (-0.5, -10), (-7.4, -8.4), (-13, -8.7), (-17.2, -9.8), (-10.5, -5),
                   (-4.3, -1.8), (3.2, 0.4), (7, 0), (11, -7)],
            tip: CGPoint(x: -17.2, y: -9.8), target: CGPoint(x: 30, y: -8), beside: true),
        // its tail hangs off the far side, so the bubble is drawn to his left
        BubbleStyle(maxCharacters: .max, padding: CGSize(width: 17, height: 11),
            body: [(0.26, 1), (0.1, 0.96), (0, 0.55), (0.08, 0.14), (0.56, 0), (0.9, 0.1),
                   (1, 0.48), (0.85, 1), (0.37, 1)],
            tail: [(-3, -24), (1.7, -22.1), (4.9, -12.4), (10, -15.5), (16.6, -21.8), (16.3, -1.5),
                   (11.1, -10.9), (6.6, -4), (3.6, 3.5), (-6.5, -5.2), (-12, -9)],
            tip: CGPoint(x: 16.3, y: -1.5), target: CGPoint(x: 8, y: -42), tailFromRight: true, drawnToHisLeft: true),
    ]
}

struct SpeechBubbleShape: Shape {
    let style: BubbleStyle

    func path(in rect: CGRect) -> Path {
        var body = Path()
        body.addLines(style.body.map {
            CGPoint(x: rect.minX + $0.x * rect.width, y: rect.minY + $0.y * rect.height)
        })
        body.closeSubpath()
        let edge = style.tailFromRight ? rect.maxX : rect.minX
        var tail = Path()
        tail.addLines(style.tail.map { CGPoint(x: edge + $0.x, y: rect.maxY + $0.y) })
        tail.closeSubpath()
        return body.union(tail)
    }
}

/// The speech bubble, drawn at one pixel per point without smoothing: the sprite's own grid.
/// The tail's tip sits at the center of this view's frame, so `position` places the tip.
/// A view of its own so it redraws only when the text or side changes, not on every tick.
struct PixelBubble: View {
    let text: String
    let mirrored: Bool
    let roomAbove: Bool

    private static let margin: CGFloat = 32  // room for the tail around the body
    private var style: BubbleStyle { .fitting(text, roomAbove: roomAbove) }

    var body: some View {
        if let image = pixels() {
            let tip = tip(in: CGSize(width: image.width, height: image.height))
            Image(image, scale: 1, label: Text(text))
                .interpolation(.none)
                .offset(x: CGFloat(image.width) / 2 - tip.x, y: CGFloat(image.height) / 2 - tip.y)
        }
    }

    private func tip(in size: CGSize) -> CGPoint {
        let x = (style.tailFromRight ? size.width - Self.margin : Self.margin) + style.tip.x
        let y = size.height - Self.margin + style.tip.y
        return CGPoint(x: (mirrored ? size.width - x : x).rounded(), y: y.rounded())
    }

    private var smooth: some View {
        let shape = SpeechBubbleShape(style: style)
        return Text(text)
            .font(.custom("Monaco", fixedSize: 10))  // still legible without smoothing
            .multilineTextAlignment(.center)
            .foregroundStyle(.black)
            .offset(y: 2)  // looks centered under the peaked top
            .padding(.horizontal, style.padding.width)
            .padding(.vertical, style.padding.height)
            .background {
                ZStack {
                    // Outline: black copies nudged one pixel each way. A stroke leaves stray pixels.
                    ForEach(0..<9) { i in
                        shape.offset(x: CGFloat(i % 3 - 1), y: CGFloat(i / 3 - 1)).fill(.black)
                    }
                    shape.fill(.white)
                }
                .scaleEffect(x: mirrored ? -1 : 1, y: 1)
            }
            .fixedSize()
            .padding(Self.margin)
    }

    @MainActor
    private func pixels() -> CGImage? {
        var image: CGImage?
        ImageRenderer(content: smooth).render { size, draw in
            guard let context = CGContext(
                data: nil, width: Int(size.width.rounded(.up)), height: Int(size.height.rounded(.up)),
                bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.setAllowsAntialiasing(false)
            draw(context)
            image = context.makeImage()
        }
        return image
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

    // Opening: fall speed in points per tick, then where and how many ticks ago he hit the ground
    @State private var fallSpeed: CGFloat = 0
    @State private var slamPos: CGPoint = .zero
    @State private var slamAge: Int? = nil
    private let gravity: CGFloat = 1.1      // points per tick, per tick
    private let standAfterLanding = 120     // ticks he stands still after getting up (2 s)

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

            if let age = slamAge {
                slamImage(Slam.crack(at: age))
                    .opacity(Slam.crackOpacity(at: age))
                slamImage(Slam.smoke("back", at: age))
            }

            petSprite
                .position(x: pos.x, y: pos.y)

            if let age = slamAge {
                slamImage(Slam.smoke("front", at: age))
            }

            if isTalking {
                speechBubble
                    .transition(.opacity)
            }
        }
        .onChange(of: walkHeight) { if state != .falling { pos.y = groundY() } }
        .onAppear {
            startOpening()
            startLoop()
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

    @ViewBuilder
    private func slamImage(_ name: String?) -> some View {
        if let name {
            Image(name)
                .interpolation(.none)
                .resizable()
                .frame(width: Slam.size.width, height: Slam.size.height)
                .position(x: slamPos.x, y: slamPos.y)
        }
    }

    // MARK: - Speech bubble

    private var speechBubble: some View {
        // Never below him: near the top of the screen every line goes beside him, on one line
        let roomAbove = pos.y >= 134
        let text = roomAbove ? speechText : speechText.replacingOccurrences(of: "\n", with: " ")
        let style = BubbleStyle.fitting(text, roomAbove: roomAbove)
        // Lean toward the middle so text near an edge isn't cut off
        let left = pos.x > canvasSize.width / 2
        // His head is lower when he sits
        let sitting: CGFloat = state == .typing || state == .reading ? 5 : 0

        return PixelBubble(text: text, mirrored: left != style.drawnToHisLeft, roomAbove: roomAbove)
            .position(
                x: pos.x + (left ? -style.target.x : style.target.x),
                y: pos.y + sitting + style.target.y
            )
    }

    // MARK: - Main Loop

    private func startLoop() {
        Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { _ in
            Task { @MainActor in
                frameTick += 1
                updateHover()

                if frameTick % 15 == 0 { updateActivity(elapsed: 0.25) }

                if let age = slamAge { slamAge = age + 1 < Slam.end ? age + 1 : nil }
                if state == .falling { updateFall() }

                // Speed changes how fast steps play, never their length, so feet stay planted
                framePhase += state == .running
                    ? walkSpeed / (stepPerFrame * 60)
                    : 1 / Double(state.ticksPerFrame)
                guard framePhase > 0.999 else { return }  // tolerates rounding in the sum
                framePhase = max(0, framePhase - 1)

                if state == .waking || state == .landing, frame == state.frames.count - 1 {
                    let opening = state == .landing
                    let gotUpAt = state.frames.count * state.ticksPerFrame
                    if opening, let age = slamAge, age < gotUpAt + standAfterLanding { return }
                    startRunAroundScreenBehavior()
                    if opening { goingRight = pos.x < canvasSize.width / 2 }  // head into the screen
                    return
                }
                frame = (frame + 1) % state.frames.count

                // Moves only when the walk frame does, so feet stay planted
                if state == .running { updateRunMovement() }
            }
        }
    }

    // =========================================================
    // 0) OPENING: fall from above the screen and slam down
    // =========================================================

    @MainActor
    private func startOpening() {
        enter(.falling)
        goingRight = true
        // Lands near a side, since he never stops in the middle
        let inset = min(idleMargin, 150)
        pos = CGPoint(x: Bool.random() ? inset : canvasSize.width - inset, y: -spriteSize)
        fallSpeed = 0
    }

    @MainActor
    private func updateFall() {
        guard frameTick > 30 else { return }  // let the app finish launching first
        fallSpeed += gravity
        pos.y += fallSpeed
        let ground = groundY()
        guard pos.y >= ground else { return }
        pos.y = ground
        slamPos = pos
        slamAge = 0
        enter(.landing)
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

        guard !state.isOpening else { return }

        // The margin was narrowed while he was resting: he no longer may stop here
        if state != .running, !atSide {
            startRunAroundScreenBehavior()
            return
        }

        switch state {
        case .sleeping:
            if sinceAny < 1 {
                enter(.waking)
                say(["oh! hi", "5 more\nmin...", "i was awake"])
            }
        case .waking, .falling, .landing:
            break  // these end by themselves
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
