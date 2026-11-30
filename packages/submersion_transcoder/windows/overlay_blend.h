#ifndef FLUTTER_PLUGIN_SUBMERSION_TRANSCODER_OVERLAY_BLEND_H_
#define FLUTTER_PLUGIN_SUBMERSION_TRANSCODER_OVERLAY_BLEND_H_

#include <cstdint>
#include <map>
#include <string>
#include <vector>

namespace submersion_transcoder {

// A rectangle in display pixels of the output frame, top-left origin.
struct OverlayRect {
  double left = 0, top = 0, width = 0, height = 0;
  bool operator==(const OverlayRect& o) const {
    return left == o.left && top == o.top && width == o.width &&
           height == o.height;
  }
};

struct OverlayKey {
  double time_ms = 0;
  OverlayRect rect;
};

// A sprite the app drew (issue #5143): a PNG with alpha.
struct OverlaySpriteRef {
  int id = 0;
  std::wstring path;
  int width = 0, height = 0;
};

// A sprite drawn from start_ms up to end_ms, at a rect moving linearly
// between its keys (sorted by time). Mirrors the Dart OverlayPlacement.
struct OverlayPlacement {
  int sprite_id = 0;
  double start_ms = 0, end_ms = 0;
  std::vector<OverlayKey> keys;
  bool ActiveAt(double ms) const { return ms >= start_ms && ms < end_ms; }
  OverlayRect RectAt(double ms) const;
};

// Everything an export draws over its frames, plus the source track's
// display matrix (a, b, c, d of its tkhd), which turns stored frames into
// displayed ones: the app lays the overlay out on the displayed frame.
struct OverlaySpec {
  std::vector<OverlaySpriteRef> sprites;
  std::vector<OverlayPlacement> placements;
  double turn[4] = {1, 0, 0, 1};
  bool empty() const { return placements.empty(); }
};

// The overlay for each frame time, as a premultiplied RGBA canvas the size
// of the STORED output frame (unturned): every active sprite turned back by
// the inverse of the track's rotation. Redrawn only when what is drawn, or
// where, changes; sprites are decoded on first use and let go once nothing
// active uses them. COM must be initialised on the calling thread.
class OverlayCanvas {
 public:
  OverlayCanvas(OverlaySpec spec, uint32_t width, uint32_t height);

  // The canvas at `ms`, or nullptr when nothing is drawn then.
  const uint8_t* At(double ms);

 private:
  struct Pixels {
    int width = 0, height = 0;
    std::vector<uint8_t> rgba;  // premultiplied
  };
  const Pixels* Load(int id);
  void Draw(const Pixels& sprite, const OverlayRect& rect);

  OverlaySpec spec_;
  uint32_t width_, height_;
  // Display from stored, top-left pixels: x' = a x + c y + tx, y' = b x +
  // d y + ty.
  double a_, b_, c_, d_, tx_, ty_;
  std::vector<uint8_t> canvas_;
  std::vector<std::pair<int, OverlayRect>> drawn_;
  bool any_drawn_ = false;
  std::map<int, Pixels> loaded_;
};

}  // namespace submersion_transcoder

#endif  // FLUTTER_PLUGIN_SUBMERSION_TRANSCODER_OVERLAY_BLEND_H_
