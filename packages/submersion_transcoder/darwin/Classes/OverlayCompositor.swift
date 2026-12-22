import CoreGraphics
import CoreImage
import Foundation

/// One keyed position of a placement: `rect` (display pixels, top-left
/// origin) at `timeMs` into the clip.
struct OverlayKey {
  let timeMs: Double
  let rect: CGRect
}

/// A sprite drawn from `startMs` up to `endMs`, at a rect moving linearly
/// between its keys (issue #5143). Mirrors the Dart `OverlayPlacement`.
struct OverlayPlacement {
  let spriteId: Int
  let startMs: Double
  let endMs: Double
  let keys: [OverlayKey]

  func isActive(atMs ms: Double) -> Bool { ms >= startMs && ms < endMs }

  func rect(atMs ms: Double) -> CGRect {
    guard let first = keys.first, let last = keys.last else { return .zero }
    if ms <= first.timeMs { return first.rect }
    if ms >= last.timeMs { return last.rect }
    var i = 1
    while i < keys.count && keys[i].timeMs < ms { i += 1 }
    let lo = keys[i - 1]
    let hi = keys[i]
    let t = CGFloat((ms - lo.timeMs) / (hi.timeMs - lo.timeMs))
    return CGRect(
      x: lo.rect.minX + (hi.rect.minX - lo.rect.minX) * t,
      y: lo.rect.minY + (hi.rect.minY - lo.rect.minY) * t,
      width: lo.rect.width + (hi.rect.width - lo.rect.width) * t,
      height: lo.rect.height + (hi.rect.height - lo.rect.height) * t)
  }
}

/// Builds, for each frame time, the overlay image an export draws over the
/// frame (issue #5143): every active sprite composited over transparency,
/// in the STORED frame's Core Image space (bottom-left origin), so the
/// colour kernel can blend it pixel for pixel.
///
/// The app lays the overlay out on the frame as it is displayed; a track
/// whose `preferredTransform` turns it (portrait phone clips) stores its
/// frames unturned, so each sprite is turned back by the inverse of that
/// rotation. Sprites are read from their PNG files on first use and let go
/// once no active placement uses them, so a long clip's hundreds of
/// readout images are never all in memory.
final class OverlayCompositor {
  private struct Sprite {
    let path: String
    let width: CGFloat
    let height: CGFloat
  }

  private let sprites: [Int: Sprite]
  private let placements: [OverlayPlacement]
  private let storedSize: CGSize
  /// Stored top-left pixels to displayed top-left pixels.
  private let displayFromStored: CGAffineTransform
  private var loaded: [Int: CIImage] = [:]
  private let clear: CIImage

  /// Null when [channel] has no placements.
  /// - Parameters:
  ///   - storedSize: the output frame as stored (scaled, unturned).
  ///   - preferredTransform: the source track's, whose rotation (not its
  ///     translation, which is in source pixels) turns stored into displayed.
  init?(channel: [String: Any]?, storedSize: CGSize, preferredTransform: CGAffineTransform)
  {
    guard let channel = channel,
      let rawSprites = channel["sprites"] as? [[String: Any]],
      let rawPlacements = channel["placements"] as? [[String: Any]],
      !rawPlacements.isEmpty
    else { return nil }
    var sprites: [Int: Sprite] = [:]
    for s in rawSprites {
      guard let id = (s["id"] as? NSNumber)?.intValue, let path = s["path"] as? String,
        let w = (s["w"] as? NSNumber)?.doubleValue, let h = (s["h"] as? NSNumber)?.doubleValue
      else { continue }
      sprites[id] = Sprite(path: path, width: CGFloat(w), height: CGFloat(h))
    }
    self.sprites = sprites
    placements = rawPlacements.compactMap { p in
      guard let id = (p["s"] as? NSNumber)?.intValue,
        let a = (p["a"] as? NSNumber)?.doubleValue,
        let b = (p["b"] as? NSNumber)?.doubleValue,
        let k = p["k"] as? [[NSNumber]]
      else { return nil }
      let keys = k.compactMap { v -> OverlayKey? in
        guard v.count == 5 else { return nil }
        return OverlayKey(
          timeMs: v[0].doubleValue,
          rect: CGRect(
            x: v[1].doubleValue, y: v[2].doubleValue,
            width: v[3].doubleValue, height: v[4].doubleValue))
      }.sorted { $0.timeMs < $1.timeMs }
      return keys.isEmpty ? nil : OverlayPlacement(spriteId: id, startMs: a, endMs: b, keys: keys)
    }
    self.storedSize = storedSize
    displayFromStored = OverlayCompositor.rotation(
      preferredTransform, storedSize: storedSize)
    clear = CIImage(color: CIColor(red: 0, green: 0, blue: 0, alpha: 0))
      .cropped(to: CGRect(origin: .zero, size: storedSize))
  }

  /// The rotation part of [transform], moved so the stored frame lands at
  /// the displayed frame's origin.
  static func rotation(_ transform: CGAffineTransform, storedSize: CGSize)
    -> CGAffineTransform
  {
    let turn = CGAffineTransform(
      a: transform.a, b: transform.b, c: transform.c, d: transform.d, tx: 0, ty: 0)
    let box = CGRect(origin: .zero, size: storedSize).applying(turn)
    return turn.concatenating(CGAffineTransform(translationX: -box.minX, y: -box.minY))
  }

  /// The overlay at [ms], transparent where nothing is drawn.
  func image(atMs ms: Double) -> CIImage {
    let active = placements.filter { $0.isActive(atMs: ms) }
    let inUse = Set(active.map { $0.spriteId })
    loaded = loaded.filter { inUse.contains($0.key) }
    var out = clear
    let storedFromDisplay = displayFromStored.inverted()
    let height = storedSize.height
    for placement in active {
      guard let sprite = sprites[placement.spriteId], let source = load(placement.spriteId)
      else { continue }
      let rect = placement.rect(atMs: ms)
      // Sprite pixels (Core Image, bottom-left) to sprite top-left pixels,
      // to display pixels, to stored top-left pixels, to stored Core Image.
      let flipSprite = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: sprite.height)
      let place = CGAffineTransform(
        a: rect.width / sprite.width, b: 0, c: 0, d: rect.height / sprite.height,
        tx: rect.minX, ty: rect.minY)
      let flipOut = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: height)
      let m = flipSprite.concatenating(place).concatenating(storedFromDisplay)
        .concatenating(flipOut)
      out = source.transformed(by: m).composited(over: out)
    }
    return out.cropped(to: CGRect(origin: .zero, size: storedSize))
  }

  private func load(_ id: Int) -> CIImage? {
    if let image = loaded[id] { return image }
    guard let sprite = sprites[id],
      let image = CIImage(
        contentsOf: URL(fileURLWithPath: sprite.path), options: [.colorSpace: NSNull()])
    else { return nil }
    loaded[id] = image
    return image
  }
}
