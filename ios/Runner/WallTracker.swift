import ARKit
import CoreGraphics
import simd

/// المتعرّف تبعنا (native/wallvision، نفس الكود بأندرويد): بيعرف الحيط من أي جزء باين منه،
/// على الحيط نفسه أو على شاشة أو ورقة، وبيحسب مكانه بكل فريم. ما بده الشخص يتحرك.
final class WallTracker {
  private let handle: OpaquePointer

  /// [R|t] صف صف (الكاميرا من الحيط، وعرض الرسمة = 1)، وبعدهم قديش النقاط راكبة، والغلط بالبكسل، وتصحيح العدسة.
  private(set) var pose = [Float](repeating: 0, count: 15)

  /// آخر بحث: شبه، راكب، رقم الحيط الأقرب، الوقت بالميلي ثانية.
  private(set) var search = [Int32](repeating: 0, count: 4)

  /// وين بتخلص الرسمة إذا الصورة مقصوصة: يسار، فوق، يمين، تحت (نسبة). -1 و 2: الجهة كاملة.
  private(set) var part: [Float] = [-1, -1, 2, 2]

  /// ضاع هلق (رجفة أو إيد قدّام الكاميرا)، والمكان تخمين لكم فريم.
  var guessing: Bool { return pose[12] == 0 }

  init() {
    handle = wv_create(1)
  }

  deinit {
    wv_destroy(handle)
  }

  func add(wall: Int, picture: CGImage) -> Bool {
    let w = picture.width
    let h = picture.height
    var gray = [UInt8](repeating: 0, count: w * h)
    let drawn = gray.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) -> Bool in
      guard
        let context = CGContext(
          data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
      else { return false }
      context.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
      return true
    }
    if !drawn { return false }
    return wv_add_image(handle, Int32(wall), gray, Int32(w), Int32(h), Int32(w)) > 0
  }

  func add(wall: Int, model: Data) -> Bool {
    let bytes = [UInt8](model)
    return wv_add_model(handle, Int32(wall), bytes, Int32(bytes.count)) > 0
  }

  /// رقم الحيط اللي قدّام الكاميرا، أو -1. turn: قديش لفّ التلفون من آخر صورة (صف صف)، أو nil.
  func look(_ image: CVPixelBuffer, lens: [Float], turn: [Float]?) -> Int {
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddressOfPlane(image, 0) else { return -1 }
    let luma = base.assumingMemoryBound(to: UInt8.self)
    let w = Int32(CVPixelBufferGetWidthOfPlane(image, 0))
    let h = Int32(CVPixelBufferGetHeightOfPlane(image, 0))
    let stride = Int32(CVPixelBufferGetBytesPerRowOfPlane(image, 0))
    let wall: Int32
    if let turn = turn {
      wall = wv_frame(handle, luma, w, h, stride, lens, turn, &pose)
    } else {
      wall = wv_frame(handle, luma, w, h, stride, lens, nil, &pose)
    }
    wv_last_search(handle, &search)
    wv_seen(handle, &part)
    return Int(wall)
  }

  func reset() {
    wv_reset(handle)
  }
}
