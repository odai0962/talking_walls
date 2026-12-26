import CoreVideo
import Metal
import MetalKit
import simd

/// بنات النافورة بالآيفون: نفس StatueRenderer.kt بأندرويد، ونفس الـ shaders ونفس native/statue.
///
/// الثابت من المجسّم ما بينرسم: بكسلات الكاميرا نفسها. واللي بيتحرك بياخد لونه من مكانه
/// الحقيقي بالصورة الحية. ثلاث مراحل: (1) وين كل إشي هلق، (2) تعبية اللي ورا الإيد، (3) الرسم.
final class StatueRenderer {
  private static let joints = 12
  private static let floats = 16
  private static let stride = 24
  private static let vertexSlot = 1

  // نفس ترتيب البلوكات بـ WallShaders
  private struct RestF {
    var row: SIMD4<Float>
    var gain: SIMD4<Float>
  }

  private struct StatueF {
    var mvp: simd_float4x4
    var ndcToUv: simd_float4x4
    var row: SIMD4<Float>
    var eye: SIMD4<Float>
    var px: SIMD4<Float>
    var gain: SIMD4<Float>
    var tint: SIMD4<Float>
    var faceMiddle: SIMD4<Float>
    var faceRight: SIMD4<Float>
    var faceDown: SIMD4<Float>
    var faceOut: SIMD4<Float>
    var mouth: SIMD4<Float>
    var eyeA: SIMD4<Float>
    var eyeB: SIMD4<Float>
    var now: SIMD4<Float>
  }

  private struct Figure {
    var angle: Float
    var first: Int
    var count: Int
    var pivots: [SIMD4<Float>]
    var face: [Float]
  }

  private final class Loaded {
    let handle: OpaquePointer
    let figures: [Figure]
    let still: Figure
    let vertices: MTLBuffer
    let indices: MTLBuffer

    init(handle: OpaquePointer, figures: [Figure], still: Figure, vertices: MTLBuffer, indices: MTLBuffer) {
      self.handle = handle
      self.figures = figures
      self.still = still
      self.vertices = vertices
      self.indices = indices
    }

    deinit { st_destroy(handle) }
  }

  private struct Level {
    let down: MTLTexture
    let up: MTLTexture
  }

  private struct Canvas {
    let width: Int
    let height: Int
    let rest: MTLTexture
    let made: MTLTexture  // نفس المجسّم بالألوان اللي منعرفها
    let restDepth: MTLTexture
    let camera: MTLTexture
    let levels: [Level]  // اللون
    let lighter: [Level]  // قديش الصورة الحية أفتح من المجسّم
    let smooth: MTLTexture
    let smoothDepth: MTLTexture
  }

  private let device: MTLDevice
  private let format: MTLPixelFormat
  private let restPipeline: MTLRenderPipelineState
  private let cameraPipeline: MTLRenderPipelineState
  private let fillPipeline: MTLRenderPipelineState
  private let mainPipeline: MTLRenderPipelineState
  private let depthOn: MTLDepthStencilState
  private let depthOff: MTLDepthStencilState
  private let linear: MTLSamplerState
  private let nearest: MTLSamplerState
  private var loaded: [String: Loaded] = [:]
  private var canvas: Canvas?

  private var gain: [Float] = [1, 0, 0, 0]
  private var lit = false
  private var told = -1

  init(device: MTLDevice, format: MTLPixelFormat) throws {
    self.device = device
    self.format = format

    func function(_ source: String, _ name: String) throws -> MTLFunction {
      let library = try device.makeLibrary(source: source, options: nil)
      guard let f = library.makeFunction(name: name) else { throw WallRendererError.unavailable("ما لقيت \(name)") }
      return f
    }
    let mesh = MTLVertexDescriptor()
    let parts: [(MTLVertexFormat, Int)] = [(.float3, 0), (.char4Normalized, 12), (.uchar4Normalized, 16), (.uchar4Normalized, 20)]
    for (i, part) in parts.enumerated() {
      mesh.attributes[i].format = part.0
      mesh.attributes[i].offset = part.1
      mesh.attributes[i].bufferIndex = StatueRenderer.vertexSlot
    }
    mesh.layouts[StatueRenderer.vertexSlot].stride = StatueRenderer.stride
    let flat = MTLVertexDescriptor()
    flat.attributes[0].format = .float2
    flat.attributes[0].offset = 0
    flat.attributes[0].bufferIndex = StatueRenderer.vertexSlot
    flat.layouts[StatueRenderer.vertexSlot].stride = 8

    func pipeline(
      _ label: String, _ vertex: MTLFunction, _ fragment: MTLFunction, _ layout: MTLVertexDescriptor,
      color: MTLPixelFormat, second: MTLPixelFormat = .invalid, depth: Bool, samples: Int
    ) throws -> MTLRenderPipelineState {
      let d = MTLRenderPipelineDescriptor()
      d.label = label
      d.vertexFunction = vertex
      d.fragmentFunction = fragment
      d.vertexDescriptor = layout
      d.rasterSampleCount = samples
      d.colorAttachments[0].pixelFormat = color
      d.colorAttachments[1].pixelFormat = second
      if depth { d.depthAttachmentPixelFormat = .depth32Float }
      return try device.makeRenderPipelineState(descriptor: d)
    }
    let statue = try function(WallShaders.statueVertex, "statue_vertex_main")
    restPipeline = try pipeline(
      "rest", statue, function(WallShaders.restFragment, "rest_fragment_main"), mesh,
      color: .rgba8Unorm, second: .rgba8Unorm, depth: true, samples: 1)
    mainPipeline = try pipeline(
      "statue", statue, function(WallShaders.statueFragment, "statue_fragment_main"), mesh,
      color: format, depth: true, samples: 4)
    cameraPipeline = try pipeline(
      "statue camera", function(WallShaders.cameraVertex, "camera_vertex_main"),
      function(WallShaders.cameraFragment, "camera_fragment_main"), flat, color: .rgba8Unorm, depth: false, samples: 1)
    fillPipeline = try pipeline(
      "fill", function(WallShaders.fillVertex, "fill_vertex_main"),
      function(WallShaders.fillFragment, "fill_fragment_main"), flat, color: .rgba8Unorm, depth: false, samples: 1)

    let on = MTLDepthStencilDescriptor()
    on.depthCompareFunction = .lessEqual
    on.isDepthWriteEnabled = true
    let off = MTLDepthStencilDescriptor()
    off.depthCompareFunction = .always
    off.isDepthWriteEnabled = false
    let soft = MTLSamplerDescriptor()
    soft.minFilter = .linear
    soft.magFilter = .linear
    soft.sAddressMode = .clampToEdge
    soft.tAddressMode = .clampToEdge
    let hard = MTLSamplerDescriptor()
    hard.minFilter = .nearest
    hard.magFilter = .nearest
    hard.sAddressMode = .clampToEdge
    hard.tAddressMode = .clampToEdge
    guard let depthOn = device.makeDepthStencilState(descriptor: on),
      let depthOff = device.makeDepthStencilState(descriptor: off),
      let linear = device.makeSamplerState(descriptor: soft), let nearest = device.makeSamplerState(descriptor: hard)
    else { throw WallRendererError.unavailable("ما قدرت أجهّز رسم المجسّم") }
    self.depthOn = depthOn
    self.depthOff = depthOff
    self.linear = linear
    self.nearest = nearest
  }

  // MARK: الملف (الصيغة مكتوبة بـ tools/prepare_statue.py)

  func has(_ asset: String) -> Bool { return loaded[asset] != nil }

  func load(_ asset: String, data: Data) -> Bool {
    let bytes = [UInt8](data)
    let size = bytes.count
    guard size > 32, let handle = st_create(bytes, Int32(size)) else { return false }
    func float(_ at: Int) -> Float { return bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: Float.self) } }
    func int(_ at: Int) -> Int {
      return Int(bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: at, as: Int32.self) })
    }
    let count = int(4)
    let lamps = int(8)
    let vertices = int(12)
    let indices = int(16)
    var p = 20
    let numbers = 53
    let start = p + count * (20 + numbers * 4) + lamps * 28 + 8
    guard size == start + vertices * StatueRenderer.stride + indices * 4 else {
      st_destroy(handle)
      return false
    }
    var figures: [Figure] = []
    for _ in 0..<count {
      let f = (0..<numbers).map { float(p + 20 + 4 * $0) }
      var pivots = [SIMD4<Float>](repeating: .zero, count: StatueRenderer.joints)
      func at(_ i: Int) -> SIMD4<Float> { return SIMD4<Float>(f[i], f[i + 1], f[i + 2], 0) }
      pivots[1] = at(0)
      for a in 0..<2 {
        let arm = 3 + 15 * a
        let j = 2 + 5 * a
        pivots[j] = at(arm)
        pivots[j + 1] = at(arm + 3)
        pivots[j + 2] = at(arm + 3)
        pivots[j + 3] = at(arm + 6)
        pivots[j + 4] = at(arm + 9)
      }
      figures.append(
        Figure(angle: float(p), first: int(p + 12), count: int(p + 16), pivots: pivots, face: Array(f[33..<53])))
      p += 20 + numbers * 4
    }
    p += lamps * 28
    let nothing = [SIMD4<Float>](repeating: .zero, count: StatueRenderer.joints)
    let still = Figure(
      angle: 0, first: int(p), count: int(p + 4), pivots: nothing, face: [Float](repeating: 0, count: 20))
    let made: (MTLBuffer?, MTLBuffer?) = bytes.withUnsafeBytes { raw in
      let base = raw.baseAddress!
      let length = vertices * StatueRenderer.stride
      return (
        device.makeBuffer(bytes: base + start, length: length, options: .storageModeShared),
        device.makeBuffer(bytes: base + start + length, length: indices * 4, options: .storageModeShared)
      )
    }
    guard let v = made.0, let i = made.1 else {
      st_destroy(handle)
      return false
    }
    loaded[asset] = Loaded(handle: handle, figures: figures, still: still, vertices: v, indices: i)
    return true
  }

  // MARK: كل فريم

  /// حيط تاني أو ضاعت: الضو بينحسب من أول.
  func forget() {
    lit = false
    told = -1
  }

  private static func eye(_ p: [Float]) -> [Float] {
    return (0..<3).map { c in -(p[c] * p[3] + p[4 + c] * p[7] + p[8 + c] * p[11]) }
  }

  /// أي وحدة قدّام الكاميرا.
  func facing(_ asset: String, pose: [Float]) -> Int {
    guard let m = loaded[asset] else { return -1 }
    return Int(st_facing(m.handle, StatueRenderer.eye(pose)))
  }

  /// ضو اليوم من صورة الكاميرا.
  func light(_ asset: String, image: CVPixelBuffer, lens: [Float], pose: [Float]) {
    guard let m = loaded[asset] else { return }
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddressOfPlane(image, 0) else { return }
    let used = st_light(
      m.handle, base.assumingMemoryBound(to: UInt8.self), Int32(CVPixelBufferGetWidthOfPlane(image, 0)),
      Int32(CVPixelBufferGetHeightOfPlane(image, 0)), Int32(CVPixelBufferGetBytesPerRowOfPlane(image, 0)),
      lens, pose, lit ? 0.08 : 1, &gain)
    if used > 0 { lit = true }
  }

  /// بيرسم الشاشة كلها (الكاميرا والبنات). بيرجّع false إذا كلهم زي ما هم: صورة الكاميرا بتكفي.
  ///
  /// pose: [R|t] صف صف، الكاميرا من النافورة. projection: من الكاميرا للشاشة.
  func draw(
    _ asset: String, into screen: MTLTexture, buffer: MTLCommandBuffer, luma: MTLTexture, chroma: MTLTexture,
    ndcToUv: simd_float4x4, projection: simd_float4x4, pose: [Float], acts: [Float], serial: Int, now: Double
  ) -> Bool {
    guard let m = loaded[asset] else { return false }
    let eye = StatueRenderer.eye(pose)
    if serial != told {  // رسالة جديدة من Flutter
      told = serial
      st_acts(m.handle, acts, Int32(acts.count / 6), now)
    }
    var busy: Int32 = 0
    var states: [(joints: [Float], face: [Float])] = []
    for i in m.figures.indices {
      var joints = [Float](repeating: 0, count: StatueRenderer.joints * StatueRenderer.floats)
      var face = [Float](repeating: 0, count: 4)
      busy = max(busy, st_pose(m.handle, Int32(i), eye, now, &joints, &face))
      states.append((joints, face))
    }
    if busy == 0 { return false }
    guard let canvas = canvas(screen.width, screen.height) else { return false }

    let view = simd_float4x4(
      SIMD4<Float>(pose[0], pose[4], pose[8], 0), SIMD4<Float>(pose[1], pose[5], pose[9], 0),
      SIMD4<Float>(pose[2], pose[6], pose[10], 0), SIMD4<Float>(pose[3], pose[7], pose[11], 1))
    // حوالين الإيد: كم بكسل بنعتبرهم منها (بيكبر لما تقرّب)
    let width = Float(canvas.width)
    let height = Float(canvas.height)
    let focal: Float = (abs(projection.columns.0.x) + abs(projection.columns.1.x)) * 0.5 * width
    let fine: Float = max(1, min(width, height) / 1080)
    let away: Float = max(1, (eye[0] * eye[0] + eye[2] * eye[2]).squareRoot())
    let reach: Float = min(max(0.0095 * focal / away, 3 * fine), 16 * fine)
    let px = SIMD4<Float>(1 / width, 1 / height, reach / width, reach / height)

    let empty = [Float](repeating: 0, count: 4)
    func meshes(_ encoder: MTLRenderCommandEncoder, rest: Bool) {
      encoder.setVertexBuffer(m.vertices, offset: 0, index: StatueRenderer.vertexSlot)
      for i in 0...m.figures.count {
        let isFigure = i < m.figures.count
        let f = isFigure ? m.figures[i] : m.still
        let s = sin(f.angle)
        let c = cos(f.angle)
        // من مكان البنت للعالم
        let place = simd_float4x4(
          SIMD4<Float>(c, 0, -s, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(s, 0, c, 0), SIMD4<Float>(0, 0, 0, 1))
        let model = simd_mul(view, place)
        let mvp = simd_mul(projection, model)
        let row = SIMD4<Float>(model.columns.0.z, model.columns.1.z, model.columns.2.z, model.columns.3.z)
        var v = [SIMD4<Float>]()
        v.reserveCapacity(65)
        v += [mvp.columns.0, mvp.columns.1, mvp.columns.2, mvp.columns.3]
        var turns = [SIMD4<Float>]()
        for k in 0..<StatueRenderer.joints {
          if isFigure {
            let j = states[i].joints
            for r in 0..<4 {
              let at = k * 16 + r * 4
              let four = SIMD4<Float>(j[at], j[at + 1], j[at + 2], j[at + 3])
              if r < 3 { v.append(four) } else { turns.append(four) }
            }
          } else {
            v += [SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, 1, 0, 0), SIMD4<Float>(0, 0, 1, 0)]
            turns.append(SIMD4<Float>(0, 0, 0, 1))
          }
        }
        v += turns
        v += f.pivots
        v.append(SIMD4<Float>(rest ? 1 : 0, 0, 0, 0))
        encoder.setVertexBytes(v, length: v.count * 16, index: 0)
        let shine = SIMD4<Float>(gain[0], c * gain[1] - s * gain[3], gain[2], s * gain[1] + c * gain[3])
        if rest {
          var u = RestF(row: row, gain: shine)
          encoder.setFragmentBytes(&u, length: MemoryLayout<RestF>.stride, index: 0)
        } else {
          let a = f.face
          let face = isFigure ? states[i].face : empty
          let right = SIMD3<Float>(a[3], a[4], a[5])
          let down = SIMD3<Float>(a[6], a[7], a[8])
          let here = SIMD4<Float>(c * eye[0] - s * eye[2], eye[1], s * eye[0] + c * eye[2], 0)
          var u = StatueF(
            mvp: mvp, ndcToUv: ndcToUv, row: row, eye: here, px: px, gain: shine, tint: SIMD4<Float>(1, 1, 1, 1),
            faceMiddle: SIMD4<Float>(a[0], a[1], a[2], 0), faceRight: SIMD4<Float>(right, 0),
            faceDown: SIMD4<Float>(down, 0), faceOut: SIMD4<Float>(simd_cross(right, down), 0),
            mouth: SIMD4<Float>(a[9], a[10], a[11], a[12]), eyeA: SIMD4<Float>(a[13], a[14], a[17], a[18]),
            eyeB: SIMD4<Float>(a[15], a[16], a[17], a[18]), now: SIMD4<Float>(face[0], face[1], face[2], 0))
          encoder.setFragmentBytes(&u, length: MemoryLayout<StatueF>.stride, index: 0)
        }
        encoder.drawIndexedPrimitives(
          type: .triangle, indexCount: f.count, indexType: .uint32, indexBuffer: m.indices,
          indexBufferOffset: f.first * 4)
      }
    }

    // 1: وين كل إشي بالحقيقة
    let first = MTLRenderPassDescriptor()
    first.colorAttachments[0].texture = canvas.rest
    first.colorAttachments[0].loadAction = .clear
    first.colorAttachments[0].clearColor = MTLClearColor(red: 1, green: 1, blue: 0, alpha: 0)
    first.colorAttachments[0].storeAction = .store
    first.colorAttachments[1].texture = canvas.made
    first.colorAttachments[1].loadAction = .clear
    first.colorAttachments[1].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
    first.colorAttachments[1].storeAction = .store
    first.depthAttachment.texture = canvas.restDepth
    first.depthAttachment.loadAction = .clear
    first.depthAttachment.clearDepth = 1
    first.depthAttachment.storeAction = .dontCare
    guard let encoder = buffer.makeRenderCommandEncoder(descriptor: first) else { return false }
    encoder.setCullMode(.none)
    encoder.setRenderPipelineState(restPipeline)
    encoder.setDepthStencilState(depthOn)
    meshes(encoder, rest: true)
    encoder.endEncoding()

    // 2: الصورة بلا اللي بيتحرك
    var turned = ndcToUv
    quad(buffer, to: canvas.camera, cameraPipeline, [luma, chroma]) { e in
      e.setFragmentBytes(&turned, length: MemoryLayout<simd_float4x4>.stride, index: 0)
    }
    func step(_ target: MTLTexture, fine: MTLTexture, rough: MTLTexture, _ kind: Float, _ around: Float) {
      let from = kind == 2 ? rough : fine
      var step = SIMD4<Float>(1 / Float(from.width), 1 / Float(from.height), kind, around)
      quad(buffer, to: target, fillPipeline, []) { e in
        for (name, texture) in [("u_Fine", fine), ("u_Rough", rough), ("u_Made", canvas.made)] {
          guard let slot = WallShaders.fillTextures[name] else { continue }
          e.setFragmentTexture(texture, index: slot)
          e.setFragmentSamplerState(texture === canvas.rest ? nearest : linear, index: slot)
        }
        e.setFragmentBytes(&step, length: MemoryLayout<SIMD4<Float>>.stride, index: 0)
      }
    }
    // من كبير لصغير، وبعدين من صغير لكبير: المكان الفاضي بياخد من اللي حواليه
    func fill(_ list: [Level], start: Float) {
      for (i, level) in list.enumerated() {
        step(
          level.down, fine: i == 0 ? canvas.camera : list[i - 1].down, rough: canvas.rest, i == 0 ? start : 1,
          reach / 2 + 1.5)
      }
      for (i, level) in list.enumerated().reversed() {
        step(level.up, fine: level.down, rough: i == list.count - 1 ? level.down : list[i + 1].up, 2, 0)
      }
    }
    fill(canvas.levels, start: 0)
    fill(canvas.lighter, start: 3)

    // 3: الرسم بأطراف ناعمة، دغري على الشاشة
    let last = MTLRenderPassDescriptor()
    last.colorAttachments[0].texture = canvas.smooth
    last.colorAttachments[0].resolveTexture = screen
    last.colorAttachments[0].loadAction = .dontCare
    last.colorAttachments[0].storeAction = .multisampleResolve
    last.depthAttachment.texture = canvas.smoothDepth
    last.depthAttachment.loadAction = .clear
    last.depthAttachment.clearDepth = 1
    last.depthAttachment.storeAction = .dontCare
    guard let e = buffer.makeRenderCommandEncoder(descriptor: last) else { return false }
    e.setCullMode(.none)
    e.setRenderPipelineState(mainPipeline)
    for (name, texture) in [
      ("u_CamY", luma), ("u_CamC", chroma), ("u_RestTex", canvas.rest), ("u_Filled", canvas.levels[0].up),
      ("u_Lighter", canvas.lighter[0].up), ("u_Tone", canvas.lighter[canvas.lighter.count - 1].down),
    ] {
      guard let slot = WallShaders.statueTextures[name] else { continue }
      e.setFragmentTexture(texture, index: slot)
      e.setFragmentSamplerState(name == "u_RestTex" ? nearest : linear, index: slot)
    }
    // الخلفية: نفس البرنامج، بمثلث بيغطّي الشاشة
    var pass = [SIMD4<Float>](repeating: .zero, count: 65)
    pass[64] = SIMD4<Float>(2, 0, 0, 0)
    var back = StatueF(
      mvp: matrix_identity_float4x4, ndcToUv: ndcToUv, row: .zero, eye: SIMD4<Float>(0, 0, 0, 1), px: px, gain: .zero,
      tint: .zero, faceMiddle: .zero, faceRight: .zero, faceDown: .zero, faceOut: .zero, mouth: .zero, eyeA: .zero,
      eyeB: .zero, now: .zero)
    e.setDepthStencilState(depthOff)
    e.setVertexBuffer(m.vertices, offset: 0, index: StatueRenderer.vertexSlot)
    e.setVertexBytes(pass, length: pass.count * 16, index: 0)
    e.setFragmentBytes(&back, length: MemoryLayout<StatueF>.stride, index: 0)
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    e.setDepthStencilState(depthOn)
    meshes(e, rest: false)
    e.endEncoding()
    return true
  }

  private func quad(
    _ buffer: MTLCommandBuffer, to target: MTLTexture, _ pipeline: MTLRenderPipelineState, _ textures: [MTLTexture],
    _ more: (MTLRenderCommandEncoder) -> Void
  ) {
    let d = MTLRenderPassDescriptor()
    d.colorAttachments[0].texture = target
    d.colorAttachments[0].loadAction = .dontCare
    d.colorAttachments[0].storeAction = .store
    guard let e = buffer.makeRenderCommandEncoder(descriptor: d) else { return }
    let corners: [Float] = [-1, -1, 1, -1, -1, 1, 1, 1]
    e.setCullMode(.none)
    e.setRenderPipelineState(pipeline)
    e.setVertexBytes(corners, length: corners.count * MemoryLayout<Float>.stride, index: StatueRenderer.vertexSlot)
    for (i, texture) in textures.enumerated() {
      e.setFragmentTexture(texture, index: i)
      e.setFragmentSamplerState(linear, index: i)
    }
    more(e)
    e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    e.endEncoding()
  }

  /// صور الشغل: بتنعمل من جديد لما يتغيّر حجم الشاشة.
  private func canvas(_ width: Int, _ height: Int) -> Canvas? {
    if let c = canvas, c.width == width, c.height == height { return c }
    func texture(_ w: Int, _ h: Int, _ format: MTLPixelFormat, samples: Int = 1) -> MTLTexture? {
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: w, height: h, mipmapped: false)
      d.usage = samples > 1 || format == .depth32Float ? .renderTarget : [.renderTarget, .shaderRead]
      d.storageMode = .private
      if samples > 1 {
        d.textureType = .type2DMultisample
        d.sampleCount = samples
      }
      return device.makeTexture(descriptor: d)
    }
    let w = max(8, width / 2)
    let h = max(8, height / 2)
    var levels: [Level] = []
    var lighter: [Level] = []
    var lw = w
    var lh = h
    while min(lw, lh) > 2 {
      guard let down = texture(lw, lh, .rgba8Unorm), let up = texture(lw, lh, .rgba8Unorm) else { return nil }
      levels.append(Level(down: down, up: up))
      if lw < w {  // نص الدقة بتكفّيها
        guard let down = texture(lw, lh, .rgba8Unorm), let up = texture(lw, lh, .rgba8Unorm) else { return nil }
        lighter.append(Level(down: down, up: up))
      }
      lw = (lw + 1) / 2
      lh = (lh + 1) / 2
    }
    guard !lighter.isEmpty, let rest = texture(w, h, .rgba8Unorm), let made = texture(w, h, .rgba8Unorm),
      let restDepth = texture(w, h, .depth32Float),
      let camera = texture(w, h, .rgba8Unorm), let smooth = texture(width, height, format, samples: 4),
      let smoothDepth = texture(width, height, .depth32Float, samples: 4)
    else { return nil }
    let new = Canvas(
      width: width, height: height, rest: rest, made: made, restDepth: restDepth, camera: camera, levels: levels,
      lighter: lighter, smooth: smooth, smoothDepth: smoothDepth)
    canvas = new
    return new
  }
}
