import SpriteKit
import CoreMotion
import UIKit

final class GameScene: SKScene, SKPhysicsContactDelegate {

    // MARK: - Categories
    struct Cat {
        static let player: UInt32 = 1 << 0
        static let block:  UInt32 = 1 << 1
        static let edge:   UInt32 = 1 << 2
    }

    // MARK: - Nodes
    private let player = SKShapeNode(circleOfRadius: 20)
    private let scoreLabel = SKLabelNode(fontNamed: "Avenir-Heavy")
    private let levelLabel = SKLabelNode(fontNamed: "Avenir-Heavy")
    private let resetLabel = SKLabelNode(fontNamed: "Avenir-Heavy")
    private let helloLabel = SKLabelNode(fontNamed: "Avenir-Heavy")

    // Timer UI
    private let timerLabel = SKLabelNode(fontNamed: "Avenir-Heavy")

    // MARK: - Motion
    private let motion = CMMotionManager()

    // MARK: - State
    private var score = 0 {
        didSet { updateScoreAndCheckLevel() }
    }
    private var level = 1 {
        didSet { levelLabel.text = "Lv \(level)" }
    }
    private var nextLevelScore = 50

    private var playerName: String? {
        didSet { updateHello() }
    }

    // MARK: - Name Modal State
    private var pendingName: String = ""
    private weak var nameTextField: UITextField?

    private enum UIName {
        static let overlay = "nameOverlay"
        static let dialog  = "nameDialog"
        static let inputBG = "nameInputBG"
        static let input   = "nameInputLabel"
        static let ok      = "nameOK"
        static let cancel  = "nameCancel"
    }

    // MARK: - Block Types
    enum BlockKind: String, CaseIterable {
        case plus1 = "block+1"   // big / easy
        case plus2 = "block+2"   // small
        case plus5 = "block+5"   // tiny & moving
    }

    struct BlockSpec {
        let size: CGFloat
        let color: SKColor
        let points: Int
        let moves: Bool
    }

    private let baseSpecs: [BlockKind: BlockSpec] = [
        .plus1: BlockSpec(size: 20, color: .systemYellow,  points: 1, moves: false),
        .plus2: BlockSpec(size: 12, color: .systemTeal,    points: 2, moves: false),
        .plus5: BlockSpec(size: 10, color: .systemPink,    points: 5, moves: true)
    ]

    // MARK: - Segment Timer (dynamic by level)
    private var segmentEndTime: TimeInterval?
    private var pendingTimerReset = true

    private func timeLimitForCurrentLevel() -> TimeInterval {
        // Level 1: 120s, then -5s per level, min 40s
        let base: TimeInterval = 120
        let step: TimeInterval = 5
        let limit = base - step * TimeInterval(level - 1)
        return max(40, limit)
    }


    // MARK: - Lifecycle
    override func didMove(to view: SKView) {
        backgroundColor = .black

        // Physics
        physicsWorld.gravity = .zero
        physicsWorld.contactDelegate = self
        physicsBody = SKPhysicsBody(edgeLoopFrom: frame)
        physicsBody?.categoryBitMask = Cat.edge

        // Player
        player.fillColor = .white
        player.strokeColor = .clear
        player.position = CGPoint(x: frame.midX, y: frame.midY)
        player.physicsBody = SKPhysicsBody(circleOfRadius: 20)
        player.physicsBody?.allowsRotation = false
        player.physicsBody?.linearDamping = 0.6
        player.physicsBody?.friction = 0.0
        player.physicsBody?.categoryBitMask = Cat.player
        player.physicsBody?.contactTestBitMask = Cat.block
        addChild(player)

        // Score label (top-left)
        scoreLabel.fontSize = 28
        scoreLabel.horizontalAlignmentMode = .left
        scoreLabel.verticalAlignmentMode = .center
        scoreLabel.position = CGPoint(x: 20, y: size.height - 50)
        scoreLabel.zPosition = 100
        addChild(scoreLabel)
        score = 0

        // Level label (top-right)
        levelLabel.fontSize = 22
        levelLabel.horizontalAlignmentMode = .right
        levelLabel.verticalAlignmentMode = .center
        levelLabel.position = CGPoint(x: size.width - 20, y: size.height - 50)
        levelLabel.alpha = 0.9
        levelLabel.zPosition = 100
        addChild(levelLabel)
        level = 1
        nextLevelScore = 50

        // Hello label (top-center)
        helloLabel.fontSize = 20
        helloLabel.horizontalAlignmentMode = .center
        helloLabel.verticalAlignmentMode = .center
        helloLabel.position = CGPoint(x: size.width / 2, y: size.height - 50)
        helloLabel.alpha = 0.9
        helloLabel.zPosition = 100
        addChild(helloLabel)

        // Reset button (bottom-left)
        resetLabel.text = "↺ Reset"
        resetLabel.name = "resetButton"
        resetLabel.fontSize = 22
        resetLabel.horizontalAlignmentMode = .left
        resetLabel.verticalAlignmentMode = .center
        resetLabel.position = CGPoint(x: 20, y: 30)
        resetLabel.alpha = 0.95
        resetLabel.zPosition = 100
        addChild(resetLabel)

        // Timer label (bottom-center, hidden unless last 20s)
        timerLabel.fontSize = 22
        timerLabel.horizontalAlignmentMode = .center
        timerLabel.verticalAlignmentMode = .center
        timerLabel.position = CGPoint(x: size.width / 2, y: 30)
        timerLabel.alpha = 0.0
        timerLabel.zPosition = 100
        addChild(timerLabel)

        // Initial blocks (weighted)
        spawnInitialBlocks()

        // Motion
        startMotionUpdates()

        // Name: load or ask
        if let saved = UserDefaults.standard.string(forKey: "playerName") {
            playerName = saved
        } else {
            askForName()
        }

        // Kick off first segment on first update tick
        pendingTimerReset = true
    }

    override func willMove(from view: SKView) {
        hideKeyboardForName()
    }

    // MARK: - UI Helpers
    private func updateHello() {
        if let n = playerName, !n.isEmpty {
            helloLabel.text = "Hi, \(n)!"
        } else {
            helloLabel.text = "Hi there!"
        }
    }

    private func updateScoreAndCheckLevel() {
        scoreLabel.text = "⭐️ \(score)"
        // Level up when score crosses nextLevelScore (50, 100, 150, ...)
        while score >= nextLevelScore {
            levelUp()
            nextLevelScore += 50
        }
    }

    private func levelUp() {
        level += 1
        levelFlashBanner("LEVEL \(level)!")
        haptic(.medium)

        // Slightly increase difficulty each level
        spawnBlock(kind: .plus2)
        spawnBlock(kind: .plus5)
        for _ in 0..<2 { spawnBlock(kind: .plus1) }

        // Start a fresh timed segment for the next threshold
        pendingTimerReset = true
    }

    private func levelFlashBanner(_ text: String) {
        let lbl = SKLabelNode(fontNamed: "Avenir-Heavy")
        lbl.text = text
        lbl.fontSize = 36
        lbl.fontColor = .white
        lbl.alpha = 0.0
        lbl.position = CGPoint(x: size.width/2, y: size.height/2)
        lbl.zPosition = 400
        addChild(lbl)

        let fadeIn  = SKAction.fadeAlpha(to: 1.0, duration: 0.15)
        let scaleUp = SKAction.scale(to: 1.15, duration: 0.2)
        let hold    = SKAction.wait(forDuration: 0.6)
        let fadeOut = SKAction.fadeOut(withDuration: 0.3)
        let remove  = SKAction.removeFromParent()
        lbl.run(.sequence([.group([fadeIn, scaleUp]), hold, fadeOut, remove]))
    }

    private func timesUpBanner() {
        let lbl = SKLabelNode(fontNamed: "Avenir-Heavy")
        lbl.text = "⏰ Time’s up!"
        lbl.fontSize = 32
        lbl.fontColor = .white
        lbl.alpha = 0.0
        lbl.position = CGPoint(x: size.width/2, y: size.height/2)
        lbl.zPosition = 400
        addChild(lbl)

        let fadeIn  = SKAction.fadeAlpha(to: 1.0, duration: 0.12)
        let hold    = SKAction.wait(forDuration: 0.5)
        let fadeOut = SKAction.fadeOut(withDuration: 0.35)
        let remove  = SKAction.removeFromParent()
        lbl.run(.sequence([fadeIn, hold, fadeOut, remove]))
    }

    // MARK: - Name Modal
    private func askForName() {
        let overlay = SKShapeNode(rectOf: CGSize(width: size.width, height: size.height))
        overlay.fillColor = SKColor.black.withAlphaComponent(0.6)
        overlay.strokeColor = .clear
        overlay.position = CGPoint(x: size.width/2, y: size.height/2)
        overlay.zPosition = 200
        overlay.name = UIName.overlay
        addChild(overlay)

        let dialogW = size.width * 0.82
        let dialogH: CGFloat = 220
        let dialog = SKShapeNode(rectOf: CGSize(width: dialogW, height: dialogH), cornerRadius: 18)
        dialog.fillColor = SKColor(red: 0.96, green: 0.93, blue: 0.84, alpha: 1.0)
        dialog.strokeColor = SKColor(white: 0, alpha: 0.08)
        dialog.lineWidth = 2
        dialog.position = CGPoint(x: size.width/2, y: size.height/2)
        dialog.zPosition = 201
        dialog.name = UIName.dialog
        addChild(dialog)

        let title = SKLabelNode(fontNamed: "Avenir-Heavy")
        title.text = "What’s your name?"
        title.fontSize = 22
        title.fontColor = .black
        title.verticalAlignmentMode = .center
        title.position = CGPoint(x: 0, y: dialogH/2 - 52)
        title.zPosition = 202
        dialog.addChild(title)

        let inputBG = SKShapeNode(rectOf: CGSize(width: dialogW - 40, height: 44), cornerRadius: 8)
        inputBG.fillColor = .white
        inputBG.strokeColor = SKColor(white: 0, alpha: 0.15)
        inputBG.lineWidth = 1.5
        inputBG.position = CGPoint(x: 0, y: 22)
        inputBG.zPosition = 202
        inputBG.name = UIName.inputBG
        dialog.addChild(inputBG)

        let inputLabel = SKLabelNode(fontNamed: "Avenir-Heavy")
        inputLabel.text = ""
        inputLabel.fontSize = 20
        inputLabel.fontColor = .black
        inputLabel.verticalAlignmentMode = .center
        inputLabel.horizontalAlignmentMode = .left
        inputLabel.position = CGPoint(x: -(dialogW - 40)/2 + 12, y: 0)
        inputLabel.name = UIName.input
        inputLabel.zPosition = 203
        inputBG.addChild(inputLabel)

        func makeButton(_ text: String, name: String, x: CGFloat) -> SKNode {
            let w: CGFloat = 110, h: CGFloat = 40
            let btn = SKShapeNode(rectOf: CGSize(width: w, height: h), cornerRadius: 10)
            btn.fillColor = (name == UIName.ok) ? .systemBlue : SKColor(white: 0.88, alpha: 1)
            btn.strokeColor = SKColor(white: 0, alpha: 0.12)
            btn.position = CGPoint(x: x, y: -dialogH/2 + 56)
            btn.zPosition = 202
            btn.name = name

            let lbl = SKLabelNode(fontNamed: "Avenir-Heavy")
            lbl.text = text
            lbl.fontSize = 18
            lbl.verticalAlignmentMode = .center
            lbl.fontColor = (name == UIName.ok) ? .white : .black
            lbl.name = name
            btn.addChild(lbl)
            return btn
        }

        dialog.addChild(makeButton("Cancel", name: UIName.cancel, x: -70))
        dialog.addChild(makeButton("OK",     name: UIName.ok,     x:  70))

        pendingName = ""
        showKeyboardForName()
    }

    private func showKeyboardForName() {
        guard let skView = self.view else { return }
        let tf = UITextField(frame: .zero)
        tf.autocapitalizationType = .words
        tf.autocorrectionType = .no
        tf.spellCheckingType = .no
        tf.returnKeyType = .done
        tf.textColor = .clear
        tf.tintColor = .clear
        tf.backgroundColor = .clear
        tf.isHidden = true
        tf.addTarget(self, action: #selector(nameTextChanged(_:)), for: .editingChanged)
        skView.addSubview(tf)
        nameTextField = tf
        tf.becomeFirstResponder()
    }

    @objc private func nameTextChanged(_ sender: UITextField) {
        pendingName = sender.text ?? ""
        if let label = childNode(withName: "//\(UIName.input)") as? SKLabelNode {
            label.text = pendingName
        }
    }

    private func hideKeyboardForName() {
        nameTextField?.resignFirstResponder()
        nameTextField?.removeFromSuperview()
        nameTextField = nil
    }

    // MARK: - Blocks & Difficulty
    private func spawnInitialBlocks() {
        // Level 1 base: 6 x +1, 3 x +2, 1 x +5
        for _ in 0..<6 { spawnBlock(kind: .plus1) }
        for _ in 0..<3 { spawnBlock(kind: .plus2) }
        for _ in 0..<1 { spawnBlock(kind: .plus5) }
    }

    private func randomPoint(avoid radius: CGFloat) -> CGPoint {
        var p: CGPoint
        repeat {
            p = CGPoint(x: CGFloat.random(in: 30...(frame.width-30)),
                        y: CGFloat.random(in: 30...(frame.height-30)))
        } while hypot(p.x - player.position.x, p.y - player.position.y) < radius
        return p
    }

    @discardableResult
    private func spawnBlock(kind: BlockKind) -> SKNode {
        let base = baseSpecs[kind]!

        // Shrink blocks a tiny bit each level (min clamp)
        let shrinkPerLevel: CGFloat = 0.8
        let shrink = max(0, CGFloat(level - 1)) * shrinkPerLevel
        let size = max(8, base.size - shrink)

        let node = SKShapeNode(rectOf: CGSize(width: size, height: size), cornerRadius: 4)
        node.fillColor = base.color
        node.strokeColor = .clear
        node.name = kind.rawValue

        node.position = randomPoint(avoid: 100)

        node.physicsBody = SKPhysicsBody(rectangleOf: CGSize(width: size, height: size))
        node.physicsBody?.isDynamic = false
        node.physicsBody?.categoryBitMask = Cat.block

        // store point value in userData
        node.userData = ["points": base.points]

        addChild(node)

        if base.moves {
            // +5 wander speed increases with level
            let speed = 160 + CGFloat(level - 1) * 20
            node.run(makeWanderAction(speed: speed))
        }
        return node
    }

    private func makeWanderAction(speed: CGFloat) -> SKAction {
        let moveOne: () -> SKAction = {
            let dest = self.randomPoint(avoid: 40)
            let distance = hypot(dest.x - (self.player.position.x),
                                 dest.y - (self.player.position.y))
            let duration = TimeInterval(distance / speed)
            let move = SKAction.move(to: dest, duration: max(0.35, duration))
            move.timingMode = .easeInEaseOut
            return move
        }
        let sequence = SKAction.sequence([
            moveOne(),
            SKAction.wait(forDuration: 0.35)
        ])
        return SKAction.repeatForever(sequence)
    }

    // MARK: - Contact
    func didBegin(_ contact: SKPhysicsContact) {
        let a = contact.bodyA.node
        let b = contact.bodyB.node
        guard let block = ([a, b].first { $0?.name?.hasPrefix("block") == true }) ?? nil else { return }

        let points = (block.userData?["points"] as? Int) ?? 1
        score += points
        popText("+\(points)", at: block.position, color: .white)

        block.removeAllActions()
        block.removeFromParent()

        haptic()

        // Weighted respawn each pickup (keeps variety)
        let r = Double.random(in: 0...1)
        let kind: BlockKind = r < 0.6 ? .plus1 : (r < 0.9 ? .plus2 : .plus5)
        spawnBlock(kind: kind)
    }

    // Floating score text
    private func popText(_ text: String, at p: CGPoint, color: SKColor) {
        let lbl = SKLabelNode(fontNamed: "Avenir-Heavy")
        lbl.text = text
        lbl.fontSize = 18
        lbl.fontColor = color
        lbl.position = p
        lbl.zPosition = 300
        addChild(lbl)

        let rise = SKAction.moveBy(x: 0, y: 24, duration: 0.5)
        let fade = SKAction.fadeOut(withDuration: 0.5)
        lbl.run(.sequence([.group([rise, fade]), .removeFromParent()]))
    }

    // MARK: - Reset
    private func resetGame() {
        // Remove all blocks
        enumerateChildNodes(withName: "block*") { node, _ in node.removeFromParent() }

        // Reset score & UI
        score = 0
        level = 1
        nextLevelScore = 50
        updateHello()

        // Reset physics & player position/velocity
        physicsWorld.gravity = .zero
        player.position = CGPoint(x: frame.midX, y: frame.midY)
        player.physicsBody?.velocity = .zero
        player.physicsBody?.angularVelocity = 0

        // Spawn fresh set
        spawnInitialBlocks()

        // Timer reset
        pendingTimerReset = true
        segmentEndTime = nil
        timerLabel.alpha = 0.0

        haptic()
    }

    // MARK: - Motion
    private func startMotionUpdates() {
        guard motion.isAccelerometerAvailable || motion.isDeviceMotionAvailable else { return }

        if motion.isDeviceMotionAvailable {
            motion.deviceMotionUpdateInterval = 1.0 / 60.0
            motion.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
                guard let self, let g = motion?.gravity else { return }
                let factor = CGFloat(9.8)
                self.physicsWorld.gravity = CGVector(dx: g.x * factor, dy: g.y * factor)
            }
        } else {
            motion.accelerometerUpdateInterval = 1.0 / 60.0
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let self, let a = data?.acceleration else { return }
                let factor = CGFloat(9.8)
                self.physicsWorld.gravity = CGVector(dx: a.x * factor, dy: a.y * factor)
            }
        }
    }

    // MARK: - Haptics
    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: style).impactOccurred()
        #endif
    }

    // MARK: - Touches
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = touches.first else { return }
        let p = t.location(in: self)
        let node = atPoint(p)

        // Reset button
        if node.name == "resetButton" || node.parent?.name == "resetButton" {
            resetGame()
            return
        }

        // Name dialog taps
        switch node.name ?? "" {
        case UIName.ok:
            let cleaned = pendingName.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleaned.isEmpty {
                UserDefaults.standard.set(cleaned, forKey: "playerName")
                playerName = cleaned
            }
            fallthrough
        case UIName.cancel:
            hideKeyboardForName()
            if let overlay = childNode(withName: UIName.overlay) { overlay.removeFromParent() }
            if let dialog  = childNode(withName: UIName.dialog)  { dialog.removeFromParent() }
            return

        case UIName.inputBG, UIName.input:
            if nameTextField == nil { showKeyboardForName() }
            return

        default:
            break
        }

        // Normal gameplay tap (nudge)
        let dir = CGVector(dx: (p.x - player.position.x) * 0.02,
                           dy: (p.y - player.position.y) * 0.02)
        player.physicsBody?.applyImpulse(dir)
    }

    // MARK: - Segment Timer Logic
    override func update(_ currentTime: TimeInterval) {
        super.update(currentTime)

        // Start or restart a segment when flagged
        if pendingTimerReset {
            segmentEndTime = currentTime + timeLimitForCurrentLevel()
            pendingTimerReset = false
        }

        guard let end = segmentEndTime else { return }

        // Remaining time
        var remaining = end - currentTime
        if remaining < 0 { remaining = 0 }

        // Show countdown only in the last 20s
        if remaining <= 20 {
            timerLabel.alpha = 1.0
            timerLabel.text = "⏳ \(Int(ceil(remaining)))s"
        } else {
            timerLabel.alpha = 0.0
        }

        // Time up
        if remaining <= 0 {
            // If we didn't reach the current target threshold, fail this segment
            if score < nextLevelScore {
                // Only reset the score (keep level/blocks)
                score = 0
                // Make the next target 50 again from zero
                nextLevelScore = 50
                timesUpBanner()
                haptic(.heavy)
            }
            // Start the next segment window
            pendingTimerReset = true
        }
    }
}
