import ARKit
import Flutter
import SceneKit
import UIKit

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

/// الرمش، نعومة حركة التم، ظهور واختفاء الوجه، وحركة إيد "بفكّر".
/// نفس منطق نسخة أندرويد بالضبط.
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

  private func approach(_ v: Float, _ target: Float, _ step: Float) -> Float {
    return v < target ? min(target, v + step) : max(target, v - step)
  }

  private func clamp01(_ v: Float) -> Float { return min(max(v, 0), 1) }

  func update(now: TimeInterval, state s: FaceValues) {
    let dt: Float = last == 0 ? 0 : Float(min(max(now - last, 0), 0.1))
    last = now
    time += dt
    vis = approach(vis, s.visible ? 1 : 0, dt * 5)
    face = clamp01(s.face)
    restore = clamp01(s.restore)
    mouth += (clamp01(s.mouth) - mouth) * min(1, dt * 22)
    think = approach(think, s.thinking ? 1 : 0, dt * 4)

    if nextBlink == 0 { nextBlink = now + Double.random(in: 1.5...5.0) }
    if blinkStart < 0 && now >= nextBlink { blinkStart = now }
    if blinkStart >= 0 {
      let t = Float((now - blinkStart) / 0.17)
      if t >= 1 {
        blink = 0
        blinkStart = -1
        if !secondBlink && Float.random(in: 0...1) < 0.2 {
          secondBlink = true
          nextBlink = now + 0.11
        } else {
          secondBlink = false
          nextBlink = now + Double.random(in: 1.8...6.0)
        }
      } else {
        blink = t < 0.5 ? t * 2 : (1 - t) * 2
      }
    }
  }
}

/// حيط انعرف بالكاميرا: عقدة الوجه وأجزاؤه وآخر نسخة من الـ anchor.
private final class AnchorEntry {
  let wallId: String
  let root: SCNNode
  let parts: [(spec: FacePartSpec, node: SCNNode)]
  var anchor: ARImageAnchor
  var lastTracked: TimeInterval = 0

  init(wallId: String, root: SCNNode, parts: [(spec: FacePartSpec, node: SCNNode)], anchor: ARImageAnchor) {
    self.wallId = wallId
    self.root = root
    self.parts = parts
    self.anchor = anchor
  }
}

/// شاشة الكاميرا: ARKit بيدوّر على صور المرجع، ولما يلاقي الحيط النشط
/// بنرسم فوقه العيون والتم كعقد SceneKit ملزوقة بالرسمة.
final class ArWallView: NSObject, FlutterPlatformView, ARSCNViewDelegate {
  private let sceneView: ARSCNView
  private weak var plugin: WallsNativePlugin?
  private var imageToWall: [String: String] = [:]
  private var referenceImages = Set<ARReferenceImage>()
  private var partImages: [String: UIImage] = [:]

  // بيتعدّلوا بس من خيط الرسم (SceneKit render queue)
  private var entries: [UUID: AnchorEntry] = [:]
  private var tracked: [String: Bool] = [:]
  private let animator = FaceAnimator()

  private let resetLock = NSLock()
  private var needsTrackingReset = false

  init(frame: CGRect, plugin: WallsNativePlugin?) {
    sceneView = ARSCNView(frame: frame)
    self.plugin = plugin
    super.init()
    sceneView.delegate = self
    sceneView.scene = SCNScene()
    sceneView.automaticallyUpdatesLighting = false
    sceneView.autoenablesDefaultLighting = false
    sceneView.rendersContinuously = true
    sceneView.preferredFramesPerSecond = 60
    sceneView.antialiasingMode = .multisampling4X
    sceneView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    plugin?.currentView = self
    loadPartImages()
    startSession()
  }

  deinit {
    sceneView.session.pause()
  }

  func view() -> UIView {
    return sceneView
  }

  // MARK: session

  private func loadPartImages() {
    guard let plugin = plugin else { return }
    for wall in plugin.walls {
      for part in wall.parts where partImages[part.asset] == nil {
        if let image = plugin.loadImage(part.asset) {
          partImages[part.asset] = image
        }
      }
    }
  }

  private func startSession() {
    guard let plugin = plugin else { return }
    let walls = plugin.walls
    // تجهيز صور المرجع بياخذ وقت، فبنعمله برا الخيط الرئيسي
    DispatchQueue.global(qos: .userInitiated).async { [weak self] in
      var refs = Set<ARReferenceImage>()
      var map: [String: String] = [:]
      for wall in walls {
        for (index, spec) in wall.images.enumerated() {
          guard let image = plugin.loadImage(spec.asset),
            let cg = ArWallView.cgImage(image, maxDim: 1280)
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
      DispatchQueue.main.async {
        guard let self = self else { return }
        self.imageToWall = map
        self.referenceImages = refs
        self.runSession(reset: true)
        plugin.sendEvent(["type": "ready", "images": refs.count])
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
    sceneView.session.run(config, options: options)
  }

  func restartTracking() {
    requestTrackingReset()
    runSession(reset: true)
  }

  private func requestTrackingReset() {
    resetLock.lock()
    needsTrackingReset = true
    resetLock.unlock()
  }

  private func consumeTrackingReset() -> Bool {
    resetLock.lock()
    defer { resetLock.unlock() }
    let value = needsTrackingReset
    needsTrackingReset = false
    return value
  }

  private static func cgImage(_ image: UIImage, maxDim: CGFloat) -> CGImage? {
    let size = image.size
    let largest = max(size.width, size.height)
    if largest <= maxDim, image.imageOrientation == .up, let cg = image.cgImage {
      return cg
    }
    let scale = min(1, maxDim / largest)
    let target = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(size: target, format: format)
    let out = renderer.image { _ in
      image.draw(in: CGRect(origin: .zero, size: target))
    }
    return out.cgImage
  }

  private static func ordered(_ parts: [FacePartSpec]) -> [FacePartSpec] {
    let order = ["restore": 0, "mouth": 1, "eye": 2, "hand": 3]
    return parts.enumerated().sorted { a, b in
      let oa = order[a.element.kind] ?? 4
      let ob = order[b.element.kind] ?? 4
      return oa == ob ? a.offset < b.offset : oa < ob
    }.map { $0.element }
  }

  // MARK: ARSCNViewDelegate (كلهم على خيط الرسم)

  func renderer(_ renderer: SCNSceneRenderer, nodeFor anchor: ARAnchor) -> SCNNode? {
    guard let imageAnchor = anchor as? ARImageAnchor,
      let name = imageAnchor.referenceImage.name,
      let wallId = imageToWall[name],
      let wall = plugin?.walls.first(where: { $0.id == wallId })
    else { return nil }

    let node = SCNNode()
    let root = SCNNode()
    // SCNPlane بمستوى XY، وصورة الـ anchor بمستوى XZ: بنلفّها لتنام على الحيط
    root.eulerAngles.x = -.pi / 2
    root.isHidden = true
    node.addChildNode(root)

    var parts: [(spec: FacePartSpec, node: SCNNode)] = []
    for (index, part) in ArWallView.ordered(wall.parts).enumerated() {
      guard let image = partImages[part.asset] else { continue }
      let plane = SCNPlane(width: 1, height: 1)
      let material = SCNMaterial()
      material.diffuse.contents = image
      material.diffuse.mipFilter = .linear
      material.lightingModel = .constant
      material.isDoubleSided = true
      material.writesToDepthBuffer = false
      material.readsFromDepthBuffer = false
      material.blendMode = .alpha
      plane.materials = [material]
      let partNode = SCNNode(geometry: plane)
      partNode.renderingOrder = 100 + index
      partNode.isHidden = true
      root.addChildNode(partNode)
      parts.append((spec: part, node: partNode))
    }
    entries[anchor.identifier] = AnchorEntry(
      wallId: wallId, root: root, parts: parts, anchor: imageAnchor)
    return node
  }

  func renderer(_ renderer: SCNSceneRenderer, didUpdate node: SCNNode, for anchor: ARAnchor) {
    guard let imageAnchor = anchor as? ARImageAnchor, let entry = entries[anchor.identifier]
    else { return }
    entry.anchor = imageAnchor
  }

  func renderer(_ renderer: SCNSceneRenderer, didRemove node: SCNNode, for anchor: ARAnchor) {
    entries.removeValue(forKey: anchor.identifier)
  }

  func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
    guard let plugin = plugin else { return }
    if consumeTrackingReset() {
      for (id, isTracked) in tracked where isTracked {
        plugin.sendEvent(["type": "tracking", "wall": id, "tracked": false])
      }
      tracked.removeAll()
    }

    let state = plugin.face.values
    animator.update(now: time, state: state)

    // مين من الحيطان شايفينه هلق
    var trackedNow: [String: Bool] = [:]
    for entry in entries.values where entry.anchor.isTracked {
      trackedNow[entry.wallId] = true
      entry.lastTracked = time
    }
    for wall in plugin.walls {
      let isTracked = trackedNow[wall.id] ?? false
      if (tracked[wall.id] ?? false) != isTracked {
        tracked[wall.id] = isTracked
        plugin.sendEvent(["type": "tracking", "wall": wall.id, "tracked": isTracked])
      }
    }

    // إذا للحيط أكثر من صورة مرجع، بنرسم الوجه على وحدة بس
    var chosen: AnchorEntry? = nil
    if let active = state.wallId {
      for entry in entries.values where entry.wallId == active {
        guard let current = chosen else {
          chosen = entry
          continue
        }
        if entry.anchor.isTracked != current.anchor.isTracked {
          if entry.anchor.isTracked { chosen = entry }
        } else if entry.lastTracked > current.lastTracked {
          chosen = entry
        }
      }
    }
    for entry in entries.values {
      let show = entry === chosen && animator.vis > 0.001
      entry.root.isHidden = !show
      if show { layout(entry) }
    }
  }

  private func layout(_ entry: AnchorEntry) {
    let size = entry.anchor.referenceImage.physicalSize
    let scale = entry.anchor.estimatedScaleFactor
    let width = Float(size.width * scale)
    let height = Float(size.height * scale)
    let a = animator

    for (spec, node) in entry.parts {
      var alpha = a.vis
      var cx = Float(spec.x - 0.5) * width
      var cy = Float(spec.y - 0.5) * height
      let w = Float(spec.w) * width
      var h = Float(spec.h) * height
      switch spec.kind {
      case "restore":
        alpha *= a.restore
      case "eye":
        alpha *= a.face
        h *= (1 - 0.92 * a.blink)
      case "mouth":
        alpha *= a.face
        h *= (0.12 + 0.88 * a.mouth)
      case "hand":
        alpha *= a.face * a.think
        cx += sin(a.time * 2 * Float.pi * 2.2) * 0.10 * w
        cy += sin(a.time * 2 * Float.pi * 4.4) * 0.05 * h
      default:
        alpha *= a.face
      }
      if alpha <= 0.003 || h <= 0 {
        node.isHidden = true
        continue
      }
      node.isHidden = false
      // y بالصورة لتحت، وبعقدة الوجه لفوق
      node.position = SCNVector3(cx, -cy, 0.002)
      node.scale = SCNVector3(spec.flipX ? -w : w, h, 1)
      node.opacity = CGFloat(min(max(alpha, 0), 1))
    }
  }

  // MARK: ARSessionObserver

  func session(_ session: ARSession, didFailWithError error: Error) {
    plugin?.sendError("session", error.localizedDescription)
  }

  func sessionWasInterrupted(_ session: ARSession) {
    requestTrackingReset()
  }

  func sessionInterruptionEnded(_ session: ARSession) {
    DispatchQueue.main.async { [weak self] in
      self?.restartTracking()
    }
  }
}
