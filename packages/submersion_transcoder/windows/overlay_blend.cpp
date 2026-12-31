#include "overlay_blend.h"

#define NOMINMAX
#include <windows.h>

#include <wincodec.h>
#include <wrl/client.h>

#include <algorithm>
#include <cmath>
#include <set>

namespace submersion_transcoder {

using Microsoft::WRL::ComPtr;

OverlayRect OverlayPlacement::RectAt(double ms) const {
  if (keys.empty()) return {};
  if (ms <= keys.front().time_ms) return keys.front().rect;
  if (ms >= keys.back().time_ms) return keys.back().rect;
  size_t i = 1;
  while (i < keys.size() && keys[i].time_ms < ms) ++i;
  const OverlayKey& lo = keys[i - 1];
  const OverlayKey& hi = keys[i];
  const double t = (ms - lo.time_ms) / (hi.time_ms - lo.time_ms);
  auto mix = [t](double a, double b) { return a + (b - a) * t; };
  return {mix(lo.rect.left, hi.rect.left), mix(lo.rect.top, hi.rect.top),
          mix(lo.rect.width, hi.rect.width),
          mix(lo.rect.height, hi.rect.height)};
}

OverlayCanvas::OverlayCanvas(OverlaySpec spec, uint32_t width, uint32_t height)
    : spec_(std::move(spec)), width_(width), height_(height) {
  a_ = spec_.turn[0];
  b_ = spec_.turn[1];
  c_ = spec_.turn[2];
  d_ = spec_.turn[3];
  // The rotation alone, moved so the stored frame lands at the displayed
  // frame's origin (the matrix's own translation is in source pixels).
  const double xs[4] = {0, static_cast<double>(width), 0,
                        static_cast<double>(width)};
  const double ys[4] = {0, 0, static_cast<double>(height),
                        static_cast<double>(height)};
  double min_x = 1e300, min_y = 1e300;
  for (int i = 0; i < 4; ++i) {
    min_x = std::min(min_x, a_ * xs[i] + c_ * ys[i]);
    min_y = std::min(min_y, b_ * xs[i] + d_ * ys[i]);
  }
  tx_ = -min_x;
  ty_ = -min_y;
  canvas_.assign(static_cast<size_t>(width) * height * 4, uint8_t{0});
}

const uint8_t* OverlayCanvas::At(double ms) {
  std::vector<std::pair<int, OverlayRect>> active;
  for (const auto& p : spec_.placements) {
    if (p.ActiveAt(ms)) active.emplace_back(p.sprite_id, p.RectAt(ms));
  }
  if (active == drawn_) return any_drawn_ ? canvas_.data() : nullptr;
  drawn_ = active;

  std::set<int> used;
  for (const auto& [id, rect] : active) used.insert(id);
  for (auto it = loaded_.begin(); it != loaded_.end();) {
    it = used.count(it->first) ? std::next(it) : loaded_.erase(it);
  }
  std::fill(canvas_.begin(), canvas_.end(), uint8_t{0});
  any_drawn_ = false;
  for (const auto& [id, rect] : active) {
    if (const Pixels* sprite = Load(id)) {
      Draw(*sprite, rect);
      any_drawn_ = true;
    }
  }
  return any_drawn_ ? canvas_.data() : nullptr;
}

const OverlayCanvas::Pixels* OverlayCanvas::Load(int id) {
  auto found = loaded_.find(id);
  if (found != loaded_.end()) return &found->second;
  const OverlaySpriteRef* ref = nullptr;
  for (const auto& s : spec_.sprites) {
    if (s.id == id) ref = &s;
  }
  if (!ref) return nullptr;
  ComPtr<IWICImagingFactory> factory;
  ComPtr<IWICBitmapDecoder> decoder;
  ComPtr<IWICBitmapFrameDecode> frame;
  ComPtr<IWICBitmapSource> converted;
  if (FAILED(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                              CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&factory))) ||
      FAILED(factory->CreateDecoderFromFilename(
          ref->path.c_str(), nullptr, GENERIC_READ,
          WICDecodeMetadataCacheOnDemand, &decoder)) ||
      FAILED(decoder->GetFrame(0, &frame)) ||
      FAILED(WICConvertBitmapSource(GUID_WICPixelFormat32bppPBGRA, frame.Get(),
                                    &converted))) {
    return nullptr;
  }
  UINT w = 0, h = 0;
  converted->GetSize(&w, &h);
  Pixels pixels;
  pixels.width = static_cast<int>(w);
  pixels.height = static_cast<int>(h);
  pixels.rgba.resize(static_cast<size_t>(w) * h * 4);
  if (FAILED(converted->CopyPixels(nullptr, w * 4,
                                   static_cast<UINT>(pixels.rgba.size()),
                                   pixels.rgba.data()))) {
    return nullptr;
  }
  // BGRA to RGBA.
  for (size_t i = 0; i < pixels.rgba.size(); i += 4) {
    std::swap(pixels.rgba[i], pixels.rgba[i + 2]);
  }
  return &loaded_.emplace(id, std::move(pixels)).first->second;
}

void OverlayCanvas::Draw(const Pixels& sprite, const OverlayRect& rect) {
  if (rect.width <= 0 || rect.height <= 0) return;
  // Stored from display is the inverse of the turn (a rotation by a
  // multiple of 90 degrees, so its determinant is +/-1).
  const double det = a_ * d_ - b_ * c_;
  if (det == 0) return;
  auto to_stored = [&](double x, double y, double* sx, double* sy) {
    const double dx = x - tx_, dy = y - ty_;
    *sx = (d_ * dx - c_ * dy) / det;
    *sy = (-b_ * dx + a_ * dy) / det;
  };
  double min_x = 1e300, min_y = 1e300, max_x = -1e300, max_y = -1e300;
  const double cx[4] = {rect.left, rect.left + rect.width, rect.left,
                        rect.left + rect.width};
  const double cy[4] = {rect.top, rect.top, rect.top + rect.height,
                        rect.top + rect.height};
  for (int i = 0; i < 4; ++i) {
    double sx, sy;
    to_stored(cx[i], cy[i], &sx, &sy);
    min_x = std::min(min_x, sx);
    max_x = std::max(max_x, sx);
    min_y = std::min(min_y, sy);
    max_y = std::max(max_y, sy);
  }
  const int x0 = std::max(0, static_cast<int>(std::floor(min_x)));
  const int y0 = std::max(0, static_cast<int>(std::floor(min_y)));
  const int x1 = std::min(static_cast<int>(width_),
                          static_cast<int>(std::ceil(max_x)));
  const int y1 = std::min(static_cast<int>(height_),
                          static_cast<int>(std::ceil(max_y)));
  const double su = sprite.width / rect.width;
  const double sv = sprite.height / rect.height;
  for (int y = y0; y < y1; ++y) {
    for (int x = x0; x < x1; ++x) {
      // The stored pixel's centre, in display pixels, in sprite pixels.
      const double px = x + 0.5, py = y + 0.5;
      const double dx = a_ * px + c_ * py + tx_;
      const double dy = b_ * px + d_ * py + ty_;
      const double u = (dx - rect.left) * su - 0.5;
      const double v = (dy - rect.top) * sv - 0.5;
      if (u < -0.5 || v < -0.5 || u > sprite.width - 0.5 ||
          v > sprite.height - 0.5) {
        continue;
      }
      // Bilinear, edges clamped.
      const int u0 = std::clamp(static_cast<int>(std::floor(u)), 0,
                                sprite.width - 1);
      const int v0 = std::clamp(static_cast<int>(std::floor(v)), 0,
                                sprite.height - 1);
      const int u1 = std::min(u0 + 1, sprite.width - 1);
      const int v1 = std::min(v0 + 1, sprite.height - 1);
      const double fu = std::clamp(u - u0, 0.0, 1.0);
      const double fv = std::clamp(v - v0, 0.0, 1.0);
      double src[4];
      for (int ch = 0; ch < 4; ++ch) {
        auto at = [&](int uu, int vv) {
          return static_cast<double>(
              sprite.rgba[(static_cast<size_t>(vv) * sprite.width + uu) * 4 +
                          ch]);
        };
        src[ch] = (at(u0, v0) * (1 - fu) + at(u1, v0) * fu) * (1 - fv) +
                  (at(u0, v1) * (1 - fu) + at(u1, v1) * fu) * fv;
      }
      uint8_t* dst = &canvas_[(static_cast<size_t>(y) * width_ + x) * 4];
      const double keep = 1.0 - src[3] / 255.0;
      for (int ch = 0; ch < 4; ++ch) {
        dst[ch] = static_cast<uint8_t>(
            std::lround(std::clamp(src[ch] + dst[ch] * keep, 0.0, 255.0)));
      }
    }
  }
}

}  // namespace submersion_transcoder
