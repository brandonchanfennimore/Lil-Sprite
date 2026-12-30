import SwiftUI
import AppKit

// Behaviors / states
enum PetState {
    case running
    case idleStanding      // static front pose
    case idleAnimating     // looping idle waddle
}

struct PetView: View {
    @EnvironmentObject var model: PetWindowModel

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

    // Running animation frames
    @State private var runFrame: Int = 0

    // Idle animation frames
    @State private var idleFrame: Int = 0

    @State private var frameTick: Int = 0

    // Cursor is over the pet
    @State private var hovering: Bool = false

    // Visual sizes
    private let spriteSize: CGFloat = 72   // matches SIZE in art/pet.py
    private let bubbleOffset = CGSize(width: 36, height: -50)

    // Window/canvas size (matches your Rectangle frame)
    private let canvasSize = CGSize(width: 1475, height: 925)

    // MARK: - ASSET NAMES (rendered by art/pet.py)
    private let runFrames = (0..<14).map { "pet3d_walk\($0)" }
    private let idleFrames = (0..<8).map { "pet3d_idle\($0)" }
    private let standFront = "pet3d_stand"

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
        .onAppear {
            // Start centered so you can SEE it roam
            pos.x = canvasSize.width / 2
            startLoop()
            startRunAroundScreenBehavior()
        }
    }

    // MARK: - Sprite

    private var petSprite: some View {
        let assetName: String

        switch state {
        case .running:
            assetName = runFrames[runFrame]
        case .idleStanding:
            assetName = standFront
        case .idleAnimating:
            assetName = idleFrames[idleFrame]
        }

        return Image(assetName)
            .interpolation(.none)
            .resizable()
            .frame(width: spriteSize, height: spriteSize)
            .scaleEffect(x: goingRight ? 1 : -1, y: 1)
            .opacity(hovering ? 0.35 : 1)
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
        let desiredX = pos.x + bubbleOffset.width
        let desiredY = pos.y + bubbleOffset.height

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

                // Step the walk cycle and the position together (30fps) so feet stay planted
                if state == .running, frameTick % 2 == 0 {
                    runFrame = (runFrame + 1) % runFrames.count
                    updateRunMovement()
                }

                // Idle anim cycle (7.5fps)
                if state == .idleAnimating, frameTick % 8 == 0 {
                    idleFrame = (idleFrame + 1) % idleFrames.count
                }
            }
        }
    }

    // =========================================================
    // 1) BEHAVIOR: run left and right along the ground
    // =========================================================

    @MainActor
    private func startRunAroundScreenBehavior() {
        state = .running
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

        // Don't stop for a break while partly off screen
        guard pos.x >= half, pos.x <= canvasSize.width - half else { return }

        // Occasionally switch behavior
        if Int.random(in: 0...600) == 0 {
            if Bool.random() {
                standStillFrontBehavior()
            } else {
                idleWaddleBehavior()
            }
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

    /// Feet on the bottom of the window, or on top of the Dock when it covers that edge.
    @MainActor
    private func groundY() -> CGFloat {
        var dock: CGFloat = 0
        if let window = model.window, let screen = window.screen ?? NSScreen.main {
            dock = max(0, screen.visibleFrame.minY - window.frame.minY)
        }
        return canvasSize.height - dock - spriteSize / 2
    }

    // =========================================================
    // 2) BEHAVIOR: static stand 30–60s
    // =========================================================

    @MainActor
    private func standStillFrontBehavior() {
        state = .idleStanding
        saySomethingQuick()

        let seconds = Double.random(in: 30.0...60.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            Task { @MainActor in
                startRunAroundScreenBehavior()
            }
        }
    }

    // =========================================================
    // 3) BEHAVIOR: idle waddle (no movement) 30–60s
    // =========================================================

    @MainActor
    private func idleWaddleBehavior() {
        state = .idleAnimating
        idleFrame = 0
        saySomethingQuick()

        let seconds = Double.random(in: 30.0...60.0)
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            Task { @MainActor in
                startRunAroundScreenBehavior()
            }
        }
    }

    // MARK: - Talk helper

    @MainActor
    private func saySomethingQuick() {
        isTalking = true
        speechText = ["hello", "brb", "nyc vibes", "genki grind", "😄"].randomElement()!

        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            Task { @MainActor in
                withAnimation(.easeInOut(duration: 0.15)) {
                    isTalking = false
                }
            }
        }
    }
}
