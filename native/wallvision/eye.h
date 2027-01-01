// عين بتعرف نفس النقطة بأي ضو: شمس الظهر، الصبح، أو المغرب.
// A small network that finds the same points of a thing in any light, where the classic features of wallvision.cpp
// see only another pattern of shine and shadow. It is XFeat (Potje et al., CVPR 2024, Apache License 2.0,
// github.com/verlab/accelerated_features), its weights unchanged, run here by hand so that Android, iPhone and the
// tools share it and no other library is needed. tools/prepare_statue.py writes the weights.
#pragma once

#include <algorithm>
#include <atomic>
#include <cmath>
#include <condition_variable>
#include <cstdint>
#include <cstring>
#include <functional>
#include <mutex>
#include <thread>
#include <vector>

#if defined(__aarch64__) || defined(_M_ARM64)
#include <arm_neon.h>
#elif defined(__AVX2__) || defined(__SSE2__) || defined(_M_X64)
#include <immintrin.h>
#endif

namespace eye {

// ------------------------------------------------------------------ a few numbers at once

#if defined(__aarch64__) || defined(_M_ARM64)
typedef float32x4_t V;
const int kV = 4;
inline V get(const float *p) { return vld1q_f32(p); }
inline void put(float *p, V a) { vst1q_f32(p, a); }
inline V all(float a) { return vdupq_n_f32(a); }
inline V add(V a, V w, V s) { return vfmaq_f32(a, w, s); }
inline V top(V a, V b) { return vmaxq_f32(a, b); }
#elif defined(__AVX2__)
typedef __m256 V;
const int kV = 8;
inline V get(const float *p) { return _mm256_loadu_ps(p); }
inline void put(float *p, V a) { _mm256_storeu_ps(p, a); }
inline V all(float a) { return _mm256_set1_ps(a); }
inline V add(V a, V w, V s) { return _mm256_fmadd_ps(w, s, a); }
inline V top(V a, V b) { return _mm256_max_ps(a, b); }
#elif defined(__SSE2__) || defined(_M_X64)
typedef __m128 V;
const int kV = 4;
inline V get(const float *p) { return _mm_loadu_ps(p); }
inline void put(float *p, V a) { _mm_storeu_ps(p, a); }
inline V all(float a) { return _mm_set1_ps(a); }
inline V add(V a, V w, V s) { return _mm_add_ps(a, _mm_mul_ps(w, s)); }
inline V top(V a, V b) { return _mm_max_ps(a, b); }
#else
typedef float V;
const int kV = 1;
inline V get(const float *p) { return *p; }
inline void put(float *p, V a) { *p = a; }
inline V all(float a) { return a; }
inline V add(V a, V w, V s) { return a + w * s; }
inline V top(V a, V b) { return a > b ? a : b; }
#endif

/// A few helpers that wait for work, so that a look takes a third of the time.
class Hands {
 public:
  explicit Hands(int n) {
    for (int i = 1; i < n; i++) team.emplace_back([this] { wait(); });
  }
  ~Hands() {
    {
      std::lock_guard<std::mutex> l(mu);
      stop = true;
    }
    go.notify_all();
    for (auto &t : team) t.join();
  }
  /// f(0) .. f(n - 1), in any order, and all are done when it returns. One caller at a time.
  void run(int n, const std::function<void(int)> &f) {
    if (team.empty() || n < 2) {
      for (int i = 0; i < n; i++) f(i);
      return;
    }
    {
      std::lock_guard<std::mutex> l(mu);
      job = &f, count = n, next = 0, busy = (int)team.size(), round++;
    }
    go.notify_all();
    for (int i; (i = next++) < n;) f(i);
    std::unique_lock<std::mutex> l(mu);
    done.wait(l, [&] { return busy == 0; });
  }

 private:
  void wait() {
    for (int seen = 0;;) {
      const std::function<void(int)> *f;
      int n;
      {
        std::unique_lock<std::mutex> l(mu);
        go.wait(l, [&] { return stop || round != seen; });
        if (stop) return;
        seen = round, f = job, n = count;
      }
      for (int i; (i = next++) < n;) (*f)(i);
      {
        std::lock_guard<std::mutex> l(mu);
        busy--;
      }
      done.notify_one();
    }
  }
  std::vector<std::thread> team;
  std::mutex mu;
  std::condition_variable go, done;
  const std::function<void(int)> *job = nullptr;
  std::atomic<int> next{0};
  int count = 0, busy = 0, round = 0;
  bool stop = false;
};

// ------------------------------------------------------------------ one layer

struct Map {  // all channels of a pixel stand together
  int w = 0, h = 0, c = 0;
  std::vector<float> d;
  void size(int w_, int h_, int c_) { w = w_, h = h_, c = c_, d.resize((size_t)w_ * h_ * c_); }
  float *row(int y) { return d.data() + (size_t)y * w * c; }
  const float *row(int y) const { return d.data() + (size_t)y * w * c; }
};

const int kWide = 16;  // channels made together

/// kWide sums for each of N places: sum of in[...] * w[...], over `lines` lines of `len` numbers.
template <int N>
inline void sums(const float *in, int step, size_t line, int lines, int len, const float *w, const float *bias, bool relu, float *out, int ostep) {
  const int R = kWide / kV;
  V a[N][R];
  for (int t = 0; t < N; t++)
    for (int r = 0; r < R; r++) a[t][r] = bias ? get(bias + r * kV) : all(0);
  for (int j = 0; j < lines; j++) {
    const float *p = in + j * line;
    for (int i = 0; i < len; i++, w += kWide) {
      V q[R];
      for (int r = 0; r < R; r++) q[r] = get(w + r * kV);
      for (int t = 0; t < N; t++) {
        const V s = all(p[t * step + i]);
        for (int r = 0; r < R; r++) a[t][r] = add(a[t][r], q[r], s);
      }
    }
  }
  const V zero = all(0);
  for (int t = 0; t < N; t++)
    for (int r = 0; r < R; r++) put(out + t * ostep + r * kV, relu ? top(a[t][r], zero) : a[t][r]);
}

struct Conv {
  int in = 0, out = 0, size = 1, stride = 1;
  bool relu = true;
  std::vector<float> w, b;  // in groups of kWide outputs

  /// src: out * in * size * size weights, then out offsets.
  const float *fill(const float *src, int in_, int out_, int size_, int stride_, bool relu_) {
    in = in_, out = out_, size = size_, stride = stride_, relu = relu_;
    const int g = (out + kWide - 1) / kWide, n = in * size * size;
    w.assign((size_t)g * kWide * n, 0);
    b.assign((size_t)g * kWide, 0);
    for (int o = 0; o < out; o++)
      for (int i = 0; i < in; i++)
        for (int k = 0; k < size * size; k++) w[((size_t)(o / kWide) * n + k * in + i) * kWide + o % kWide] = src[((size_t)o * in + i) * size * size + k];
    std::memcpy(b.data(), src + (size_t)out * n, sizeof(float) * out);
    return src + (size_t)out * n + out;
  }

  void run(const Map &a, Map &o, Hands &hands, std::vector<float> &room) const {
    const int pad = size / 2, W = a.w + 2 * pad;
    const float *src = a.d.data();
    if (pad) {
      room.assign((size_t)W * (a.h + 2 * pad) * in, 0);
      for (int y = 0; y < a.h; y++) std::memcpy(&room[((size_t)(y + pad) * W + pad) * in], a.row(y), sizeof(float) * a.w * in);
      src = room.data();
    }
    o.size((a.w + stride - 1) / stride, (a.h + stride - 1) / stride, out);
    const int n = in * size * size, groups = (out + kWide - 1) / kWide, chunk = std::max(1, o.h / 12);
    hands.run((o.h + chunk - 1) / chunk, [&](int part) {
      float some[4 * kWide];
      for (int y = part * chunk; y < std::min(o.h, (part + 1) * chunk); y++)
        for (int g = 0; g < groups; g++) {
          const float *wg = &w[(size_t)g * kWide * n], *bg = &b[(size_t)g * kWide];
          const int first = g * kWide, real = std::min(kWide, out - first);
          for (int x = 0; x < o.w;) {
            const float *p = src + ((size_t)y * stride * W + (size_t)x * stride) * in;
            float *q = o.row(y) + (size_t)x * out + first;
            const int t = x + 4 <= o.w ? 4 : 1;
            const bool whole = real == kWide;
            if (t == 4) sums<4>(p, stride * in, (size_t)W * in, size, size * in, wg, bg, relu, whole ? q : some, whole ? out : kWide);
            else sums<1>(p, stride * in, (size_t)W * in, size, size * in, wg, bg, relu, whole ? q : some, whole ? out : kWide);
            if (!whole)
              for (int i = 0; i < t; i++) std::memcpy(q + (size_t)i * out, some + i * kWide, sizeof(float) * real);
            x += t;
          }
        }
    });
  }
};

// ------------------------------------------------------------------ the network

const int kDim = 64;

struct Spot {
  float x, y, score;
};

struct Spots {
  std::vector<Spot> at;
  std::vector<float> d;  // kDim each, length 1
};

/// Descriptors that others are compared with, ready for many products at once.
struct Book {
  int n = 0;
  std::vector<float> w;
  void add(const float *d) {
    if (n % kWide == 0) w.resize(w.size() + (size_t)kDim * kWide, 0);
    float *p = &w[(size_t)(n / kWide) * kDim * kWide];
    for (int i = 0; i < kDim; i++) p[i * kWide + n % kWide] = d[i];
    n++;
  }
  int width() const { return (n + kWide - 1) / kWide * kWide; }
  /// One of them with one other.
  float product(int i, const float *d) const {
    const float *p = &w[(size_t)(i / kWide) * kDim * kWide] + i % kWide;
    float s = 0;
    for (int k = 0; k < kDim; k++) s += p[k * kWide] * d[k];
    return s;
  }
  /// out: for each of m descriptors its product with everything in the book, width() apart.
  void products(const float *d, int m, float *out) const {
    const int W = width();
    for (int i = 0; i < m;) {
      const int t = i + 4 <= m ? 4 : 1;
      for (int g = 0; g < W / kWide; g++) {
        const float *p = &w[(size_t)g * kDim * kWide];
        if (t == 4) sums<4>(d + (size_t)i * kDim, kDim, 0, 1, kDim, p, nullptr, false, out + (size_t)i * W + g * kWide, W);
        else sums<1>(d + (size_t)i * kDim, kDim, 0, 1, kDim, p, nullptr, false, out + (size_t)i * W + g * kWide, W);
      }
      i += t;
    }
  }
};

class Net {
 public:
  static const int kLayers = 27;
  static int weights() {
    int n = 0;
    for (int i = 0; i < kLayers; i++) n += shape(i)[1] * (shape(i)[0] * shape(i)[2] * shape(i)[2] + 1);
    return n;
  }

  explicit Net(const float *w) {
    for (int i = 0; i < kLayers; i++) {
      const int *s = shape(i);
      w = layer[i].fill(w, s[0], s[1], s[2], s[3], s[4] != 0);
    }
  }

  /// img: w x h, both whole multiples of 32, upright.
  void look(const float *img, int w, int h, int most, float least, Spots &out, Hands &hands) {
    // the same whatever the exposure is
    double sum = 0, sq = 0;
    const size_t n = (size_t)w * h;
    for (size_t i = 0; i < n; i++) sum += img[i];
    const double mean = sum / n;
    for (size_t i = 0; i < n; i++) sq += (img[i] - mean) * (img[i] - mean);
    const float k = (float)(1 / std::sqrt(sq / n + 1e-5)), m0 = (float)mean;
    x.size(w, h, 1);
    for (size_t i = 0; i < n; i++) x.d[i] = (img[i] - m0) * k;
    Map small, skip, a, b, x3, x4, x5;
    small.size(w / 4, h / 4, 1);
    for (int y = 0; y < small.h; y++)
      for (int u = 0; u < small.w; u++) {
        float s = 0;
        for (int j = 0; j < 4; j++)
          for (int i = 0; i < 4; i++) s += x.row(4 * y + j)[4 * u + i];
        small.row(y)[u] = s / 16;
      }
    auto go = [&](int l, const Map &p, Map &q) { layer[l].run(p, q, hands, room); };
    go(0, small, skip);
    go(1, x, a), go(2, a, b), go(3, b, a), go(4, a, b);
    for (size_t i = 0; i < b.d.size(); i++) b.d[i] += skip.d[i];
    go(5, b, a), go(6, a, b);
    go(7, b, a), go(8, a, b), go(9, b, x3);
    go(10, x3, a), go(11, a, b), go(12, b, x4);
    go(13, x4, a), go(14, a, b), go(15, b, a), go(16, a, x5);
    addUp(x4, x3), addUp(x5, x3);
    go(17, x3, a), go(18, a, b), go(19, b, feats);
    go(20, feats, a), go(21, a, b), go(22, b, trust);
    // points: each 8 x 8 square says where in it a point is, or that there is none
    Map sq8;
    sq8.size(w / 8, h / 8, 64);
    for (int y = 0; y < h; y++)
      for (int u = 0; u < w; u++) sq8.row(y / 8)[(u / 8) * 64 + (y % 8) * 8 + u % 8] = x.row(y)[u];
    go(23, sq8, a), go(24, a, b), go(25, b, a), go(26, a, b);
    heat.assign(n, 0);
    for (int y = 0; y < b.h; y++)
      for (int u = 0; u < b.w; u++) {
        const float *p = b.row(y) + u * 65;
        float big = p[0], e[65], s = 0;
        for (int i = 1; i < 65; i++) big = std::max(big, p[i]);
        for (int i = 0; i < 65; i++) e[i] = std::exp(p[i] - big), s += e[i];
        for (int i = 0; i < 64; i++) heat[(size_t)(y * 8 + i / 8) * w + u * 8 + i % 8] = e[i] / s;
      }
    for (float &v : trust.d) v = 1 / (1 + std::exp(-v));
    for (int y = 0; y < feats.h; y++)
      for (int u = 0; u < feats.w; u++) {
        float *p = feats.row(y) + (size_t)u * kDim, s = 1e-12f;
        for (int i = 0; i < kDim; i++) s += p[i] * p[i];
        s = 1 / std::sqrt(s);
        for (int i = 0; i < kDim; i++) p[i] *= s;
      }
    out.at.clear();
    for (int y = 0; y < h; y++)
      for (int u = 0; u < w; u++) {
        const float v = heat[(size_t)y * w + u];
        if (v <= least) continue;
        bool best = true;
        for (int j = std::max(0, y - 2); best && j <= std::min(h - 1, y + 2); j++)
          for (int i = std::max(0, u - 2); i <= std::min(w - 1, u + 2); i++)
            if (heat[(size_t)j * w + i] > v) {
              best = false;
              break;
            }
        if (!best) continue;
        float t;
        sample(trust, cell(u, w), cell(y, h), false, &t);
        out.at.push_back({(float)u, (float)y, v * t});
      }
    auto stronger = [](const Spot &p, const Spot &q) { return p.score > q.score; };
    if ((int)out.at.size() > most) {
      std::nth_element(out.at.begin(), out.at.begin() + most, out.at.end(), stronger);
      out.at.resize(most);
    }
    out.d.resize(out.at.size() * kDim);
    for (size_t i = 0; i < out.at.size(); i++) at(out.at[i].x, out.at[i].y, &out.d[i * kDim]);
  }

  /// The descriptor of any place in the last picture.
  void at(float u, float v, float *p) const {
    float s = 1e-12f;
    sample(feats, cell(u, feats.w * 8), cell(v, feats.h * 8), true, p);
    for (int j = 0; j < kDim; j++) s += p[j] * p[j];
    s = 1 / std::sqrt(s);
    for (int j = 0; j < kDim; j++) p[j] *= s;
  }

 private:
  static const int *shape(int i) {  // in, out, size, stride, then only what is above zero
    static const int s[kLayers][5] = {
        {1, 24, 1, 1, 0},                                                              // beside the first block
        {1, 4, 3, 1, 1},    {4, 8, 3, 2, 1},     {8, 8, 3, 1, 1},     {8, 24, 3, 2, 1},    // 1/4
        {24, 24, 3, 1, 1},  {24, 24, 3, 1, 1},                                             //
        {24, 64, 3, 2, 1},  {64, 64, 3, 1, 1},   {64, 64, 1, 1, 1},                        // 1/8
        {64, 64, 3, 2, 1},  {64, 64, 3, 1, 1},   {64, 64, 3, 1, 1},                        // 1/16
        {64, 128, 3, 2, 1}, {128, 128, 3, 1, 1}, {128, 128, 3, 1, 1}, {128, 64, 1, 1, 1},  // 1/32
        {64, 64, 3, 1, 1},  {64, 64, 3, 1, 1},   {64, 64, 1, 1, 0},                        // together
        {64, 64, 1, 1, 1},  {64, 64, 1, 1, 1},   {64, 1, 1, 1, 0},                         // how far to trust it
        {64, 64, 1, 1, 1},  {64, 64, 1, 1, 1},   {64, 64, 1, 1, 1},   {64, 65, 1, 1, 0}};  // where the points are
    return s[i];
  }
  /// A pixel's place among the 8 x 8 squares, as the network was taught.
  static float cell(float u, int w) { return u / (w - 1) * (w / 8) - 0.5f; }

  static void sample(const Map &m, float x, float y, bool smooth, float *out) {
    const int xi = (int)std::floor(x), yi = (int)std::floor(y);
    const float fx = x - xi, fy = y - yi;
    float a[4], b[4];
    const int from = smooth ? -1 : 0, to = smooth ? 2 : 1;
    auto curve = [&](float t, float *o) {
      if (!smooth) {
        o[1] = 1 - t, o[2] = t;
        return;
      }
      const float A = -0.75f, r = t + 1, s = 1 - t, q = 2 - t;
      o[0] = ((A * r - 5 * A) * r + 8 * A) * r - 4 * A;
      o[1] = ((A + 2) * t - (A + 3)) * t * t + 1;
      o[2] = ((A + 2) * s - (A + 3)) * s * s + 1;
      o[3] = ((A * q - 5 * A) * q + 8 * A) * q - 4 * A;
    };
    curve(fx, a), curve(fy, b);
    for (int i = 0; i < m.c; i++) out[i] = 0;
    for (int j = from; j <= to; j++)
      for (int i = from; i <= to; i++) {
        const float k = a[i + 1] * b[j + 1];
        const float *p = m.row(std::min(m.h - 1, std::max(0, yi + j))) + (size_t)std::min(m.w - 1, std::max(0, xi + i)) * m.c;
        for (int c = 0; c < m.c; c++) out[c] += k * p[c];
      }
  }

  /// o += a, made as big as o.
  static void addUp(const Map &a, Map &o) {
    const float kx = (float)a.w / o.w, ky = (float)a.h / o.h;
    for (int y = 0; y < o.h; y++) {
      const float v = std::max(0.0f, (y + 0.5f) * ky - 0.5f);
      const int y0 = std::min((int)v, a.h - 1), y1 = std::min(y0 + 1, a.h - 1);
      const float fy = v - y0;
      for (int x = 0; x < o.w; x++) {
        const float u = std::max(0.0f, (x + 0.5f) * kx - 0.5f);
        const int x0 = std::min((int)u, a.w - 1), x1 = std::min(x0 + 1, a.w - 1);
        const float fx = u - x0;
        const float *p = a.row(y0) + x0 * a.c, *q = a.row(y0) + x1 * a.c, *r = a.row(y1) + x0 * a.c, *s = a.row(y1) + x1 * a.c;
        float *t = o.row(y) + x * o.c;
        for (int c = 0; c < o.c; c++) t[c] += (1 - fy) * ((1 - fx) * p[c] + fx * q[c]) + fy * ((1 - fx) * r[c] + fx * s[c]);
      }
    }
  }

  Conv layer[kLayers];
  Map x, feats, trust;
  std::vector<float> room, heat;
};

}  // namespace eye
