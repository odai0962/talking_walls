import ARKit
import Flutter
import MetalKit
import UIKit
import simd

final class ArWallViewFactory: NSObject, FlutterPlatformViewFactory {
  private weak var plugin: WallsNativePlugin?

  init(plugin: WallsNativePlugin) {
    self.plugin = plugin
    super.init()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?)
    -> FlutterPlatformView
  {
    return ArWallView(frame: frame, plugin: plugin)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

/// الرمش، نعومة حركة التم، ظهور واختفاء الوجه، النظرة، وحركة الراس بالـ 3D.
/// نفس منطق نسخة أندرويد بالضبط (FaceAnimator بـ ArWallView.kt).
final class FaceAnimator {
  private var last: TimeInterval = 0
  private var nextBlink: TimeInterval = 0
  private var blinkStart: TimeInterval = -1
  private var secondBlink = false

  private(set) var vis: Float = 0
  private(set) var face: Float = 0
  private(set) var restore: Float = 0
  private(set) var mouth: Float = 0
  private(set) var think: Float = 0
  private(set) var blink: Float = 0
  private(set) var time: Float = 0

  // وين العيون بتطلّع (-1..1)
  private(set) var gazeX: Float = 0
  private(set) var gazeY: Float = 0
  private var gazeTargetX: Float = 0
  private var gazeTargetY: Float = 0
  private var nextGaze: TimeInterval = 0

  // للرسمة اللي بتطلع 3D: قديش طالعة (0 = مستوية تماماً)، والنفَس، وحركة الراس بالراديان
  private(set) var rise: Float = 0
  private(set) var breath: Float = 0
  private(set) var headPitch: Float = 0
  private(set) var headYaw: Float = 0
  private(set) var headRoll: Float = 0
  private var riseLinear: Float = 0
  private var lookDown: Float = 0

  /// قديش بيحكي هلق (0..1، ناعم)، وموجة اللمعة على الحروف حوالين تمه.
  private(set) var talk: Float = 0
  var glintPhase: Float { return (7 * time).truncatingRemainder(dividingBy: 2 * Float.pi) }

  private var viewer: Float = 0
  private var viewerUp: Float = 0

  /// الهوا بالحطة: موجة بتمشي، ومرة أقوى ومرة أخف.
  var windPhase: Float { return (1.5 * time).truncatingRemainder(dividingBy: 2 * Float.pi) }
  var gust: Float { return 0.7 + 0.3 * sin(0.37 * time) }
  private var glancing = false
  private var aside: Float = 0

  /// رمشة + تضييق العيون وهو بيفكّر.
  var eyeClose: Float { return max(blink, 0.22 * think) }

  private func approach(_ v: Float, _ target: Float, _ step: Float) -> Float {
    return v < target ? min(target, v + step) : max(target, v - step)
  }

  private func clamp(_ v: Float, _ low: Float, _ high: Float) -> Float { return min(max(v, low), high) }

  /// مكان الكاميرا بالنسبة لنص الرسمة، بالمتر: يمين، ولبرا.
  private(set) var eyeX: Float = 0
  private(set) var eyeOut: Float = 100

  /// من وين الشخص بيطلّع على الحيط، بالمتر من نص الرسمة: يمين، ولبرا، وتحت.
  func look(x: Float, out: Float, z: Float) {
    let side: Float = atan2(x, out)
    let down: Float = atan2(z, out)
    eyeX = x
    eyeOut = out
    viewer = clamp(side, -0.7, 0.7)
    viewerUp = clamp(down, -0.7, 0.7)
  }

  /// لما ينتقل لحيط تاني، بيبلّش من مستوي.
  func resetRelief() {
    riseLinear = 0
    rise = 0
    headYaw = 0
    lookDown = 0
  }

  /// relief: شكل الحيط إذا بيطلع 3D، أو nil.
  func update(now: TimeInterval, state s: FaceValues, relief: ReliefSpec?) {
    let dt: Float = last == 0 ? 0 : Float(min(max(now - last, 0), 0.1))
    last = now
    time += dt
    vis = approach(vis, s.visible ? 1 : 0, dt * 5)
    face = clamp(s.face, 0, 1)
    restore = clamp(s.restore, 0, 1)
    mouth += (clamp(s.mouth, 0, 1) - mouth) * min(1, dt * 22)
    think = approach(think, s.thinking ? 1 : 0, dt * 4)

    // النظرة: نقلات صغيرة كل كم ثانية، وبيطلّع لفوق وهو بيفكّر
    if now >= nextGaze {
      if Float.random(in: 0...1) < 0.4 {
        gazeTargetX = 0
        gazeTargetY = 0
      } else {
        gazeTargetX = Float.random(in: -0.6...0.6)
        gazeTargetY = Float.random(in: -0.3...0.3)
      }
      nextGaze = now + Double.random(in: 1.5...4.0)
      // وهو ساكت، كل شوي بيطلّع عاللي جنبه (الجمل)
      let quiet = talk < 0.1 && think <= 0 && (relief?.glance ?? 0) != 0
      glancing = !glancing && quiet && Float.random(in: 0...1) < 0.5
    }
    if talk > 0.3 || think > 0 { glancing = false }
    aside = glancing || s.glance ? (relief?.glance ?? 0) : 0
    // بالـ 3D العيون بتلحق الشخص وين ما راح، مع نقلات أصغر
    var lookX: Float = gazeTargetX
    var lookY: Float = gazeTargetY
    if let relief = relief {
      let follow: Float = relief.front + 1.2 * viewer + 0.35 * gazeTargetX
      lookX = aside != 0 ? aside : clamp(follow, -1, 1)
      lookY = clamp(0.6 * viewerUp + 0.35 * gazeTargetY, -1, 1)
    }
    let tx: Float = lookX * (1 - think) - 0.5 * think
    let ty: Float = lookY * (1 - think) - 0.9 * think
    gazeX += (tx - gazeX) * min(1, dt * 8)
    gazeY += (ty - gazeY) * min(1, dt * 8)

    updateBlink(now)
    if relief != nil { updateRelief(dt, awake: s.visible && s.face > 0.5) }
  }

  private func updateBlink(_ now: TimeInterval) {
    if nextBlink == 0 { nextBlink = now + Double.random(in: 1.5...5.0) }
    if blinkStart < 0 && now >= nextBlink { blinkStart = now }
    if blinkStart < 0 { return }
    let t = Float((now - blinkStart) / 0.17)
    if t < 1 {
      blink = t < 0.5 ? t * 2 : (1 - t) * 2
      return
    }
    blink = 0
    blinkStart = -1
    if !secondBlink && Float.random(in: 0...1) < 0.2 {
      secondBlink = true
      nextBlink = now + 0.11
    } else {
      secondBlink = false
      nextBlink = now + Double.random(in: 1.8...6.0)
    }
  }

  /// بيطلع بثانية ونص، وبيرجع أسرع. وعيونه وراسه بيلحقوا الشخص شوي.
  private func updateRelief(_ dt: Float, awake: Bool) {
    riseLinear = approach(riseLinear, awake ? 1 : 0, awake ? dt / 1.5 : dt / 0.7)
    rise = riseLinear * riseLinear * (3 - 2 * riseLinear)
    let talking: Float = mouth > 0.06 ? 1 : 0
    talk += (talking - talk) * min(1, dt * 3)
    breath = wave(0.05, 1.5)

    let nod: Float = wave(0.020, 5.1) + wave(0.012, 8.3, 1)
    // إذا الرسمة عالية والشخص تحت، الراس بينزل شوي لعنده
    let down: Float = 0.08 * viewerUp
    lookDown += (down - lookDown) * min(1, dt * 3)
    let still: Float = wave(0.012, 0.9) - 0.05 * think
    headPitch = still + talk * nod + lookDown
    let drift: Float = wave(0.014, 0.6, 0.7) + talk * wave(0.014, 2.3)
    let yaw: Float = drift + 0.10 * viewer + 0.05 * aside
    headYaw += (yaw - headYaw) * min(1, dt * 5)
    headRoll = wave(0.008, 0.5, 2) + talk * wave(0.008, 3.1)
  }

  private func wave(_ amount: Float, _ speed: Float, _ phase: Float = 0) -> Float {
    let angle: Float = speed * time + phase
    return amount * sin(angle)
  }
}

/// شاشة الكاميرا: ARKit بيعطينا صورة الكاميرا، و WallTracker بيعرف الحيط ومكانه من نفس
/// الصورة اللي رح تنعرض، وبنرسم فوقه الرسمة وهي طالعة وبتحكي. الرسم كله بـ WallRenderer (Metal).
/// كل إشي هون على الخيط الرئيسي، إلا تجهيز الملفات أول مرة.
final class ArWallView: NSObject, FlutterPlatformView, MTKViewDelegate, ARSessionDelegate {
  private let metalView: MTKView
  private let session = ARSession()
  private weak var plugin: WallsNativePlugin?
  private var renderer: WallRenderer?
  private var prepared = false
  private var tracked: [String: Bool] = [:]
  private let animator = FaceAnimator()

  // وين الحيط: المتعرّف، وآخر جواب منه
  private var tracker: WallTracker?
  private var trackerWalls: [WallSpec] = []
  private var shapes: [String: Float] = [:]  // طول صورة المرجع على عرضها
  private var seen: WallSpec?
  private var shown: String?
  private var frameTime: TimeInterval = 0
  private var reportedAt: TimeInterval = 0
  private var lastTurn: simd_float3x3?
  private var lens: [Float] = [1, 1, 0, 0]

  init(frame: CGRect, plugin: WallsNativePlugin?) {
    metalView = MTKView(frame: frame, device: MTLCreateSystemDefaultDevice())
    self.plugin = plugin
    super.init()
    metalView.colorPixelFormat = .bgra8Unorm
    metalView.depthStencilPixelFormat = .depth32Float
    metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
    metalView.preferredFramesPerSecond = 60
    metalView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    metalView.isOpaque = true
    session.delegate = self
    plugin?.currentView = self
    do {
      let made = try WallRenderer(view: metalView)
      if let problem = made.figureProblem {
        plugin?.sendWarning("تحريك الرسمة مش شغّال على هاد الجهاز: \(problem)")
      }
      renderer = made
    } catch {
      plugin?.sendError("gl", error.localizedDescription)
    }
    metalView.delegate = self
    prepare()
  }

  deinit {
    session.pause()
  }

  func view() -> UIView {
    return metalView
  }

  // MARK: session

  /// صور المرجع وملفات العمق بياخدوا وقت، فبنجهّزهم برا الخيط الرئيسي.
  /// الجلسة ما بتبلّش قبل ما يخلصوا، فما حدا بيقرأهم وهم عم يتجهّزوا.
  private func prepare() {
    guard let plugin = plugin, let renderer = renderer else { return }
    let walls = plugin.walls
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      let made = WallTracker()
      var ratios: [String: Float] = [:]
      var count = 0
      for (index, wall) in walls.enumerated() {
        for part in wall.parts where !part.isWarp {
          if let image = plugin.loadImage(part.asset), let cg = ArWallView.cgImage(image, maxDim: 1024, opaque: false) {
            renderer.loadSticker(part.asset, image: cg)
          }
        }
        if let relief = wall.relief, let data = plugin.loadData(relief.asset),
          !renderer.loadRelief(relief.asset, data: data)
        {
          plugin.sendWarning("ملف العمق \(relief.asset) مش مزبوط، الرسمة رح تضل مستوية")
        }
        if let statue = wall.statue {
          if let data = plugin.loadData(statue.views), made.add(wall: index, model: data) {
            count += 1
          } else {
            plugin.sendWarning("\(statue.views) مش مزبوط، فالكاميرا ما رح تعرف \(wall.id)")
          }
          if let data = plugin.loadData(statue.asset) {
            do {
              try renderer.loadStatue(statue.asset, data: data)
            } catch {
              plugin.sendWarning("تحريك المجسّم مش شغّال على هاد الجهاز: \(error.localizedDescription)")
            }
          }
        }
        for spec in wall.images {
          guard let image = plugin.loadImage(spec.asset),
            let cg = ArWallView.cgImage(image, maxDim: 1280, opaque: true)
          else { continue }
          if made.add(wall: index, picture: cg) {
            count += 1
            ratios[wall.id] = Float(cg.height) / Float(cg.width)
          } else {
            plugin.sendWarning("صورة المرجع \(spec.asset) ما فيها تفاصيل كفاية للتعرّف عليها")
          }
        }
      }
      let foundShapes = ratios
      let foundImages = count
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.shapes = foundShapes
        self.trackerWalls = walls
        self.tracker = made
        self.prepared = true
        self.runSession(reset: true)
        plugin.sendEvent(["type": "ready", "images": foundImages])
      }
    }
  }

  private func runSession(reset: Bool) {
    let config = ARWorldTrackingConfiguration()
    config.isAutoFocusEnabled = true
    config.planeDetection = []
    let options: ARSession.RunOptions = reset ? [.resetTracking, .removeExistingAnchors] : []
    session.run(config, options: options)
  }

  func restartTracking() {
    guard prepared else { return }
    forgetWalls()
    runSession(reset: true)
  }

  private func forgetWalls() {
    for (id, isTracked) in tracked where isTracked {
      plugin?.sendEvent(["type": "tracking", "wall": id, "tracked": false])
    }
    tracked.removeAll()
    seen = nil
    shown = nil
    lastTurn = nil
    frameTime = 0
    tracker?.reset()
  }

  private nonisolated static func cgImage(_ image: UIImage, maxDim: CGFloat, opaque: Bool) -> CGImage? {
    let size = image.size
    let largest = max(size.width, size.height)
    if largest <= maxDim, image.imageOrientation == .up, let cg = image.cgImage {
      return cg
    }
    let scale = min(1, maxDim / largest)
    let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = opaque
    let renderer = UIGraphicsImageRenderer(size: target, format: format)
    let out = renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
    return out.cgImage
  }

  // MARK: الرسم (MTKViewDelegate)

  func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

  func draw(in view: MTKView) {
    guard prepared, let plugin = plugin, let renderer = renderer, let tracker = tracker,
      let frame = session.currentFrame
    else { return }
    let now = frame.timestamp
    let fresh = frame.timestamp != frameTime
    look(frame, tracker: tracker)
    reportTracking(plugin, tracker: tracker)
    report(frame, plugin: plugin, tracker: tracker)

    let state = plugin.face.values
    var wall: WallSpec? = nil
    if let s = seen, s.id == state.wallId { wall = s }
    if wall == nil || wall?.id != shown {
      shown = wall?.id
      animator.resetRelief()
      renderer.statues?.forget()
    }
    if let wall = wall, wall.statue == nil { stand(wall, tracker.pose) }
    var shape: ReliefSpec? = nil
    if let relief = wall?.relief, renderer.hasRelief(relief.asset) { shape = relief }
    animator.update(now: now, state: state, relief: shape)

    let orientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
    if let statue = wall?.statue {
      var made: WallRenderer.Statue? = nil
      if let statues = renderer.statues, statues.has(statue.asset) {
        if fresh { statues.light(statue.asset, image: frame.capturedImage, lens: lens, pose: tracker.pose) }
        let onScreen = projection(frame, orientation: orientation, viewport: view.bounds.size)
        made = WallRenderer.Statue(
          asset: statue.asset, projection: onScreen, pose: tracker.pose, acts: state.acts, serial: state.serial)
      }
      renderer.draw(
        in: view, frame: frame, orientation: orientation, scene: nil, statue: made, animator: animator)
      return
    }
    var scene: WallRenderer.Scene? = nil
    if let wall = wall, animator.vis > 0.001 || animator.rise > 0 {
      let width = ArWallView.width(of: wall)
      let height: Float = width * (shapes[wall.id] ?? 1)
      let onScreen = projection(frame, orientation: orientation, viewport: view.bounds.size)
      let place = ArWallView.placement(tracker.pose, width: width)
      let part = SIMD4<Float>(tracker.part[0], tracker.part[1], tracker.part[2], tracker.part[3])
      scene = WallRenderer.Scene(
        mvp: simd_mul(onScreen, place), width: width, height: height, seen: part, wall: wall)
    }
    renderer.draw(in: view, frame: frame, orientation: orientation, scene: scene, animator: animator)
  }

  /// صورة الكاميرا للمتعرّف. الشاشة أسرع من الكاميرا، فكل صورة مرة وحدة.
  private func look(_ frame: ARFrame, tracker: WallTracker) {
    if frame.timestamp == frameTime { return }
    frameTime = frame.timestamp
    let k = frame.camera.intrinsics
    lens = [k.columns.0.x, k.columns.1.y, k.columns.2.x, k.columns.2.y]
    // قديش لفّ التلفون من آخر صورة: بيساعد إذا الحركة سريعة
    var turn: [Float]? = nil
    var tracking = false
    if case .normal = frame.camera.trackingState { tracking = true }
    if tracking {
      let m = frame.camera.transform
      let turned = simd_float3x3(
        SIMD3<Float>(m.columns.0.x, m.columns.0.y, m.columns.0.z),
        SIMD3<Float>(m.columns.1.x, m.columns.1.y, m.columns.1.z),
        SIMD3<Float>(m.columns.2.x, m.columns.2.y, m.columns.2.z))
      if let old = lastTurn { turn = ArWallView.difference(old, turned) }
      lastTurn = turned
    } else {
      lastTurn = nil
    }
    let index = tracker.look(frame.capturedImage, lens: lens, turn: turn)
    // العدسة زي ما الرسمة نفسها بتبيّنها: الصورة على شاشة انأخدت بعدسة تانية
    if index >= 0, tracker.pose[14] > 0 {
      lens[0] *= tracker.pose[14]
      lens[1] *= tracker.pose[14]
    }
    seen = trackerWalls.indices.contains(index) ? trackerWalls[index] : nil
  }

  /// من لفّة الكاميرا القديمة والجديدة (بمحاور ARKit) للفرق بمحاور الصورة (y لتحت، z لقدّام)، صف صف.
  private static func difference(_ old: simd_float3x3, _ now: simd_float3x3) -> [Float] {
    let d = simd_mul(now.transpose, old)
    let flip: [Float] = [1, -1, -1]
    var out = [Float](repeating: 0, count: 9)
    for row in 0..<3 {
      for column in 0..<3 {
        out[row * 3 + column] = d[column][row] * flip[row] * flip[column]
      }
    }
    return out
  }

  /// مين من الحيطان شايفينه هلق.
  private func reportTracking(_ plugin: WallsNativePlugin, tracker: WallTracker) {
    for wall in trackerWalls {
      let isTracked = seen?.id == wall.id && !tracker.guessing
      if (tracked[wall.id] ?? false) != isTracked {
        tracked[wall.id] = isTracked
        let who = isTracked ? facing(wall, tracker) : -1
        plugin.sendEvent(["type": "tracking", "wall": wall.id, "tracked": isTracked, "facing": who])
      }
    }
  }

  /// أي وحدة من بنات المجسّم قدّام الكاميرا، أو -1.
  private func facing(_ wall: WallSpec?, _ tracker: WallTracker) -> Int {
    guard let statue = wall?.statue, let statues = renderer?.statues else { return -1 }
    return statues.facing(statue.asset, pose: tracker.pose)
  }

  /// كل نص ثانية: شو الكاميرا شايفة، عشان الشاشة تعرف تساعد الشخص، وشاشة المطوّر تبيّن السبب.
  private func report(_ frame: ARFrame, plugin: WallsNativePlugin, tracker: WallTracker) {
    if frame.timestamp - reportedAt < 0.5 { return }
    reportedAt = frame.timestamp
    var reason = "none"
    if case .limited(.excessiveMotion) = frame.camera.trackingState { reason = "excessive_motion" }
    if let light = frame.lightEstimate, light.ambientIntensity < 80 { reason = "insufficient_light" }
    let near = Int(tracker.search[2])
    let nearId: String? = trackerWalls.indices.contains(near) ? trackerWalls[near].id : nil
    let event: [String: Any] = [
      "type": "status",
      "reason": reason,
      "wall": (seen?.id as Any?) ?? NSNull(),
      "facing": facing(seen, tracker),
      "share": Double(tracker.pose[12]),
      "matches": Int(tracker.search[0]),
      "fits": Int(tracker.search[1]),
      "near": (nearId as Any?) ?? NSNull(),
      "ms": Int(tracker.search[3]),
    ]
    plugin.sendEvent(event)
  }

  /// عرض الرسمة بالمتر. تقريبي: كل إشي بيكبر ويصغر معه، فالصورة على شاشة بتطلع مزبوطة كمان.
  private static func width(of wall: WallSpec) -> Float {
    let known = Float(wall.images.first?.widthMeters ?? 0)
    return known > 0 ? known : 3
  }

  /// وين الشخص واقف بالنسبة للحيط: x يمين، y لبرا، z لتحت.
  private func stand(_ wall: WallSpec, _ p: [Float]) {
    let width = ArWallView.width(of: wall)
    let x: Float = -(p[0] * p[3] + p[4] * p[7] + p[8] * p[11])
    let down: Float = -(p[1] * p[3] + p[5] * p[7] + p[9] * p[11])
    let into: Float = -(p[2] * p[3] + p[6] * p[7] + p[10] * p[11])
    animator.look(x: x * width, out: max(-into * width, 0.05), z: down * width)
  }

  /// من نقطة على الحيط (x يمين، y لبرا، z لتحت، بالمتر) لمحاور الكاميرا.
  private static func placement(_ p: [Float], width: Float) -> simd_float4x4 {
    let x = SIMD4<Float>(p[0], p[4], p[8], 0)
    let out = SIMD4<Float>(-p[2], -p[6], -p[10], 0)
    let down = SIMD4<Float>(p[1], p[5], p[9], 0)
    let at = SIMD4<Float>(p[3] * width, p[7] * width, p[11] * width, 1)
    return simd_float4x4(x, out, down, at)
  }

  /// من محاور الكاميرا للشاشة، بنفس القصّة اللي معروضة فيها صورة الكاميرا. العمق 0..1 (Metal).
  private func projection(_ frame: ARFrame, orientation: UIInterfaceOrientation, viewport: CGSize) -> simd_float4x4 {
    let t = frame.displayTransform(for: orientation, viewportSize: viewport)
    let size = frame.camera.imageResolution
    let w = Float(size.width)
    let h = Float(size.height)
    // بكسل بالصورة -> الشاشة (-1..1، y لفوق)
    let ax: Float = 2 * Float(t.a) / w
    let bx: Float = 2 * Float(t.c) / h
    let cx: Float = 2 * Float(t.tx) - 1
    let ay: Float = -2 * Float(t.b) / w
    let by: Float = -2 * Float(t.d) / h
    let cy: Float = 1 - 2 * Float(t.ty)
    let near: Float = 0.05
    let far: Float = 300
    let depth: Float = far / (far - near)
    let column0 = SIMD4<Float>(ax * lens[0], ay * lens[0], 0, 0)
    let column1 = SIMD4<Float>(bx * lens[1], by * lens[1], 0, 0)
    let middleX: Float = ax * lens[2] + bx * lens[3] + cx
    let middleY: Float = ay * lens[2] + by * lens[3] + cy
    let column2 = SIMD4<Float>(middleX, middleY, depth, 1)
    let column3 = SIMD4<Float>(0, 0, -near * depth, 0)
    return simd_float4x4(column0, column1, column2, column3)
  }

  // MARK: ARSessionObserver

  func session(_ session: ARSession, didFailWithError error: Error) {
    plugin?.sendError("session", error.localizedDescription)
  }

  func sessionWasInterrupted(_ session: ARSession) {
    forgetWalls()
  }

  func sessionInterruptionEnded(_ session: ARSession) {
    restartTracking()
  }
}
