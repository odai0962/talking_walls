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

/// شاشة الكاميرا: ARKit بيدوّر على صور المرجع، ولما يلاقي الحيط النشط بنرسم
/// فوقه الرسمة وهي طالعة وبتحكي. الرسم كله بـ WallRenderer (Metal).
/// كل إشي هون على الخيط الرئيسي، إلا تجهيز الملفات أول مرة.
final class ArWallView: NSObject, FlutterPlatformView, MTKViewDelegate, ARSessionDelegate {
  private let metalView: MTKView
  private let session = ARSession()
  private weak var plugin: WallsNativePlugin?
  private var renderer: WallRenderer?
  private var prepared = false
  private var imageToWall: [String: String] = [:]
  private var referenceImages = Set<ARReferenceImage>()
  private var lastTracked: [UUID: TimeInterval] = [:]
  private var tracked: [String: Bool] = [:]
  private let animator = FaceAnimator()

  // مكان الحيط بينعّم مع الوقت: بالـ 3D أي رجفة صغيرة بتبيّن
  private struct Steady {
    var anchor: UUID
    var wall: String
    var position: SIMD3<Float>
    var rotation: simd_quatf
    var width: Float
    var height: Float
    var time: TimeInterval
  }
  private var steady: Steady?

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
      var refs = Set<ARReferenceImage>()
      var map: [String: String] = [:]
      for wall in walls {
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
        for (index, spec) in wall.images.enumerated() {
          guard let image = plugin.loadImage(spec.asset),
            let cg = ArWallView.cgImage(image, maxDim: 1280, opaque: true)
          else { continue }
          let width = spec.widthMeters > 0 ? spec.widthMeters : 1.0
          let ref = ARReferenceImage(cg, orientation: .up, physicalWidth: width)
          let name = "\(wall.id)#\(index)"
          ref.name = name
          ref.validate { error in
            if let error = error {
              plugin.sendWarning(
                "صورة المرجع \(spec.asset) ممكن ما تنعرف منيح: \(error.localizedDescription)")
            }
          }
          refs.insert(ref)
          map[name] = wall.id
        }
      }
      let foundImages = refs
      let foundWalls = map
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.imageToWall = foundWalls
        self.referenceImages = foundImages
        self.prepared = true
        self.runSession(reset: true)
        plugin.sendEvent(["type": "ready", "images": foundImages.count])
      }
    }
  }

  private func runSession(reset: Bool) {
    let config = ARWorldTrackingConfiguration()
    config.detectionImages = referenceImages
    config.maximumNumberOfTrackedImages = 2
    config.automaticImageScaleEstimationEnabled = true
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
    lastTracked.removeAll()
    steady = nil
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
    guard prepared, let plugin = plugin, let renderer = renderer, let frame = session.currentFrame else { return }
    let anchors = frame.anchors.compactMap { $0 as? ARImageAnchor }
    let now = frame.timestamp
    reportTracking(anchors, now: now, plugin: plugin)

    let state = plugin.face.values
    let wall = plugin.walls.first { $0.id == state.wallId }
    let anchor = wall.flatMap { best(anchors, wall: $0.id) }
    if let wall = wall, let anchor = anchor {
      follow(anchor, wall: wall.id, camera: frame.camera.transform, now: now)
    } else {
      steady = nil
      animator.resetRelief()
    }
    var shape: ReliefSpec? = nil
    if steady != nil, let relief = wall?.relief, renderer.hasRelief(relief.asset) { shape = relief }
    animator.update(now: now, state: state, relief: shape)

    let orientation = view.window?.windowScene?.interfaceOrientation ?? .portrait
    var scene: WallRenderer.Scene? = nil
    if let wall = wall, let place = steady, animator.vis > 0.001 || animator.rise > 0 {
      var model = simd_float4x4(place.rotation)
      model.columns.3 = SIMD4<Float>(place.position, 1)
      let projection = frame.camera.projectionMatrix(
        for: orientation, viewportSize: view.bounds.size, zNear: 0.05, zFar: 300)
      let viewMatrix = frame.camera.viewMatrix(for: orientation)
      scene = WallRenderer.Scene(
        mvp: simd_mul(projection, simd_mul(viewMatrix, model)), width: place.width, height: place.height, wall: wall)
    }
    renderer.draw(in: view, frame: frame, orientation: orientation, scene: scene, animator: animator)
  }

  /// مين من الحيطان شايفينه هلق.
  private func reportTracking(_ anchors: [ARImageAnchor], now: TimeInterval, plugin: WallsNativePlugin) {
    var seen = Set<String>()
    for anchor in anchors where anchor.isTracked {
      lastTracked[anchor.identifier] = now
      if let name = anchor.referenceImage.name, let id = imageToWall[name] { seen.insert(id) }
    }
    for wall in plugin.walls {
      let isTracked = seen.contains(wall.id)
      if (tracked[wall.id] ?? false) != isTracked {
        tracked[wall.id] = isTracked
        plugin.sendEvent(["type": "tracking", "wall": wall.id, "tracked": isTracked])
      }
    }
  }

  /// إذا للحيط أكثر من صورة مرجع، بنرسم على وحدة بس: اللي شايفينها هلق، أو آخر وحدة.
  private func best(_ anchors: [ARImageAnchor], wall: String) -> ARImageAnchor? {
    let mine = anchors.filter { imageToWall[$0.referenceImage.name ?? ""] == wall }
    if let current = steady, let same = mine.first(where: { $0.identifier == current.anchor }), same.isTracked {
      return same
    }
    return mine.max { (lastTracked[$0.identifier] ?? 0) < (lastTracked[$1.identifier] ?? 0) }
  }

  private func follow(_ anchor: ARImageAnchor, wall: String, camera: simd_float4x4, now: TimeInterval) {
    let size = anchor.referenceImage.physicalSize
    let scale = anchor.estimatedScaleFactor
    let width = Float(size.width * scale)
    let height = Float(size.height * scale)
    let t = anchor.transform.columns.3
    let position = SIMD3<Float>(t.x, t.y, t.z)
    let rotation = simd_quatf(anchor.transform)

    if steady?.wall != wall { animator.resetRelief() }
    if var s = steady, s.wall == wall, s.anchor == anchor.identifier,
      simd_distance(s.position, position) < 0.12 * width,
      abs(simd_dot(s.rotation.vector, rotation.vector)) > 0.996
    {
      let dt = Float(min(max(now - s.time, 0), 0.1))
      let k: Float = min(1, dt * 6)
      s.position += (position - s.position) * k
      s.rotation = simd_slerp(s.rotation, rotation, k)
      s.width += (width - s.width) * k
      s.height += (height - s.height) * k
      s.time = now
      steady = s
    } else {
      // أول مرة، أو ARKit صحّح حاله كتير مرة وحدة: بننقل فوراً
      steady = Steady(
        anchor: anchor.identifier, wall: wall, position: position, rotation: rotation, width: width,
        height: height, time: now)
    }
    guard let s = steady else { return }
    // مكان الكاميرا بالنسبة للحيط: x يمين، y لبرا، z لتحت
    let c = camera.columns.3
    let eye = s.rotation.inverse.act(SIMD3<Float>(c.x, c.y, c.z) - s.position)
    let out = max(eye.y, 0.05)
    animator.look(x: eye.x, out: out, z: eye.z)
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
