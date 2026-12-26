import ARKit
import CoreVideo
import Metal
import MetalKit
import UIKit
import simd

/// شكل الرسمة الـ 3D من ملف ‎.relief (بيطلع من tools/prepare_wall.py، والصيغة
/// مكتوبة فيه). نفس القراءة بـ ReliefRenderer.kt على أندرويد.
private struct ReliefMesh {
  /// لكل نقطة 11 رقم: u v، وقديش السلك مغطّيها | عمق، راس، ظل، ضو | تعبئة u v، ومن وين لونها مكان السلك (TWR2)
  var vertices: [Float]
  var indices: [UInt16]
  var mask: [UInt8]
  var maskWidth: Int
  var maskHeight: Int

  /// رسمة مستوية: مربّع واحد بلا عمق (عيونها وتمها بس بيتحركوا).
  static let flat = ReliefMesh(
    vertices: [
      0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0,
      1, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    ],
    indices: [0, 2, 1, 1, 2, 3], mask: [255], maskWidth: 1, maskHeight: 1)

  init(vertices: [Float], indices: [UInt16], mask: [UInt8], maskWidth: Int, maskHeight: Int) {
    self.vertices = vertices
    self.indices = indices
    self.mask = mask
    self.maskWidth = maskWidth
    self.maskHeight = maskHeight
  }

  init?(data: Data) {
    let b = [UInt8](data)
    guard b.count > 12, b[0] == 0x54, b[1] == 0x57, b[2] == 0x52, b[3] == 0x31 || b[3] == 0x32 else { return nil }  // TWR1 / TWR2
    let mends = b[3] == 0x32
    func u16(_ at: Int) -> Int { return Int(b[at]) | (Int(b[at + 1]) << 8) }
    func i16(_ at: Int) -> Float {
      return Float(Int16(bitPattern: UInt16(b[at]) | (UInt16(b[at + 1]) << 8)))
    }
    let nx = u16(4)
    let ny = u16(6)
    let mw = u16(8)
    let mh = u16(10)
    let n = nx * ny
    guard nx > 1, ny > 1, n < 65536, b.count == 12 + (mends ? 14 : 9) * n + mw * mh else { return nil }
    let depth = 12
    let fillU = depth + 2 * n
    let fillV = fillU + 2 * n
    let head = fillV + 2 * n
    let shadow = head + n
    let light = shadow + n
    let mendU = light + n
    let mendV = mendU + 2 * n
    let mend = mendV + 2 * n
    let maskAt = mends ? mend + n : mendU

    var v: [Float] = []
    v.reserveCapacity(n * 11)
    for i in 0..<n {
      v.append(Float(i % nx) / Float(nx - 1))
      v.append(Float(i / nx) / Float(ny - 1))
      v.append(mends ? Float(b[mend + i]) / 255 : 0)
      v.append(Float(u16(depth + 2 * i)) / 65535)
      v.append(Float(b[head + i]) / 255)
      v.append(Float(b[shadow + i]) / 255)
      v.append(Float(Int8(bitPattern: b[light + i])) / 127)
      v.append(i16(fillU + 2 * i) / 65535)
      v.append(i16(fillV + 2 * i) / 65535)
      v.append(mends ? i16(mendU + 2 * i) / 65535 : 0)
      v.append(mends ? i16(mendV + 2 * i) / 65535 : 0)
    }
    var idx: [UInt16] = []
    idx.reserveCapacity((nx - 1) * (ny - 1) * 6)
    for j in 0..<(ny - 1) {
      for i in 0..<(nx - 1) {
        let a = j * nx + i
        for k in [a, a + nx, a + 1, a + 1, a + nx, a + nx + 1] {
          idx.append(UInt16(k))
        }
      }
    }
    vertices = v
    indices = idx
    mask = Array(b[maskAt..<(maskAt + mw * mh)])
    maskWidth = mw
    maskHeight = mh
  }
}

/// شبكة مرفوعة على كرت الشاشة.
private struct LoadedMesh {
  let vertices: MTLBuffer
  let indices: MTLBuffer
  let indexCount: Int
  let mask: MTLTexture
}

// نفس ترتيب البلوكات بـ WallShaders (كل قيمة 16 بايت أو مضاعفاتها)
private struct FigureV {
  var mvp: simd_float4x4
  var headRot: simd_float4x4
  var size: SIMD4<Float>
  var move: SIMD4<Float>
  var neck: SIMD4<Float>
  var seen: SIMD4<Float>
}

private struct FigureF {
  var mvp: simd_float4x4
  var ndcToUv: simd_float4x4
  var size: SIMD4<Float>
  var move: SIMD4<Float>
  var eyeA: SIMD4<Float>
  var eyeB: SIMD4<Float>
  var mouth: SIMD4<Float>
  var tilt: SIMD4<Float>
  var face: SIMD4<Float>
  var glint: SIMD4<Float>
  var irisA: SIMD4<Float>
  var irisB: SIMD4<Float>
}

private struct StickerV {
  var mvp: simd_float4x4
  var look: SIMD4<Float>
}

/// بيرسم فريم كامل: الكاميرا، الرسمة وهي طالعة من الحيط، والصور اللي فوقها.
///
/// كله Metal وبنفس الـ shader تبع أندرويد (WallShaders.swift بينكتب لحاله منه)،
/// فالكاميرا والرسمة نفس الألوان بالزبط وما بيبيّن أي حد بينهم.
final class WallRenderer {
  struct Scene {
    /// من إحداثيات الحيط (x يمين، y لبرا، z لتحت) للشاشة.
    var mvp: simd_float4x4
    var width: Float
    var height: Float
    /// وين بتخلص الرسمة إذا الصورة مقصوصة (WallTracker.part).
    var seen: SIMD4<Float>
    var wall: WallSpec
  }

  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let cameraPipeline: MTLRenderPipelineState
  private let figurePipeline: MTLRenderPipelineState?
  private let stickerPipeline: MTLRenderPipelineState
  /// إذا تحريك الرسمة ما اشتغل على هاد الجهاز: السبب. الكاميرا والصوت بيضلوا شغّالين.
  let figureProblem: String?
  private let depthOff: MTLDepthStencilState
  private let depthOn: MTLDepthStencilState
  private let sampler: MTLSamplerState
  private let flat: LoadedMesh
  private var textureCache: CVMetalTextureCache?
  private var meshes: [String: LoadedMesh] = [:]
  private var stickers: [String: MTLTexture] = [:]
  /// بنات النافورة. فاضي = ما في مجسّم، أو الجهاز ما قدر عليه.
  private(set) var statues: StatueRenderer?

  init(view: MTKView) throws {
    guard let device = view.device, let queue = device.makeCommandQueue() else {
      throw WallRendererError.unavailable("Metal مش شغّال على هاد الجهاز")
    }
    self.device = device
    self.queue = queue

    func pipeline(_ name: String, _ vertex: String, _ fragment: String, strides: [(MTLVertexFormat, Int)], stride: Int, blend: Bool)
      throws -> MTLRenderPipelineState
    {
      let vs = try device.makeLibrary(source: vertex, options: nil)
      let fs = try device.makeLibrary(source: fragment, options: nil)
      let d = MTLRenderPipelineDescriptor()
      d.label = name
      d.vertexFunction = vs.makeFunction(name: "\(name)_vertex_main")
      d.fragmentFunction = fs.makeFunction(name: "\(name)_fragment_main")
      let layout = MTLVertexDescriptor()
      for (i, item) in strides.enumerated() {
        layout.attributes[i].format = item.0
        layout.attributes[i].offset = item.1
        layout.attributes[i].bufferIndex = WallRenderer.vertexSlot
      }
      layout.layouts[WallRenderer.vertexSlot].stride = stride
      d.vertexDescriptor = layout
      d.depthAttachmentPixelFormat = view.depthStencilPixelFormat
      let color = d.colorAttachments[0]!
      color.pixelFormat = view.colorPixelFormat
      if blend {
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.sourceAlphaBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      }
      return try device.makeRenderPipelineState(descriptor: d)
    }
    cameraPipeline = try pipeline(
      "camera", WallShaders.cameraVertex, WallShaders.cameraFragment, strides: [(.float2, 0)], stride: 8, blend: false)
    stickerPipeline = try pipeline(
      "sticker", WallShaders.stickerVertex, WallShaders.stickerFragment, strides: [(.float2, 0)], stride: 8, blend: true)
    var figure: MTLRenderPipelineState? = nil
    var problem: String? = nil
    do {
      figure = try pipeline(
        "figure", WallShaders.figureVertex, WallShaders.figureFragment,
        strides: [(.float3, 0), (.float4, 12), (.float4, 28)], stride: 44, blend: true)
    } catch {
      problem = error.localizedDescription
    }
    figurePipeline = figure
    figureProblem = problem

    let off = MTLDepthStencilDescriptor()
    off.depthCompareFunction = .always
    off.isDepthWriteEnabled = false
    let on = MTLDepthStencilDescriptor()
    on.depthCompareFunction = .lessEqual
    on.isDepthWriteEnabled = true
    let s = MTLSamplerDescriptor()
    s.minFilter = .linear
    s.magFilter = .linear
    s.mipFilter = .linear
    s.sAddressMode = .clampToEdge
    s.tAddressMode = .clampToEdge
    guard let depthOff = device.makeDepthStencilState(descriptor: off),
      let depthOn = device.makeDepthStencilState(descriptor: on),
      let sampler = device.makeSamplerState(descriptor: s),
      let flat = WallRenderer.upload(ReliefMesh.flat, device: device)
    else {
      throw WallRendererError.unavailable("ما قدرت أجهّز الرسم")
    }
    self.depthOff = depthOff
    self.depthOn = depthOn
    self.sampler = sampler
    self.flat = flat
    CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, device, nil, &textureCache)
  }

  private static let vertexSlot = 1

  // MARK: تجهيز الملفات

  /// بيرجّع false إذا الملف مش مزبوط (بتضل الرسمة مستوية وبتتحرك).
  func loadRelief(_ asset: String, data: Data) -> Bool {
    guard let mesh = ReliefMesh(data: data), let loaded = WallRenderer.upload(mesh, device: device) else { return false }
    meshes[asset] = loaded
    return true
  }

  func hasRelief(_ asset: String) -> Bool { return figurePipeline != nil && meshes[asset] != nil }

  private static func upload(_ mesh: ReliefMesh, device: MTLDevice) -> LoadedMesh? {
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .r8Unorm, width: mesh.maskWidth, height: mesh.maskHeight, mipmapped: false)
    d.usage = .shaderRead
    guard
      let v = device.makeBuffer(
        bytes: mesh.vertices, length: mesh.vertices.count * MemoryLayout<Float>.stride, options: .storageModeShared),
      let i = device.makeBuffer(
        bytes: mesh.indices, length: mesh.indices.count * MemoryLayout<UInt16>.stride, options: .storageModeShared),
      let mask = device.makeTexture(descriptor: d)
    else { return nil }
    mask.replace(
      region: MTLRegionMake2D(0, 0, mesh.maskWidth, mesh.maskHeight), mipmapLevel: 0,
      withBytes: mesh.mask, bytesPerRow: mesh.maskWidth)
    return LoadedMesh(vertices: v, indices: i, indexCount: mesh.indices.count, mask: mask)
  }

  func loadSticker(_ asset: String, image: CGImage) {
    let w = image.width
    let h = image.height
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let context = CGContext(
        data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return }
    context.clear(CGRect(x: 0, y: 0, width: w, height: h))
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: true)
    d.usage = .shaderRead
    guard let pixels = context.data, let texture = device.makeTexture(descriptor: d) else { return }
    texture.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: pixels, bytesPerRow: w * 4)
    if texture.mipmapLevelCount > 1, let buffer = queue.makeCommandBuffer(), let blit = buffer.makeBlitCommandEncoder() {
      blit.generateMipmaps(for: texture)
      blit.endEncoding()
      buffer.commit()
    }
    stickers[asset] = texture
  }

  /// بينعمل بس إذا في حيط مجسّم. بيرمي خطأ إذا الجهاز ما قدر عليه.
  func loadStatue(_ asset: String, data: Data) throws {
    let made = try statues ?? StatueRenderer(device: device, format: .bgra8Unorm)
    guard made.load(asset, data: data) else { throw WallRendererError.unavailable("\(asset) مش مزبوط") }
    statues = made
  }

  /// مجسّم قدّام الكاميرا: مكانه، ومين شو بتعمل هلق.
  struct Statue {
    var asset: String
    var projection: simd_float4x4
    var pose: [Float]
    var acts: [Float]
    var serial: Int
  }

  // MARK: الرسم

  func draw(
    in view: MTKView, frame: ARFrame, orientation: UIInterfaceOrientation, scene: Scene?, statue: Statue? = nil,
    animator: FaceAnimator
  ) {
    guard let cache = textureCache,
      let luma = WallRenderer.plane(0, .r8Unorm, frame.capturedImage, cache),
      let chroma = WallRenderer.plane(1, .rg8Unorm, frame.capturedImage, cache),
      let y = CVMetalTextureGetTexture(luma), let c = CVMetalTextureGetTexture(chroma),
      let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
      let buffer = queue.makeCommandBuffer()
    else { return }
    // صور الكاميرا لازم تضل موجودة لحد ما كرت الشاشة يخلّص منها
    buffer.addCompletedHandler { _ in
      _ = luma
      _ = chroma
    }
    var ndcToUv = WallRenderer.ndcToUv(frame, orientation: orientation, viewport: view.bounds.size)
    if let s = statue, let statues = statues,
      statues.draw(
        s.asset, into: drawable.texture, buffer: buffer, luma: y, chroma: c, ndcToUv: ndcToUv, projection: s.projection,
        pose: s.pose, acts: s.acts, serial: s.serial, now: frame.timestamp)
    {
      buffer.present(drawable)
      buffer.commit()
      return
    }
    guard let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }

    let corners: [Float] = [-1, -1, 1, -1, -1, 1, 1, 1]
    encoder.setCullMode(.none)
    encoder.setRenderPipelineState(cameraPipeline)
    encoder.setDepthStencilState(depthOff)
    encoder.setVertexBytes(corners, length: corners.count * MemoryLayout<Float>.stride, index: WallRenderer.vertexSlot)
    encoder.setFragmentBytes(&ndcToUv, length: MemoryLayout<simd_float4x4>.stride, index: 0)
    encoder.setFragmentTexture(y, index: 0)
    encoder.setFragmentTexture(c, index: 1)
    for i in 0..<3 { encoder.setFragmentSamplerState(sampler, index: i) }
    encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

    if let scene = scene {
      drawFigure(encoder, scene: scene, ndcToUv: ndcToUv, a: animator)
      drawStickers(encoder, scene: scene, a: animator)
    }
    encoder.endEncoding()
    buffer.present(drawable)
    buffer.commit()
  }

  private func drawFigure(_ encoder: MTLRenderCommandEncoder, scene: Scene, ndcToUv: simd_float4x4, a: FaceAnimator) {
    guard let figurePipeline = figurePipeline else { return }
    let wall = scene.wall
    let shape = wall.relief.flatMap { r in meshes[r.asset].map { (r, $0) } }
    let awake = a.vis * a.face
    if shape == nil && (awake <= 0.003 || !wall.parts.contains(where: { $0.isWarp })) { return }
    if shape != nil && a.rise <= 0 { return }
    let mesh = shape?.1 ?? flat
    let rise: Float = shape == nil ? 0 : a.rise
    // الرسمة المستوية: الحركة نفسها بتكبر وبتصغر مع ظهور الوجه
    let power: Float = shape == nil ? awake : 1

    var eyes = [SIMD4<Float>](repeating: .zero, count: 2)
    var mouth = SIMD4<Float>.zero
    var tilt = SIMD4<Float>.zero
    var iris = [SIMD4<Float>](repeating: .zero, count: 2)
    var covered: Float = 0
    // عمود أو إشي ثابت قدّامها: الجزء اللي وراه بيضل زي ما هو مرسوم
    var eyesFree: Float = 1
    var mouthFree: Float = 1
    let eyeX: Float = a.eyeX / scene.width + 0.5
    let eyeOut: Float = a.eyeOut / scene.width
    var next = 0
    for p in wall.parts where p.isWarp {
      let box = SIMD4<Float>(Float(p.x), Float(p.y), Float(p.w), Float(p.h))
      let free: Float = shape?.0.inView(p, eyeX: eyeX, eyeOut: eyeOut) ?? 1
      if p.kind == "eye" { eyesFree = min(eyesFree, free) } else if p.kind == "mouth" { mouthFree = free }
      if p.kind == "eye", next < 2 {
        eyes[next] = box
        tilt[next] = Float(p.tilt)
        iris[next] = p.iris
        next += 1
      } else if p.kind == "mouth" {
        mouth = box
        tilt[2] = Float(p.tilt)
        tilt[3] = Float(p.bow)
        covered = p.covered ? 1 : 0
      }
    }

    let depth = Float(shape?.0.depth ?? 0) * scene.width
    let size = SIMD4<Float>(scene.width, scene.height, depth, 0)
    let light = Float(shape?.0.light ?? 0)
    let neckX = Float(shape?.0.neckX ?? 0.5) - 0.5
    let neckY = Float(shape?.0.neckY ?? 0.5) - 0.5
    let neckOut: Float = 0.25 * depth * rise
    // الهوا بينبعت بآخر خانة من size وneck (شوف u_Wind بـ make_ios_shaders.py)
    let wind: Float = (shape?.0.wind ?? 0) * scene.width * a.gust
    let neck = SIMD4<Float>(neckX * scene.width, neckOut, neckY * scene.height, a.windPhase)
    var v = FigureV(
      mvp: scene.mvp,
      headRot: WallRenderer.headRotation(pitch: a.headPitch * rise, yaw: a.headYaw * rise, roll: a.headRoll * rise),
      size: SIMD4<Float>(size.x, size.y, size.z, wind), move: .zero, neck: neck, seen: scene.seen)
    // العيون بتترك مكانها المرسوم شوي شوي وهي طالعة
    let look: Float = (shape == nil ? power : rise) * eyesFree
    let lids: Float = a.eyeClose * power * eyesFree
    let face = SIMD4<Float>(lids, a.gazeX * look, a.gazeY * look, a.mouth * power * mouthFree)
    let shine: Float = Float(shape?.0.glint ?? 0) * a.talk * rise
    let glint = SIMD4<Float>(shine, a.glintPhase, Float(shape?.0.lid ?? 0), covered)
    var f = FigureF(
      mvp: scene.mvp, ndcToUv: ndcToUv, size: size, move: .zero, eyeA: eyes[0], eyeB: eyes[1], mouth: mouth,
      tilt: tilt, face: face, glint: glint, irisA: iris[0], irisB: iris[1])

    encoder.setRenderPipelineState(figurePipeline)
    encoder.setVertexBuffer(mesh.vertices, offset: 0, index: WallRenderer.vertexSlot)
    encoder.setFragmentTexture(mesh.mask, index: 2)
    // طبقة 0: الحيط ورا الشخص مع ظله. طبقة 1: الشخص طالع لبرا
    for layer in (shape == nil ? 1 : 0)...1 {
      let move = SIMD4<Float>(rise, a.breath, Float(layer), light)
      v.move = move
      f.move = move
      encoder.setDepthStencilState(layer == 1 && shape != nil ? depthOn : depthOff)
      encoder.setVertexBytes(&v, length: MemoryLayout<FigureV>.stride, index: 0)
      encoder.setFragmentBytes(&f, length: MemoryLayout<FigureF>.stride, index: 0)
      encoder.drawIndexedPrimitives(
        type: .triangle, indexCount: mesh.indexCount, indexType: .uint16, indexBuffer: mesh.indices, indexBufferOffset: 0)
    }
  }

  private func drawStickers(_ encoder: MTLRenderCommandEncoder, scene: Scene, a: FaceAnimator) {
    let order = ["restore": 0, "mouth": 1, "eye": 2, "hand": 3]
    let parts = scene.wall.parts.filter { !$0.isWarp }.sorted { (order[$0.kind] ?? 4) < (order[$1.kind] ?? 4) }
    if parts.isEmpty || a.vis <= 0.001 { return }
    let corners: [Float] = [0, 0, 0, 1, 1, 0, 1, 1]
    encoder.setRenderPipelineState(stickerPipeline)
    encoder.setDepthStencilState(depthOff)
    encoder.setVertexBytes(corners, length: corners.count * MemoryLayout<Float>.stride, index: WallRenderer.vertexSlot)
    for p in parts {
      guard let texture = stickers[p.asset] else { continue }
      var alpha = a.vis
      var cx = (Float(p.x) - 0.5) * scene.width
      var cz = (Float(p.y) - 0.5) * scene.height
      let w = Float(p.w) * scene.width
      var h = Float(p.h) * scene.height
      switch p.kind {
      case "restore":
        alpha *= a.restore
      case "eye":
        alpha *= a.face
        h *= 1 - 0.92 * a.blink
      case "mouth":
        alpha *= a.face
        h *= 0.12 + 0.88 * a.mouth
      case "hand":
        alpha *= a.face * a.think
        let angle: Float = a.time * 2.2 * 2 * Float.pi
        cx += sin(angle) * (0.10 * w)
        cz += sin(2 * angle) * (0.05 * h)
      default:
        alpha *= a.face
      }
      if alpha <= 0.003 || h <= 0 { continue }
      let model = simd_float4x4(
        SIMD4<Float>(w, 0, 0, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(0, 0, h, 0), SIMD4<Float>(cx, 0.002, cz, 1))
      var look = SIMD4<Float>(min(max(alpha, 0), 1), p.flipX ? 1 : 0, 0, 0)
      var v = StickerV(mvp: simd_mul(scene.mvp, model), look: look)
      encoder.setVertexBytes(&v, length: MemoryLayout<StickerV>.stride, index: 0)
      encoder.setFragmentBytes(&look, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
      encoder.setFragmentTexture(texture, index: 0)
      encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }
  }

  // MARK: حسابات

  private static func plane(_ index: Int, _ format: MTLPixelFormat, _ image: CVPixelBuffer, _ cache: CVMetalTextureCache)
    -> CVMetalTexture?
  {
    guard CVPixelBufferGetPlaneCount(image) > index else { return nil }
    var texture: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(
      kCFAllocatorDefault, cache, image, nil, format, CVPixelBufferGetWidthOfPlane(image, index),
      CVPixelBufferGetHeightOfPlane(image, index), index, &texture)
    return texture
  }

  /// من إحداثيات الشاشة (-1..1، y لفوق) لمكان البكسل بصورة الكاميرا (0..1).
  private static func ndcToUv(_ frame: ARFrame, orientation: UIInterfaceOrientation, viewport: CGSize) -> simd_float4x4 {
    let t = frame.displayTransform(for: orientation, viewportSize: viewport).inverted()
    // مكان الشاشة (0..1، y لتحت) = نص الإحداثيات + 0.5
    let x = SIMD2<Float>(Float(t.a), Float(t.b)) * 0.5
    let y = SIMD2<Float>(Float(t.c), Float(t.d)) * 0.5
    let middle: SIMD2<Float> = x + y + SIMD2<Float>(Float(t.tx), Float(t.ty))
    let column0 = SIMD4<Float>(x.x, x.y, 0, 0)
    let column1 = SIMD4<Float>(-y.x, -y.y, 0, 0)
    let column2 = SIMD4<Float>(middle.x, middle.y, 1, 0)
    return simd_float4x4(column0, column1, column2, SIMD4<Float>(0, 0, 0, 1))
  }

  /// نفس headRotation بأندرويد: Ry(roll) * Rz(yaw) * Rx(pitch).
  private static func headRotation(pitch: Float, yaw: Float, roll: Float) -> simd_float4x4 {
    let cp = cos(pitch)
    let sp = sin(pitch)
    let cy = cos(yaw)
    let sy = sin(yaw)
    let cr = cos(roll)
    let sr = sin(roll)
    let turnRoll = simd_float4x4(
      SIMD4<Float>(cr, 0, -sr, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(sr, 0, cr, 0), SIMD4<Float>(0, 0, 0, 1))
    let turnYaw = simd_float4x4(
      SIMD4<Float>(cy, -sy, 0, 0), SIMD4<Float>(sy, cy, 0, 0), SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(0, 0, 0, 1))
    let turnPitch = simd_float4x4(
      SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, cp, sp, 0), SIMD4<Float>(0, -sp, cp, 0), SIMD4<Float>(0, 0, 0, 1))
    return simd_mul(turnRoll, simd_mul(turnYaw, turnPitch))
  }
}

enum WallRendererError: LocalizedError {
  case unavailable(String)

  var errorDescription: String? {
    switch self {
    case .unavailable(let message): return message
    }
  }
}
