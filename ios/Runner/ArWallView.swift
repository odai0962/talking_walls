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

  /// رمشة + تضييق العيون وهو بيفكّر.
  var eyeClose: Float { return max(blink, 0.22 * think) }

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

/// جزء من الرسمة نفسها بيتحرك (عين أو تم): شبكة من صورة المرجع، والـ
/// overlay هو العتمة جوّا التم لما ينفتح.
private final class WarpPartNode {
  let spec: FacePartSpec
  let node: SCNNode
  let material: SCNMaterial
  let overlay: SCNNode?
  let overlayMaterial: SCNMaterial?

  init(spec: FacePartSpec, node: SCNNode, material: SCNMaterial, overlay: SCNNode?, overlayMaterial: SCNMaterial?) {
    self.spec = spec
    self.node = node
    self.material = material
    self.overlay = overlay
    self.overlayMaterial = overlayMaterial
  }
}

/// حيط انعرف بالكاميرا: عقدة الوجه وأجزاؤه وآخر نسخة من الـ anchor.
private final class AnchorEntry {
  let wallId: String
  let root: SCNNode
  let parts: [(spec: FacePartSpec, node: SCNNode)]
  let warps: [WarpPartNode]
  var anchor: ARImageAnchor
  var lastTracked: TimeInterval = 0

  init(wallId: String, root: SCNNode, parts: [(spec: FacePartSpec, node: SCNNode)], warps: [WarpPartNode], anchor: ARImageAnchor) {
    self.wallId = wallId
    self.root = root
    self.parts = parts
    self.warps = warps
    self.anchor = anchor
  }
}

/// شبكة التحريك: مكان كل نقطة (وين بتنرسم) ومن وين بتاخذ لونها بصورة المرجع.
private struct WarpMesh {
  var positions: [SCNVector3] = []
  var uv: [CGPoint] = []
  var mask: [CGPoint] = []
  var indices: [Int32] = []

  /// box: المنطقة كلها (u0, v0, u1, v1) عشان قناع الأطراف الناعمة.
  /// vertex(i, j) بيرجّع (u و v بالمصدر، u و v وين بتنرسم).
  mutating func addGrid(
    nx: Int, ny: Int, box: (Float, Float, Float, Float), width: Float, height: Float,
    vertex: (Int, Int) -> (Float, Float, Float, Float)
  ) {
    let start = Int32(positions.count)
    for j in 0...ny {
      for i in 0...nx {
        let (su, sv, ou, ov) = vertex(i, j)
        positions.append(SCNVector3((ou - 0.5) * width, -(ov - 0.5) * height, 0.003))
        uv.append(CGPoint(x: CGFloat(su), y: CGFloat(sv)))
        let mu = (su - box.0) / max(box.2 - box.0, 1e-6)
        let mv = (sv - box.1) / max(box.3 - box.1, 1e-6)
        mask.append(CGPoint(x: CGFloat(mu), y: CGFloat(mv)))
      }
    }
    let row = Int32(nx + 1)
    for j in 0..<ny {
      for i in 0..<nx {
        let a = start + Int32(j) * row + Int32(i)
        let b = a + 1
        let c = a + row
        let d = c + 1
        indices.append(contentsOf: [a, c, b, b, c, d])
      }
    }
  }

  func geometry() -> SCNGeometry {
    let sources = [
      SCNGeometrySource(vertices: positions),
      SCNGeometrySource(textureCoordinates: uv),
      SCNGeometrySource(textureCoordinates: mask),
    ]
    let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
    return SCNGeometry(sources: sources, elements: [element])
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
  private var refTextures: [String: UIImage] = [:]
  private let featherMask: UIImage? = ArWallView.makeFeatherMask()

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
      for part in wall.parts where !part.isWarp && partImages[part.asset] == nil {
        if let image = plugin.loadImage(part.asset) {
          partImages[part.asset] = image
        }
      }
      // الرسمة اللي بتتحرك بتنرسم من صورة المرجع نفسها
      if wall.parts.contains(where: { $0.isWarp }) {
        for spec in wall.images where refTextures[spec.asset] == nil {
          if let image = plugin.loadImage(spec.asset),
            let cg = ArWallView.cgImage(image, maxDim: 2048)
          {
            refTextures[spec.asset] = UIImage(cgImage: cg)
          }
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

    // الرسمة نفسها (عيون وتم بيتحركوا)، من صورة المرجع اللي انعرفت
    var warps: [WarpPartNode] = []
    let refIndex = Int(name.split(separator: "#").last ?? "") ?? 0
    if refIndex >= 0, refIndex < wall.images.count,
      let texture = refTextures[wall.images[refIndex].asset]
    {
      for (index, part) in wall.parts.enumerated() where part.isWarp {
        let material = SCNMaterial()
        material.diffuse.contents = texture
        material.diffuse.mipFilter = .linear
        material.diffuse.wrapS = .clamp
        material.diffuse.wrapT = .clamp
        material.transparent.contents = featherMask
        material.transparent.mappingChannel = 1
        material.transparencyMode = .aOne
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.writesToDepthBuffer = false
        material.readsFromDepthBuffer = false
        material.blendMode = .alpha
        let partNode = SCNNode()
        partNode.renderingOrder = 50 + index
        partNode.isHidden = true
        root.addChildNode(partNode)

        var overlay: SCNNode? = nil
        var overlayMaterial: SCNMaterial? = nil
        if part.kind == "mouth" {
          let dark = SCNMaterial()
          dark.diffuse.contents = UIColor(red: 0.10, green: 0.03, blue: 0.03, alpha: 1)
          dark.lightingModel = .constant
          dark.isDoubleSided = true
          dark.writesToDepthBuffer = false
          dark.readsFromDepthBuffer = false
          dark.blendMode = .alpha
          let o = SCNNode()
          o.renderingOrder = 70 + index
          o.isHidden = true
          root.addChildNode(o)
          overlay = o
          overlayMaterial = dark
        }
        warps.append(
          WarpPartNode(
            spec: part, node: partNode, material: material, overlay: overlay,
            overlayMaterial: overlayMaterial))
      }
    }

    var parts: [(spec: FacePartSpec, node: SCNNode)] = []
    for (index, part) in ArWallView.ordered(wall.parts.filter({ !$0.isWarp })).enumerated() {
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
      wallId: wallId, root: root, parts: parts, warps: warps, anchor: imageAnchor)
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

    for warp in entry.warps {
      layoutWarp(warp, width: width, height: height)
    }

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

  // MARK: الرسمة نفسها بتتحرك

  /// نفس معادلات أندرويد (WarpRenderer)، بس هون بنحرّك نقاط الشبكة نفسها
  /// وبناخذ الألوان من صورة المرجع. الشبكة بتبيّن بس وقت الحركة، وأطرافها
  /// ناعمة، فلما العين مفتوحة والتم مسكّر بتشوف الحيط الحقيقي من الكاميرا.
  private func layoutWarp(_ warp: WarpPartNode, width: Float, height: Float) {
    let a = animator
    let spec = warp.spec
    let amount = spec.kind == "eye" ? a.eyeClose : a.mouth
    let alpha = a.vis * a.face * min(1, amount * 5)
    if alpha <= 0.003 {
      warp.node.isHidden = true
      warp.overlay?.isHidden = true
      return
    }
    let x = Float(spec.x)
    let y = Float(spec.y)
    let w = Float(spec.w)
    let h = Float(spec.h)
    var mesh = WarpMesh()
    var gap = WarpMesh()

    if spec.kind == "eye" {
      let ea = w * 0.5
      let c = h * 0.5
      let top = y - 2.6 * c
      let lid = y - c
      let bottom = y + c
      let end = y + 1.6 * c
      let u0 = x - 1.5 * ea
      let u1 = x + 1.5 * ea
      let box = (u0, top, u1, end)
      let nx = 16
      func col(_ i: Int) -> Float { return u0 + (u1 - u0) * Float(i) / Float(nx) }
      func lidOut(_ u: Float) -> Float {
        let dx = (u - x) / ea
        let k = sqrt(max(0, 1 - dx * dx))
        return lid + 1.9 * c * amount * k
      }
      // فوق الجفن: الجلد بينزل مع الجفن
      mesh.addGrid(nx: nx, ny: 10, box: box, width: width, height: height) { i, j in
        let u = col(i)
        let t = Float(j) / 10
        return (u, top + (lid - top) * t, u, top + (lidOut(u) - top) * t)
      }
      // العين نفسها بتنضغط تحت الجفن
      mesh.addGrid(nx: nx, ny: 8, box: box, width: width, height: height) { i, j in
        let u = col(i)
        let t = Float(j) / 8
        let lo = lidOut(u)
        return (u, lid + (bottom - lid) * t, u, lo + (bottom - lo) * t)
      }
      mesh.addGrid(nx: nx, ny: 3, box: box, width: width, height: height) { i, j in
        let u = col(i)
        let v = bottom + (end - bottom) * Float(j) / 3
        return (u, v, u, v)
      }
    } else {
      let ma = w * 0.5
      let up = 1.2 * h
      let down = 3.0 * h
      let u0 = x - 1.35 * ma
      let u1 = x + 1.35 * ma
      let box = (u0, y - up, u1, y + down)
      let nx = 22
      func col(_ i: Int) -> Float { return u0 + (u1 - u0) * Float(i) / Float(nx) }
      func drop(_ u: Float) -> Float {
        let dx = (u - x) / (1.15 * ma)
        let k: Float = abs(dx) < 1 ? 0.5 * (1 + cos(Float.pi * dx)) : 0
        return amount * h * k
      }
      // الشفة الفوقانية بتطلع شوي
      mesh.addGrid(nx: nx, ny: 8, box: box, width: width, height: height) { i, j in
        let u = col(i)
        let t = Float(j) / 8
        let e = 0.25 * drop(u)
        return (u, (y - up) + up * t, u, (y - up) + (up - e) * t)
      }
      // جوّا التم: من النص الغامق بين الشفايف
      let inner: (Int, Int) -> (Float, Float, Float, Float) = { i, j in
        let u = col(i)
        let d = drop(u)
        let e = 0.25 * d
        let t = Float(j) / 2
        return (x + (u - x) * 0.15, y, u, (y - e) + (d + e) * t)
      }
      mesh.addGrid(nx: nx, ny: 2, box: box, width: width, height: height, vertex: inner)
      gap.addGrid(nx: nx, ny: 2, box: box, width: width, height: height, vertex: inner)
      // الشفة التحتانية والدقن بينزلوا
      mesh.addGrid(nx: nx, ny: 14, box: box, width: width, height: height) { i, j in
        let u = col(i)
        let t = Float(j) / 14
        let d = drop(u)
        return (u, y + down * t, u, y + d + (down - d) * t)
      }
    }

    let geometry = mesh.geometry()
    geometry.materials = [warp.material]
    warp.node.geometry = geometry
    warp.node.opacity = CGFloat(min(max(alpha, 0), 1))
    warp.node.isHidden = false

    if let overlay = warp.overlay, let dark = warp.overlayMaterial {
      let g = gap.geometry()
      g.materials = [dark]
      overlay.geometry = g
      overlay.opacity = CGFloat(min(max(alpha * 0.6, 0), 1))
      overlay.isHidden = false
    }
  }

  /// قناع بيخلّي أطراف الشبكة تذوب بالحيط (أبيض بالنص وشفاف عالأطراف).
  private static func makeFeatherMask() -> UIImage? {
    let size = 64
    var pixels = [UInt8](repeating: 0, count: size * size * 4)
    for y in 0..<size {
      for x in 0..<size {
        let s = (Float(x) + 0.5) / Float(size)
        let t = (Float(y) + 0.5) / Float(size)
        let edge = min(min(s, 1 - s), min(t, 1 - t))
        var v = min(max(edge / 0.2, 0), 1)
        v = v * v * (3 - 2 * v)
        let byte = UInt8(v * 255)
        let i = (y * size + x) * 4
        pixels[i] = byte
        pixels[i + 1] = byte
        pixels[i + 2] = byte
        pixels[i + 3] = byte
      }
    }
    guard let provider = CGDataProvider(data: Data(pixels) as CFData),
      let cg = CGImage(
        width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    else { return nil }
    return UIImage(cgImage: cg)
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
