import AppKit
import CoreGraphics
import Darwin
import Foundation

// MARK: - Data Models

struct SpriteEntry: Codable {
    let fullSize: [CGFloat]
    let catSize: [CGFloat]
    let catOffset: [CGFloat]
    let starSize: [CGFloat]
    let starOffset: [CGFloat]
}

struct PetRuntimeState: Codable {
    var state: String          // "idle" | "working"
    var updatedAt: Double      // Unix epoch seconds
    var activeTool: String?
    var conversationId: String?
}

struct PetPrefs: Codable {
    var relOffsetX: CGFloat = 60.0     // Offset from Antigravity window horizontal center
    var relOffsetY: CGFloat = 126.0    // Offset of feet above Antigravity window bottom
    var fixedX: CGFloat = 640.0
    var fixedY: CGFloat = 140.0
    var followAntigravity: Bool = true
    var hideWhenInactive: Bool = true
    var spriteHeight: CGFloat = 122.0  // 96 | 122 | 148
    var patrolSpan: CGFloat = 440.0    // 280 | 440 | 600
    var pausedByUser: Bool = false
}

struct Sparkle {
    var x: CGFloat
    var y: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var size: CGFloat
    var life: CGFloat
    var maxLife: CGFloat
    var color: NSColor
}

enum OverrideMode {
    case auto
    case forceWorking
    case forceIdle
}

enum IdleMotionState {
    case cruising
    case brakingToPause(duration: CGFloat)
    case brakingToTurn(pauseDuration: CGFloat)
    case pausing(remaining: CGFloat, turnAfter: Bool)
    case jumpCrouch(elapsed: CGFloat, height: CGFloat)
    case jumpFlight(elapsed: CGFloat, duration: CGFloat, height: CGFloat)
    case jumpLand(elapsed: CGFloat)
}

struct PoseVisual {
    let cat: NSImage
    let star: NSImage
    let meta: SpriteEntry
}

// MARK: - Transparent Runway View (60 FPS Pixel-Crisp Renderer)

@MainActor
final class PetRunwayView: NSView {
    weak var controller: PetController?

    var currentPoseKey: String = "idle"
    var poses: [String: PoseVisual] = [:]

    var catX: CGFloat = 0.0
    var jumpY: CGFloat = 0.0
    var bobY: CGFloat = 0.0
    var squashX: CGFloat = 1.0
    var squashY: CGFloat = 1.0
    var leanAngle: CGFloat = 0.0      // Subtle body tilt in radians
    var facingRight: Bool = true      // walk_0..3 & jump naturally face RIGHT (+x)
    var starX: CGFloat = 42.0         // Smoothly spring-trailed star X (relative to view center)
    var starY: CGFloat = 78.0         // Smoothly spring-trailed star Y (above baseline)
    var starPhase: CGFloat = 0.0
    var laptopGlowPhase: CGFloat = 0.0

    var spriteHeight: CGFloat = 122.0
    var patrolSpan: CGFloat = 440.0
    var isDraggingRunway: Bool = false
    var sparkles: [Sparkle] = []

    private(set) var lastHitRect: NSRect = .zero
    private var dragStartScreen: NSPoint = .zero
    private var windowStartOrigin: NSPoint = .zero
    private var didMoveDuringDrag: Bool = false

    override var isOpaque: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        let expanded = lastHitRect.insetBy(dx: -12, dy: -10)
        return expanded.contains(local) ? self : nil
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let win = window else { return }
        dragStartScreen = NSEvent.mouseLocation
        windowStartOrigin = win.frame.origin
        didMoveDuringDrag = false
        isDraggingRunway = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let win = window else { return }
        let cur = NSEvent.mouseLocation
        let dx = cur.x - dragStartScreen.x
        let dy = cur.y - dragStartScreen.y
        if hypot(dx, dy) > 3.0 {
            didMoveDuringDrag = true
        }
        let newOrigin = NSPoint(x: windowStartOrigin.x + dx, y: windowStartOrigin.y + dy)
        win.setFrameOrigin(newOrigin)
        controller?.userDidDragWindow(to: newOrigin)
    }

    override func mouseUp(with event: NSEvent) {
        isDraggingRunway = false
        needsDisplay = true
        if !didMoveDuringDrag {
            controller?.triggerHappyBoop()
        } else {
            controller?.savePrefs()
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let menu = controller?.buildContextMenu() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clear(bounds)

        let baselineY: CGFloat = 18.0
        let centerX = bounds.midX

        // Drag alignment rail
        if isDraggingRunway {
            ctx.saveGState()
            let railHalf = patrolSpan * 0.5
            let path = CGMutablePath()
            path.move(to: CGPoint(x: centerX - railHalf, y: baselineY))
            path.addLine(to: CGPoint(x: centerX + railHalf, y: baselineY))
            ctx.setStrokeColor(NSColor(calibratedRed: 0.56, green: 0.72, blue: 0.96, alpha: 0.85).cgColor)
            ctx.setLineWidth(2.0)
            ctx.setLineDash(phase: 0, lengths: [6, 4])
            ctx.addPath(path)
            ctx.strokePath()
            for sx in [centerX - railHalf, centerX + railHalf] {
                ctx.setLineDash(phase: 0, lengths: [])
                ctx.move(to: CGPoint(x: sx, y: baselineY - 5))
                ctx.addLine(to: CGPoint(x: sx, y: baselineY + 5))
                ctx.strokePath()
            }
            ctx.restoreGState()
        }

        guard let pose = poses[currentPoseKey] ?? poses["idle"] else { return }
        let fullH = max(1.0, pose.meta.fullSize[1])
        let targetH = (currentPoseKey == "laptop") ? (spriteHeight - 4.0) : spriteHeight
        let scale = targetH / fullH

        let catW = pose.meta.catSize[0] * scale
        let catH = pose.meta.catSize[1] * scale
        let starPose = poses["idle"] ?? pose
        let starScale = spriteHeight / max(1.0, starPose.meta.fullSize[1])
        let starW = starPose.meta.starSize[0] * starScale
        let starH = starPose.meta.starSize[1] * starScale

        let cx = centerX + catX
        let feetY = baselineY + jumpY + bobY

        // Soft ground contact shadow
        let shadowScale = max(0.42, 1.0 - jumpY / 78.0) * squashX
        let shadowW = (spriteHeight * 0.48) * shadowScale
        let shadowH: CGFloat = 8.5 * max(0.5, 1.0 - jumpY / 90.0)
        let shadowRect = NSRect(x: cx - shadowW * 0.5, y: baselineY - shadowH * 0.45, width: shadowW, height: shadowH)
        NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.14, alpha: 0.28 * min(1.0, shadowScale)).setFill()
        NSBezierPath(ovalIn: shadowRect).fill()

        NSGraphicsContext.current?.imageInterpolation = .none

        let baseCatRect = NSRect(x: cx - catW * 0.5, y: feetY, width: catW, height: catH)
        lastHitRect = baseCatRect.insetBy(dx: -starW * 0.7, dy: -6)

        // walk_0..3 and jump face RIGHT naturally; flip horizontally when moving LEFT (!facingRight).
        // Keep idle & laptop unflipped so purple-left + gold-right heterochromia always stays canonical!
        let isDirectionalPose = currentPoseKey.hasPrefix("walk") || currentPoseKey == "jump"
        let flipX: CGFloat = (isDirectionalPose && !facingRight) ? -1.0 : 1.0

        // Pivot squash/stretch and subtle stride lean right around her feet (cx, feetY)!
        ctx.saveGState()
        ctx.translateBy(x: cx, y: feetY)
        ctx.rotate(by: leanAngle)
        ctx.scaleBy(x: flipX * squashX, y: squashY)
        let localCatRect = NSRect(x: -catW * 0.5, y: 0.0, width: catW, height: catH)
        pose.cat.draw(in: localCatRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        ctx.restoreGState()

        // Cozy pulsing screen glow when hugging laptop working
        if currentPoseKey == "laptop" {
            let pulse = 0.5 + 0.5 * sin(laptopGlowPhase)
            let glowR: CGFloat = spriteHeight * 0.16
            let gx = cx - spriteHeight * 0.11
            let gy = feetY + catH * 0.36
            let glowRect = NSRect(x: gx - glowR, y: gy - glowR * 0.7, width: glowR * 2.0, height: glowR * 1.4)
            NSColor(calibratedRed: 0.56, green: 0.76, blue: 1.0, alpha: 0.10 + 0.10 * pulse).setFill()
            NSBezierPath(ovalIn: glowRect).fill()
        }

        // Smoothly spring-following rainbow four-point star buddy
        let starScreenX = centerX + starX
        let starScreenY = baselineY + starY
        let starAngle = sin(starPhase * 1.25) * 0.13

        ctx.saveGState()
        ctx.translateBy(x: starScreenX, y: starScreenY)
        ctx.rotate(by: starAngle)
        let starDrawRect = NSRect(x: -starW * 0.5, y: -starH * 0.5, width: starW, height: starH)
        starPose.star.draw(in: starDrawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
        ctx.restoreGState()

        // Sparkles
        for sp in sparkles {
            let alpha = max(0.0, min(1.0, 1.0 - sp.life / sp.maxLife))
            drawFourPointStar(
                ctx: ctx,
                center: CGPoint(x: centerX + sp.x, y: baselineY + sp.y),
                radius: sp.size * (0.65 + 0.35 * sin((sp.life / sp.maxLife) * .pi)),
                color: sp.color.withAlphaComponent(alpha)
            )
        }
    }

    private func drawFourPointStar(ctx: CGContext, center: CGPoint, radius: CGFloat, color: NSColor) {
        let ir = max(1.0, radius * 0.34)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: center.x, y: center.y + radius))
        path.addLine(to: CGPoint(x: center.x + ir, y: center.y + ir))
        path.addLine(to: CGPoint(x: center.x + radius, y: center.y))
        path.addLine(to: CGPoint(x: center.x + ir, y: center.y - ir))
        path.addLine(to: CGPoint(x: center.x, y: center.y - radius))
        path.addLine(to: CGPoint(x: center.x - ir, y: center.y - ir))
        path.addLine(to: CGPoint(x: center.x - radius, y: center.y))
        path.addLine(to: CGPoint(x: center.x - ir, y: center.y + ir))
        path.closeSubpath()
        ctx.saveGState()
        ctx.setFillColor(color.cgColor)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }
}

// MARK: - Main Pet Controller (60 FPS Smooth Stride & Spring Physics)

@MainActor
final class PetController: NSObject {
    let pluginDir: URL
    let spritesDir: URL
    let runtimeDir: URL
    let stateFile: URL
    let prefsFile: URL
    let pidFile: URL

    var panel: NSPanel!
    var runwayView: PetRunwayView!
    var prefs = PetPrefs()

    var overrideMode: OverrideMode = .auto
    var hookIsWorking: Bool = false
    var activeToolName: String = ""
    private var activeConversationId: String = ""
    private var lastStateMTime: Date?
    private var lastTrackedAgRect: NSRect?

    // 60 FPS continuous physics variables
    private var tickCount: Int = 0
    private var walkDir: CGFloat = 1.0         // +1 = right, -1 = left
    private var currentVx: CGFloat = 0.0       // Smoothly eased horizontal velocity (pt/s)
    private var strideDistance: CGFloat = 0.0  // Accumulated distance locking footstep frames to ground!
    private var breathPhase: CGFloat = 0.0
    private var motionState: IdleMotionState = .cruising
    private var nextEventTimer: CGFloat = 3.4
    private var wasWorkingLastTick: Bool = false
    private var animTimer: Timer?
    private var lastTickTime: TimeInterval = ProcessInfo.processInfo.systemUptime

    private let walkSequence = ["walk_0", "walk_1", "walk_2", "walk_3"]

    private let sparkPalette: [NSColor] = [
        NSColor(calibratedRed: 0.56, green: 0.74, blue: 0.96, alpha: 1.0),
        NSColor(calibratedRed: 0.76, green: 0.52, blue: 0.96, alpha: 1.0),
        NSColor(calibratedRed: 1.00, green: 0.86, blue: 0.48, alpha: 1.0),
        NSColor(calibratedRed: 0.55, green: 0.86, blue: 0.74, alpha: 1.0)
    ]

    init(pluginDir: URL) {
        self.pluginDir = pluginDir
        self.spritesDir = pluginDir.appendingPathComponent("pet/sprites")
        self.runtimeDir = pluginDir.appendingPathComponent("pet/runtime")
        self.stateFile = runtimeDir.appendingPathComponent("state.json")
        self.prefsFile = runtimeDir.appendingPathComponent("prefs.json")
        self.pidFile = runtimeDir.appendingPathComponent("pet.pid")
        super.init()
    }

    func start() {
        try? FileManager.default.createDirectory(at: runtimeDir, withIntermediateDirectories: true)
        loadPrefs()
        if prefs.pausedByUser {
            prefs.pausedByUser = false
            savePrefs()
        }
        writePid()

        let winSize = computePanelSize()
        panel = NSPanel(
            contentRect: NSRect(x: prefs.fixedX, y: prefs.fixedY, width: winSize.width, height: winSize.height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isMovableByWindowBackground = false

        runwayView = PetRunwayView(frame: NSRect(origin: .zero, size: winSize))
        runwayView.controller = self
        runwayView.spriteHeight = prefs.spriteHeight
        runwayView.patrolSpan = prefs.patrolSpan
        runwayView.starX = -prefs.spriteHeight * 0.46
        runwayView.starY = prefs.spriteHeight * 0.62
        loadSprites()

        panel.contentView = runwayView
        syncWithAntigravityWindow(forcePlace: true)
        pollHookState(force: true)
        panel.orderFrontRegardless()

        lastTickTime = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 60.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.onFrameTimer()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.animTimer = timer
    }

    private func onFrameTimer() {
        let now = ProcessInfo.processInfo.systemUptime
        let rawDt = now - lastTickTime
        lastTickTime = now
        let dt = CGFloat(min(0.05, max(0.004, rawDt)))
        tick(dt: dt)
    }

    private func computePanelSize() -> NSSize {
        let w = max(420.0, prefs.patrolSpan + prefs.spriteHeight * 1.7)
        let h = prefs.spriteHeight + 88.0
        return NSSize(width: w, height: h)
    }

    private func loadSprites() {
        let manifestURL = spritesDir.appendingPathComponent("manifest.json")
        guard let data = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode([String: SpriteEntry].self, from: data) else {
            return
        }
        var loaded: [String: PoseVisual] = [:]
        for (key, meta) in manifest {
            let catURL = spritesDir.appendingPathComponent("cat_\(key).png")
            let starKey = key.hasPrefix("walk") ? "walk" : key
            let starURL = spritesDir.appendingPathComponent("star_\(starKey).png")
            if let catImg = NSImage(contentsOf: catURL),
               let starImg = NSImage(contentsOf: starURL) ?? NSImage(contentsOf: spritesDir.appendingPathComponent("star_idle.png")) {
                loaded[key] = PoseVisual(cat: catImg, star: starImg, meta: meta)
            }
        }
        runwayView.poses = loaded
    }

    private func writePid() {
        let pidStr = "\(ProcessInfo.processInfo.processIdentifier)\n"
        try? pidStr.write(to: pidFile, atomically: true, encoding: .utf8)
    }

    private func loadPrefs() {
        guard let data = try? Data(contentsOf: prefsFile),
              let decoded = try? JSONDecoder().decode(PetPrefs.self, from: data) else {
            return
        }
        prefs = decoded
    }

    func savePrefs() {
        if let data = try? JSONEncoder().encode(prefs) {
            try? data.write(to: prefsFile, options: .atomic)
        }
    }

    func userDidDragWindow(to newOrigin: NSPoint) {
        prefs.fixedX = newOrigin.x
        prefs.fixedY = newOrigin.y
        if let ag = findAntigravityAppKitRect() {
            let winMidX = newOrigin.x + panel.frame.width * 0.5
            let feetScreenY = newOrigin.y + 18.0
            prefs.relOffsetX = max(-ag.width * 0.48, min(ag.width * 0.48, winMidX - ag.midX))
            prefs.relOffsetY = max(8.0, min(ag.height - 60.0, feetScreenY - ag.minY))
        }
    }

    // MARK: - Antigravity Window Tracking

    private func findAntigravityAppKitRect() -> NSRect? {
        let primaryScreen = NSScreen.screens.first(where: { $0.frame.origin.x == 0 && $0.frame.origin.y == 0 }) ?? NSScreen.screens.first
        guard let primaryH = primaryScreen?.frame.height else { return nil }
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return nil
        }
        var bestRect: NSRect?
        var bestArea: CGFloat = 0.0
        for entry in list {
            let layer = entry[kCGWindowLayer as String] as? Int ?? -1
            guard layer == 0 else { continue }
            let owner = entry[kCGWindowOwnerName as String] as? String ?? ""
            guard owner == "Antigravity" || owner.lowercased().contains("antigravity") else { continue }
            guard let b = entry[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let w = b["Width"], let h = b["Height"],
                  w >= 480, h >= 400 else {
                continue
            }
            let area = w * h
            if area > bestArea {
                bestArea = area
                let appKitY = primaryH - (y + h)
                bestRect = NSRect(x: x, y: appKitY, width: w, height: h)
            }
        }
        return bestRect
    }

    private func isAntigravityFrontmost() -> Bool {
        guard let front = NSWorkspace.shared.frontmostApplication else { return true }
        if front.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            return true
        }
        let name = (front.localizedName ?? "").lowercased()
        let bundle = (front.bundleIdentifier ?? "").lowercased()
        return name.contains("antigravity") || bundle.contains("antigravity")
    }

    private func syncWithAntigravityWindow(forcePlace: Bool = false) {
        if prefs.hideWhenInactive {
            let show = isAntigravityFrontmost()
            if show && !panel.isVisible {
                panel.orderFrontRegardless()
            } else if !show && panel.isVisible {
                panel.orderOut(nil)
                return
            }
        } else if !panel.isVisible {
            panel.orderFrontRegardless()
        }

        guard !runwayView.isDraggingRunway else { return }

        if prefs.followAntigravity, let ag = findAntigravityAppKitRect() {
            let clampedRelY = max(8.0, min(ag.height - 60.0, prefs.relOffsetY))
            let clampedRelX = max(-ag.width * 0.48, min(ag.width * 0.48, prefs.relOffsetX))
            if forcePlace || lastTrackedAgRect != ag || clampedRelY != prefs.relOffsetY {
                prefs.relOffsetY = clampedRelY
                prefs.relOffsetX = clampedRelX
                lastTrackedAgRect = ag
                let targetMidX = ag.midX + clampedRelX
                let targetOriginX = targetMidX - panel.frame.width * 0.5
                let targetOriginY = ag.minY + clampedRelY - 18.0
                panel.setFrameOrigin(NSPoint(x: round(targetOriginX), y: round(targetOriginY)))
            }
        } else if forcePlace, let screen = NSScreen.main {
            let vis = screen.visibleFrame
            let ox = vis.midX - panel.frame.width * 0.5
            let oy = vis.minY + 110.0
            panel.setFrameOrigin(NSPoint(x: round(ox), y: round(oy)))
        }
    }

    // MARK: - Live State Polling (Hook state.json + metadata-only transcript heartbeat)

    private func pollHookState(force: Bool = false) {
        let attrs = try? FileManager.default.attributesOfItem(atPath: stateFile.path)
        let mtime = attrs?[.modificationDate] as? Date
        if force || mtime != lastStateMTime {
            lastStateMTime = mtime
            if let data = try? Data(contentsOf: stateFile),
               let st = try? JSONDecoder().decode(PetRuntimeState.self, from: data) {
                activeConversationId = st.conversationId ?? ""
                let age = Date().timeIntervalSince1970 - st.updatedAt
                if st.state == "working" && age < 120.0 {
                    hookIsWorking = true
                    activeToolName = st.activeTool ?? ""
                } else {
                    hookIsWorking = false
                    activeToolName = ""
                }
            }
        } else if hookIsWorking {
            // Keep working alive during long generations by checking stat() mtime only (never reads file!)
            var freshTranscript = false
            if !activeConversationId.isEmpty {
                let tPath = NSHomeDirectory() + "/.gemini/antigravity/brain/\(activeConversationId)/.system_generated/logs/transcript.jsonl"
                if let tAttrs = try? FileManager.default.attributesOfItem(atPath: tPath),
                   let tMod = tAttrs[.modificationDate] as? Date,
                   Date().timeIntervalSince(tMod) < 15.0 {
                    freshTranscript = true
                }
            }
            if !freshTranscript, let mtime, Date().timeIntervalSince(mtime) > 120.0 {
                hookIsWorking = false
                activeToolName = ""
            }
        }
    }

    private var effectiveWorking: Bool {
        switch overrideMode {
        case .auto: return hookIsWorking
        case .forceWorking: return true
        case .forceIdle: return false
        }
    }

    // MARK: - 60 FPS Organic Animation & Physics Loop

    private func tick(dt: CGFloat) {
        tickCount += 1
        // Poll window & state at ~4 Hz (every 15 frames at 60fps)
        if tickCount % 15 == 0 {
            pollHookState()
            syncWithAntigravityWindow()
        }

        let working = effectiveWorking
        runwayView.starPhase += dt * 2.3
        runwayView.laptopGlowPhase += dt * 4.2
        breathPhase += dt * 3.4

        // Relax squash/stretch smoothly back toward (1, 1) when not actively overridden
        let relax = 1.0 - exp(-14.0 * dt)
        runwayView.squashX += (1.0 - runwayView.squashX) * relax
        runwayView.squashY += (1.0 - runwayView.squashY) * relax

        if working != wasWorkingLastTick {
            wasWorkingLastTick = working
            spawnBurst(atX: runwayView.catX, atY: prefs.spriteHeight * 0.52, count: 8)
            if working {
                currentVx = 0.0
                runwayView.squashX = 1.05
                runwayView.squashY = 0.95
            } else {
                // Celebratory jump when agent finishes replying!
                motionState = .jumpCrouch(elapsed: 0.0, height: 32.0)
                nextEventTimer = 3.2
            }
        }

        let maxHalfX = max(44.0, prefs.patrolSpan * 0.5 - prefs.spriteHeight * 0.38)
        let cruiseSpeed: CGFloat = 40.0 // Calm, natural chibi walking speed (pt/s)

        if working {
            // Cozy laptop coding animation
            runwayView.currentPoseKey = "laptop"
            runwayView.jumpY = 0.0
            runwayView.leanAngle += (0.0 - runwayView.leanAngle) * relax
            // Soft focused typing micro-motion + gentle breathing
            runwayView.bobY = abs(sin(breathPhase * 2.4)) * 1.1
            runwayView.squashY = 1.0 + sin(breathPhase * 1.2) * 0.010
            runwayView.squashX = 1.0 - sin(breathPhase * 1.2) * 0.008

            if tickCount % 13 == 0 {
                let jitterX = CGFloat.random(in: -22...12)
                let col = sparkPalette.randomElement() ?? .white
                runwayView.sparkles.append(Sparkle(
                    x: runwayView.catX - 12.0 + jitterX,
                    y: prefs.spriteHeight * 0.42,
                    vx: CGFloat.random(in: -9...9),
                    vy: CGFloat.random(in: 24...42),
                    size: CGFloat.random(in: 3.4...6.0),
                    life: 0.0,
                    maxLife: CGFloat.random(in: 0.65...1.05),
                    color: col
                ))
            }
        } else {
            updateIdleMotion(dt: dt, maxHalfX: maxHalfX, cruiseSpeed: cruiseSpeed)
        }

        // Smoothly spring-follow star buddy (trails naturally behind her when walking, hovers beside laptop when working!)
        let starSide: CGFloat
        if working {
            starSide = -1.0
        } else {
            // Trail behind her walking direction!
            starSide = runwayView.facingRight ? -1.0 : 1.0
        }
        let desiredStarX = runwayView.catX + starSide * (prefs.spriteHeight * 0.46) + cos(runwayView.starPhase * 0.85) * 3.5
        let desiredStarY = runwayView.jumpY * 0.55 + prefs.spriteHeight * 0.60 + sin(runwayView.starPhase * 1.65) * 5.5
        let starFollow = 1.0 - exp(-6.5 * dt)
        runwayView.starX += (desiredStarX - runwayView.starX) * starFollow
        runwayView.starY += (desiredStarY - runwayView.starY) * starFollow

        // Update sparkles
        var alive: [Sparkle] = []
        alive.reserveCapacity(runwayView.sparkles.count)
        for var sp in runwayView.sparkles {
            sp.life += dt
            if sp.life < sp.maxLife {
                sp.x += sp.vx * dt
                sp.y += sp.vy * dt
                alive.append(sp)
            }
        }
        runwayView.sparkles = alive
        runwayView.needsDisplay = true
    }

    private func updateIdleMotion(dt: CGFloat, maxHalfX: CGFloat, cruiseSpeed: CGFloat) {
        // Distance traveled per single walk frame (~13.5 pt at 122pt height -> ~3 frames/sec at 40 pt/s, zero foot slip!)
        let distPerWalkFrame = max(9.0, prefs.spriteHeight * 0.112)
        let accelEase = 1.0 - exp(-7.5 * dt)
        let brakeEase = 1.0 - exp(-11.0 * dt)

        switch motionState {
        case .cruising:
            runwayView.facingRight = (walkDir > 0)
            let targetVx = walkDir * cruiseSpeed
            currentVx += (targetVx - currentVx) * accelEase
            advanceWalkPositionAndFrame(dt: dt, distPerFrame: distPerWalkFrame, maxHalfX: maxHalfX)

            // Begin smooth braking smoothly before patrol boundary!
            let brakeZone: CGFloat = 26.0
            if (walkDir > 0 && runwayView.catX >= maxHalfX - brakeZone) ||
               (walkDir < 0 && runwayView.catX <= -maxHalfX + brakeZone) {
                motionState = .brakingToTurn(pauseDuration: CGFloat.random(in: 0.32...0.65))
                return
            }

            nextEventTimer -= dt
            if nextEventTimer <= 0 {
                let roll = CGFloat.random(in: 0...1)
                if roll < 0.52 {
                    // Joyful jump with crouch anticipation!
                    motionState = .jumpCrouch(elapsed: 0.0, height: CGFloat.random(in: 24.0...31.0))
                } else {
                    // Brake gently to a cute viewer-facing pause!
                    motionState = .brakingToPause(duration: CGFloat.random(in: 1.1...2.0))
                }
                nextEventTimer = CGFloat.random(in: 2.8...4.8)
            }

        case .brakingToTurn(let pauseDur):
            currentVx += (0.0 - currentVx) * brakeEase
            advanceWalkPositionAndFrame(dt: dt, distPerFrame: distPerWalkFrame, maxHalfX: maxHalfX)
            if abs(currentVx) < 3.0 {
                currentVx = 0.0
                motionState = .pausing(remaining: pauseDur, turnAfter: true)
            }

        case .brakingToPause(let pauseDur):
            currentVx += (0.0 - currentVx) * brakeEase
            advanceWalkPositionAndFrame(dt: dt, distPerFrame: distPerWalkFrame, maxHalfX: maxHalfX)
            if abs(currentVx) < 3.0 {
                currentVx = 0.0
                motionState = .pausing(remaining: pauseDur, turnAfter: Bool.random())
            }

        case .pausing(let rem, let turnAfter):
            runwayView.currentPoseKey = "idle"
            runwayView.jumpY = 0.0
            runwayView.leanAngle += (0.0 - runwayView.leanAngle) * brakeEase
            // Gentle living breathing motion while standing still
            runwayView.bobY = sin(breathPhase) * 0.9
            runwayView.squashY = 1.0 + sin(breathPhase) * 0.013
            runwayView.squashX = 1.0 - sin(breathPhase) * 0.010

            let nextRem = rem - dt
            if nextRem <= 0 {
                if turnAfter {
                    walkDir = -walkDir
                    runwayView.facingRight = (walkDir > 0)
                }
                // Start fresh on contact frame walk_0
                strideDistance = 0.0
                motionState = .cruising
            } else {
                motionState = .pausing(remaining: nextRem, turnAfter: turnAfter)
            }

        case .jumpCrouch(let elapsed, let height):
            // 90ms soft knee-bend crouch before launching!
            let dur: CGFloat = 0.09
            let nextEl = elapsed + dt
            currentVx *= (1.0 - 4.0 * dt)
            runwayView.catX = max(-maxHalfX, min(maxHalfX, runwayView.catX + currentVx * dt))
            runwayView.bobY = 0.0
            runwayView.jumpY = 0.0
            runwayView.squashX = 1.07
            runwayView.squashY = 0.92
            if nextEl >= dur {
                runwayView.squashX = 0.95
                runwayView.squashY = 1.06
                spawnBurst(atX: runwayView.catX, atY: 14.0, count: 5)
                motionState = .jumpFlight(elapsed: 0.0, duration: 0.58, height: height)
            } else {
                motionState = .jumpCrouch(elapsed: nextEl, height: height)
            }

        case .jumpFlight(let elapsed, let duration, let height):
            runwayView.currentPoseKey = "jump"
            runwayView.facingRight = (walkDir > 0)
            runwayView.bobY = 0.0
            let nextEl = elapsed + dt
            let u = min(1.0, nextEl / duration)
            // Smooth parabolic gravity arc 4u(1-u)
            runwayView.jumpY = 4.0 * u * (1.0 - u) * height
            // Gentle forward momentum in air
            let airVx = walkDir * (cruiseSpeed * 0.72)
            runwayView.catX += airVx * dt
            if runwayView.catX >= maxHalfX {
                runwayView.catX = maxHalfX
                walkDir = -1.0
                runwayView.facingRight = false
            } else if runwayView.catX <= -maxHalfX {
                runwayView.catX = -maxHalfX
                walkDir = 1.0
                runwayView.facingRight = true
            }
            runwayView.leanAngle = -walkDir * 0.025 * (1.0 - 2.0 * u)

            if nextEl >= duration {
                runwayView.jumpY = 0.0
                runwayView.squashX = 1.06
                runwayView.squashY = 0.93
                motionState = .jumpLand(elapsed: 0.0)
            } else {
                motionState = .jumpFlight(elapsed: nextEl, duration: duration, height: height)
            }

        case .jumpLand(let elapsed):
            // 100ms cushioned recovery before smoothly striding on
            let dur: CGFloat = 0.10
            let nextEl = elapsed + dt
            runwayView.currentPoseKey = "walk_1"
            runwayView.bobY = 0.0
            runwayView.leanAngle *= 0.8
            if nextEl >= dur {
                currentVx = walkDir * (cruiseSpeed * 0.65)
                motionState = .cruising
            } else {
                motionState = .jumpLand(elapsed: nextEl)
            }
        }
    }

    private func advanceWalkPositionAndFrame(dt: CGFloat, distPerFrame: CGFloat, maxHalfX: CGFloat) {
        let dx = currentVx * dt
        runwayView.catX = max(-maxHalfX, min(maxHalfX, runwayView.catX + dx))
        strideDistance += abs(dx)

        let rawIdx = Int(strideDistance / distPerFrame) % walkSequence.count
        runwayView.currentPoseKey = walkSequence[rawIdx]
        runwayView.jumpY = 0.0

        // Natural gait vertical wave: 2 steps per 4-frame cycle -> passing poses rise gently by ~2.0 pt
        let cycleProgress = (strideDistance / (distPerFrame * 4.0)).truncatingRemainder(dividingBy: 1.0)
        let stepWave = 0.5 * (1.0 - cos(cycleProgress * .pi * 4.0)) // 0 at contact (0, 0.5), 1 at passing (0.25, 0.75)
        let speedRatio = min(1.0, abs(currentVx) / 40.0)
        runwayView.bobY = stepWave * 2.1 * speedRatio

        // Subtle cheerful stride lean into walking direction (~1.6 deg max, negative angle leans right in CGContext!)
        let targetLean = -(currentVx / 40.0) * 0.028
        runwayView.leanAngle += (targetLean - runwayView.leanAngle) * (1.0 - exp(-10.0 * dt))
    }

    func triggerHappyBoop() {
        spawnBurst(atX: runwayView.catX, atY: prefs.spriteHeight * 0.62, count: 9)
        if !effectiveWorking {
            motionState = .jumpCrouch(elapsed: 0.0, height: 34.0)
        } else {
            runwayView.squashX = 1.06
            runwayView.squashY = 0.94
        }
    }

    private func spawnBurst(atX x: CGFloat, atY y: CGFloat, count: Int) {
        for i in 0..<count {
            let ang = (CGFloat(i) / CGFloat(max(1, count))) * (.pi * 2.0) + CGFloat.random(in: -0.2...0.2)
            let spd = CGFloat.random(in: 24...56)
            runwayView.sparkles.append(Sparkle(
                x: x,
                y: y,
                vx: cos(ang) * spd,
                vy: sin(ang) * spd + 12.0,
                size: CGFloat.random(in: 4.2...7.2),
                life: 0.0,
                maxLife: CGFloat.random(in: 0.45...0.75),
                color: sparkPalette[i % sparkPalette.count]
            ))
        }
    }

    // MARK: - Context Menu

    func buildContextMenu() -> NSMenu {
        let menu = NSMenu(title: "Gemini 猫娘桌宠")

        let statusText: String
        switch overrideMode {
        case .auto:
            statusText = hookIsWorking
                ? "✨ 状态：自动联动（抱电脑干活中\(activeToolName.isEmpty ? "" : " · \(activeToolName)")）"
                : "✨ 状态：自动联动（空闲走动与跳跃）"
        case .forceWorking:
            statusText = "💻 状态：手动预览（抱电脑干活）"
        case .forceIdle:
            statusText = "🐾 状态：手动预览（来回走动与跳跃）"
        }
        let header = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())

        let autoItem = NSMenuItem(title: "自动跟随对话运行状态", action: #selector(setModeAuto), keyEquivalent: "")
        autoItem.target = self
        autoItem.state = (overrideMode == .auto) ? .on : .off
        menu.addItem(autoItem)

        let workItem = NSMenuItem(title: "预览：抱起电脑干活", action: #selector(setModeWorking), keyEquivalent: "")
        workItem.target = self
        workItem.state = (overrideMode == .forceWorking) ? .on : .off
        menu.addItem(workItem)

        let idleItem = NSMenuItem(title: "预览：空闲来回走动 + 跳跃", action: #selector(setModeIdle), keyEquivalent: "")
        idleItem.target = self
        idleItem.state = (overrideMode == .forceIdle) ? .on : .off
        menu.addItem(idleItem)

        menu.addItem(.separator())

        let followItem = NSMenuItem(title: "自动吸附 Antigravity 窗口移动", action: #selector(toggleFollowWindow), keyEquivalent: "")
        followItem.target = self
        followItem.state = prefs.followAntigravity ? .on : .off
        menu.addItem(followItem)

        let hideItem = NSMenuItem(title: "切到其他软件时自动隐藏", action: #selector(toggleHideInactive), keyEquivalent: "")
        hideItem.target = self
        hideItem.state = prefs.hideWhenInactive ? .on : .off
        menu.addItem(hideItem)

        let sizeMenu = NSMenu()
        for (label, val) in [("小巧 (96 pt)", CGFloat(96)), ("标准 (122 pt)", CGFloat(122)), ("偏大 (148 pt)", CGFloat(148))] {
            let it = NSMenuItem(title: label, action: #selector(changeSize(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = val
            it.state = (abs(prefs.spriteHeight - val) < 2) ? .on : .off
            sizeMenu.addItem(it)
        }
        let sizeRoot = NSMenuItem(title: "猫娘大小", action: nil, keyEquivalent: "")
        sizeRoot.submenu = sizeMenu
        menu.addItem(sizeRoot)

        let spanMenu = NSMenu()
        for (label, val) in [("窄幅 (280 pt)", CGFloat(280)), ("标准 (440 pt)", CGFloat(440)), ("宽幅 (600 pt)", CGFloat(600))] {
            let it = NSMenuItem(title: label, action: #selector(changeSpan(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = val
            it.state = (abs(prefs.patrolSpan - val) < 5) ? .on : .off
            spanMenu.addItem(it)
        }
        let spanRoot = NSMenuItem(title: "走动轨道宽度", action: nil, keyEquivalent: "")
        spanRoot.submenu = spanMenu
        menu.addItem(spanRoot)

        let resetItem = NSMenuItem(title: "重置到对话框上方默认位置", action: #selector(resetPosition), keyEquivalent: "")
        resetItem.target = self
        menu.addItem(resetItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出猫娘桌宠", action: #selector(quitPet), keyEquivalent: "")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func setModeAuto() { overrideMode = .auto }
    @objc private func setModeWorking() { overrideMode = .forceWorking }
    @objc private func setModeIdle() { overrideMode = .forceIdle }

    @objc private func toggleFollowWindow() {
        prefs.followAntigravity.toggle()
        savePrefs()
        syncWithAntigravityWindow(forcePlace: true)
    }

    @objc private func toggleHideInactive() {
        prefs.hideWhenInactive.toggle()
        savePrefs()
    }

    @objc private func changeSize(_ sender: NSMenuItem) {
        guard let val = sender.representedObject as? CGFloat else { return }
        prefs.spriteHeight = val
        savePrefs()
        rebuildFrameGeometry()
    }

    @objc private func changeSpan(_ sender: NSMenuItem) {
        guard let val = sender.representedObject as? CGFloat else { return }
        prefs.patrolSpan = val
        savePrefs()
        rebuildFrameGeometry()
    }

    private func rebuildFrameGeometry() {
        let oldMidX = panel.frame.midX
        let oldMinY = panel.frame.minY
        let newSize = computePanelSize()
        runwayView.spriteHeight = prefs.spriteHeight
        runwayView.patrolSpan = prefs.patrolSpan
        panel.setFrame(NSRect(x: round(oldMidX - newSize.width * 0.5), y: oldMinY, width: newSize.width, height: newSize.height), display: true)
        runwayView.frame = NSRect(origin: .zero, size: newSize)
    }

    @objc private func resetPosition() {
        prefs.relOffsetX = 60.0
        prefs.relOffsetY = 126.0
        prefs.followAntigravity = true
        savePrefs()
        syncWithAntigravityWindow(forcePlace: true)
    }

    @objc private func quitPet() {
        prefs.pausedByUser = true
        savePrefs()
        try? FileManager.default.removeItem(at: pidFile)
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - App Delegate & Entrypoint

func resolvePluginRootPath() -> String {
    if let arg = CommandLine.arguments.dropFirst().first, !arg.isEmpty {
        return arg
    }
    let exeURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
    // Binary lives at <pluginRoot>/pet/GeminiCatgirlPet
    return exeURL.deletingLastPathComponent().deletingLastPathComponent().path
}

@MainActor
final class PetAppDelegate: NSObject, NSApplicationDelegate {
    var controller: PetController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let pluginPath = resolvePluginRootPath()
        controller = PetController(pluginDir: URL(fileURLWithPath: pluginPath))
        controller.start()
    }
}

@main
struct GeminiCatgirlPetApp {
    @MainActor static var retainedDelegate: PetAppDelegate?
    static var lockFD: Int32 = -1

    static func main() {
        let pluginPath = resolvePluginRootPath()
        let runtimePath = pluginPath + "/pet/runtime"
        try? FileManager.default.createDirectory(atPath: runtimePath, withIntermediateDirectories: true)
        let lockPath = runtimePath + "/pet.lock"
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o644)
        if fd < 0 || flock(fd, LOCK_EX | LOCK_NB) != 0 {
            exit(0)
        }
        lockFD = fd

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = PetAppDelegate()
        retainedDelegate = delegate
        app.delegate = delegate
        withExtendedLifetime(delegate) {
            app.run()
        }
    }
}
