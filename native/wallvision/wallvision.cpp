#include "wallvision.h"

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cmath>
#include <condition_variable>
#include <cstring>
#include <deque>
#include <initializer_list>
#include <memory>
#include <mutex>
#include <thread>
#include <vector>

namespace {

// ------------------------------------------------------------------ small maths

struct V3 {
  double x, y, z;
};
inline V3 operator+(V3 a, V3 b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
inline V3 operator-(V3 a, V3 b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
inline V3 operator*(V3 a, double k) { return {a.x * k, a.y * k, a.z * k}; }
inline double dot(V3 a, V3 b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
inline V3 cross(V3 a, V3 b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
inline double norm(V3 a) { return std::sqrt(dot(a, a)); }
inline V3 unit(V3 a) { return a * (1.0 / std::max(1e-12, norm(a))); }

struct Pose {
  double r[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
  V3 t{0, 0, 0};
  // The lens as the wall itself shows it, against the numbers of the phone. Some phones tell the wrong ones, and a
  // photo of the wall was taken with another lens.
  double zoom = 1;
  V3 rot(V3 p) const {
    return {r[0] * p.x + r[1] * p.y + r[2] * p.z, r[3] * p.x + r[4] * p.y + r[5] * p.z, r[6] * p.x + r[7] * p.y + r[8] * p.z};
  }
  V3 at(V3 p) const { return rot(p) + t; }
  V3 back(V3 v) const {
    return {r[0] * v.x + r[3] * v.y + r[6] * v.z, r[1] * v.x + r[4] * v.y + r[7] * v.z, r[2] * v.x + r[5] * v.y + r[8] * v.z};
  }
  V3 eye() const { return back(t) * -1.0; }
};

void mul3(const double *a, const double *b, double *o) {
  double t[9];
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) t[i * 3 + j] = a[i * 3] * b[j] + a[i * 3 + 1] * b[3 + j] + a[i * 3 + 2] * b[6 + j];
  std::memcpy(o, t, sizeof t);
}

void expSo3(V3 w, double *r) {
  const double a = norm(w);
  const double s = a < 1e-9 ? 1.0 : std::sin(a) / a, c = a < 1e-9 ? 0.5 : (1 - std::cos(a)) / (a * a);
  const double x = w.x, y = w.y, z = w.z;
  r[0] = 1 - c * (y * y + z * z), r[1] = -s * z + c * x * y, r[2] = s * y + c * x * z;
  r[3] = s * z + c * x * y, r[4] = 1 - c * (x * x + z * z), r[5] = -s * x + c * y * z;
  r[6] = -s * y + c * x * z, r[7] = s * x + c * y * z, r[8] = 1 - c * (x * x + y * y);
}

/// new = exp(d) * old, on the camera side.
Pose nudge(const Pose &p, const double *d) {
  double e[9];
  expSo3({d[0], d[1], d[2]}, e);
  Pose q;
  mul3(e, p.r, q.r);
  Pose tmp;
  std::memcpy(tmp.r, e, sizeof e);
  q.t = tmp.rot(p.t) + V3{d[3], d[4], d[5]};
  q.zoom = p.zoom;
  // keep it a rotation
  V3 a = unit({q.r[0], q.r[1], q.r[2]}), b{q.r[3], q.r[4], q.r[5]};
  b = unit(b - a * dot(a, b));
  const V3 c = cross(a, b);
  const double rr[9] = {a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z};
  std::memcpy(q.r, rr, sizeof rr);
  return q;
}

/// Made of numbers, and really a rotation.
bool sound(const Pose &p) {
  double sum = 0;
  for (double v : p.r) sum += v * v;
  return std::fabs(sum - 3) < 0.01 && std::isfinite(p.t.x + p.t.y + p.t.z);
}

bool solve6(double *A, double *b) {  // Cholesky, in place
  for (int i = 0; i < 6; i++) {
    for (int j = 0; j <= i; j++) {
      double s = A[i * 6 + j];
      for (int k = 0; k < j; k++) s -= A[i * 6 + k] * A[j * 6 + k];
      if (i == j) {
        if (s <= 1e-12) return false;
        A[i * 6 + i] = std::sqrt(s);
      } else {
        A[i * 6 + j] = s / A[j * 6 + j];
      }
    }
  }
  for (int i = 0; i < 6; i++) {
    for (int k = 0; k < i; k++) b[i] -= A[i * 6 + k] * b[k];
    b[i] /= A[i * 6 + i];
  }
  for (int i = 5; i >= 0; i--) {
    for (int k = i + 1; k < 6; k++) b[i] -= A[k * 6 + i] * b[k];
    b[i] /= A[i * 6 + i];
  }
  return true;
}

struct Cam {
  double fx, fy, cx, cy;
  int w, h;
};

struct Match {
  V3 p;         // on the model
  double u, v;  // in the image
  double w = 1;
  double err = 0;
};

Cam zoomed(Cam K, double zoom) {
  K.fx *= zoom, K.fy *= zoom;
  return K;
}

/// Robust pose from points: Gauss-Newton with a Tukey weight. Returns the points within `width` pixels.
/// left: how badly they fit in the end.
int refine(Pose &pose, std::vector<Match> &ms, const Cam &lens, double width, int rounds, double *left = nullptr) {
  const Cam K = zoomed(lens, pose.zoom);
  double lambda = 1e-6;
  auto cost = [&](const Pose &p) {
    double c = 0;
    for (const auto &m : ms) {
      const V3 q = p.at(m.p);
      if (q.z < 1e-4) {
        c += m.w;
        continue;
      }
      const double du = K.fx * q.x / q.z + K.cx - m.u, dv = K.fy * q.y / q.z + K.cy - m.v;
      const double e = (du * du + dv * dv) / (width * width);
      c += m.w * (e < 1 ? 1 - (1 - e) * (1 - e) * (1 - e) : 1);
    }
    return c;
  };
  double best = cost(pose);
  for (int it = 0; it < rounds; it++) {
    double A[36] = {0}, b[6] = {0};
    for (const auto &m : ms) {
      const V3 q = pose.at(m.p);
      if (q.z < 1e-4) continue;
      const double iz = 1 / q.z, x = q.x * iz, y = q.y * iz;
      const double du = K.fx * x + K.cx - m.u, dv = K.fy * y + K.cy - m.v;
      const double e = (du * du + dv * dv) / (width * width);
      if (e >= 1) continue;
      const double w = m.w * (1 - e) * (1 - e);
      const double ju[6] = {-K.fx * x * y, K.fx * (1 + x * x), -K.fx * y, K.fx * iz, 0, -K.fx * x * iz};
      const double jv[6] = {-K.fy * (1 + y * y), K.fy * x * y, K.fy * x, 0, K.fy * iz, -K.fy * y * iz};
      for (int i = 0; i < 6; i++) {
        b[i] -= w * (ju[i] * du + jv[i] * dv);
        for (int j = 0; j <= i; j++) A[i * 6 + j] += w * (ju[i] * ju[j] + jv[i] * jv[j]);
      }
    }
    for (int i = 0; i < 6; i++) A[i * 6 + i] *= 1 + lambda, A[i * 6 + i] += 1e-9;
    if (!solve6(A, b)) break;
    const Pose next = nudge(pose, b);
    const double c = cost(next);
    if (c < best) {
      const bool done = best - c < 1e-7 * best;
      pose = next;
      best = c;
      lambda = std::max(1e-9, lambda * 0.2);
      if (done) break;
    } else {
      lambda = std::max(1e-4, lambda * 20);
      if (lambda > 1e4) break;
    }
  }
  if (left) *left = best;
  int n = 0;
  for (auto &m : ms) {
    const V3 q = pose.at(m.p);
    m.err = q.z < 1e-4 ? 1e9 : std::hypot(K.fx * q.x / q.z + K.cx - m.u, K.fy * q.y / q.z + K.cy - m.v);
    n += m.err < width;
  }
  return n;
}

/// Camera poses from three points (Grunert). At most four answers.
int p3p(const V3 *P, const V3 *f, Pose *out) {
  const double a2 = dot(P[1] - P[2], P[1] - P[2]), b2 = dot(P[0] - P[2], P[0] - P[2]), c2 = dot(P[0] - P[1], P[0] - P[1]);
  if (a2 < 1e-12 || b2 < 1e-12 || c2 < 1e-12) return 0;
  const double ca = dot(f[1], f[2]), cb = dot(f[0], f[2]), cg = dot(f[0], f[1]);
  const double q = (a2 - c2) / b2, s = (a2 + c2) / b2;
  double A[5];
  A[4] = (q - 1) * (q - 1) - 4 * c2 / b2 * ca * ca;
  A[3] = 4 * (q * (1 - q) * cb - (1 - s) * ca * cg + 2 * c2 / b2 * ca * ca * cb);
  A[2] = 2 * (q * q - 1 + 2 * q * q * cb * cb + 2 * (b2 - c2) / b2 * ca * ca - 4 * s * ca * cb * cg + 2 * (b2 - a2) / b2 * cg * cg);
  A[1] = 4 * (-q * (1 + q) * cb + 2 * a2 / b2 * cg * cg * cb - (1 - s) * ca * cg);
  A[0] = (1 + q) * (1 + q) - 4 * a2 / b2 * cg * cg;
  if (std::fabs(A[4]) < 1e-12) return 0;
  // all four roots together (Durand-Kerner)
  double re[4], im[4];
  const double B[4] = {A[0] / A[4], A[1] / A[4], A[2] / A[4], A[3] / A[4]};
  double radius = 0;
  for (double v : B) radius = std::max(radius, std::fabs(v));
  radius = std::min(1 + radius, 4.0);
  for (int i = 0; i < 4; i++) re[i] = radius * std::cos(0.4 + 1.5707963 * i), im[i] = radius * std::sin(0.4 + 1.5707963 * i);
  for (int it = 0; it < 40; it++) {
    double moved = 0;
    for (int i = 0; i < 4; i++) {
      double pr = 1, pi = 0;
      for (int k = 3; k >= 0; k--) {
        const double nr = pr * re[i] - pi * im[i] + B[k], ni = pr * im[i] + pi * re[i];
        pr = nr, pi = ni;
      }
      double dr = 1, di = 0;
      for (int j = 0; j < 4; j++)
        if (j != i) {
          const double xr = re[i] - re[j], xi = im[i] - im[j];
          const double nr = dr * xr - di * xi, ni = dr * xi + di * xr;
          dr = nr, di = ni;
        }
      const double dd = dr * dr + di * di;
      if (dd < 1e-30) continue;
      const double gr = (pr * dr + pi * di) / dd, gi = (pi * dr - pr * di) / dd;
      re[i] -= gr, im[i] -= gi;
      moved = std::max(moved, std::fabs(gr) + std::fabs(gi));
    }
    if (moved < 1e-10) break;
  }
  int n = 0;
  for (int i = 0; i < 4; i++) {
    if (std::fabs(im[i]) > 1e-4 * (1 + std::fabs(re[i])) || re[i] <= 0) continue;
    const double v = re[i], den = 2 * (cg - v * ca);
    if (std::fabs(den) < 1e-9) continue;
    const double u = ((-1 + q) * v * v - 2 * q * cb * v + 1 + q) / den;
    if (u <= 0) continue;
    const double s1s = b2 / (1 + v * v - 2 * v * cb);
    if (!(s1s > 0)) continue;
    const double s1 = std::sqrt(s1s);
    const V3 X[3] = {f[0] * s1, f[1] * (u * s1), f[2] * (v * s1)};
    auto frame = [](const V3 *p, double *m) {
      const V3 x = unit(p[1] - p[0]), z = unit(cross(x, p[2] - p[0])), y = cross(z, x);
      const double r[9] = {x.x, y.x, z.x, x.y, y.y, z.y, x.z, y.z, z.z};
      std::memcpy(m, r, sizeof r);
    };
    double Fc[9], Fw[9], FwT[9];
    frame(X, Fc);
    frame(P, Fw);
    for (int r = 0; r < 3; r++)
      for (int c = 0; c < 3; c++) FwT[r * 3 + c] = Fw[c * 3 + r];
    Pose &o = out[n];
    mul3(Fc, FwT, o.r);
    o.t = {0, 0, 0};
    o.t = X[0] - o.rot(P[0]);
    if (sound(o)) n++;  // two of the three can be the same place in the picture
  }
  return n;
}

// ------------------------------------------------------------------ pictures

struct Gray {
  int w = 0, h = 0;
  std::vector<float> d;
  Gray() = default;
  Gray(int w_, int h_) : w(w_), h(h_), d((size_t)w_ * h_) {}
  const float *row(int y) const { return d.data() + (size_t)y * w; }
  float *row(int y) { return d.data() + (size_t)y * w; }
};

Gray half(const Gray &a) {  // 2x2 mean
  Gray o(a.w / 2, a.h / 2);
  for (int y = 0; y < o.h; y++) {
    const float *p = a.row(2 * y), *q = a.row(2 * y + 1);
    float *r = o.row(y);
    for (int x = 0; x < o.w; x++) r[x] = 0.25f * (p[2 * x] + p[2 * x + 1] + q[2 * x] + q[2 * x + 1]);
  }
  return o;
}

/// The picture as floats, made smaller by whole steps until its long side is at most `side`. K follows.
Gray load(const uint8_t *g, int w, int h, int stride, int side, Cam *K) {
  int f = 1;
  while (std::max(w, h) / (f + 1) >= side) f++;
  Gray o(w / f, h / f);
  const float k = 1.0f / (f * f);
  for (int y = 0; y < o.h; y++) {
    float *r = o.row(y);
    if (f == 1) {
      const uint8_t *p = g + (size_t)y * stride;
      for (int x = 0; x < o.w; x++) r[x] = p[x];
    } else {
      for (int x = 0; x < o.w; x++) {
        int s = 0;
        for (int j = 0; j < f; j++) {
          const uint8_t *p = g + (size_t)(y * f + j) * stride + x * f;
          for (int i = 0; i < f; i++) s += p[i];
        }
        r[x] = s * k;
      }
    }
  }
  if (K) {
    K->fx /= f, K->fy /= f;
    K->cx = (K->cx + 0.5) / f - 0.5, K->cy = (K->cy + 0.5) / f - 0.5;
    K->w = o.w, K->h = o.h;
  }
  return o;
}

void blur(const Gray &a, Gray &o, float sigma) {
  const int r = std::max(1, (int)std::ceil(3.2f * sigma));
  std::vector<float> k(r + 1);
  float s = 0;
  for (int i = 0; i <= r; i++) k[i] = std::exp(-0.5f * i * i / (sigma * sigma)), s += i ? 2 * k[i] : k[i];
  for (float &v : k) v /= s;
  Gray t(a.w, a.h);
  if (o.w != a.w || o.h != a.h) o = Gray(a.w, a.h);
  std::vector<float> pad(a.w + 2 * r);
  for (int y = 0; y < a.h; y++) {
    const float *p = a.row(y);
    std::memcpy(pad.data() + r, p, sizeof(float) * a.w);
    for (int i = 0; i < r; i++) pad[r - 1 - i] = p[std::min(i, a.w - 1)], pad[r + a.w + i] = p[std::max(0, a.w - 1 - i)];
    float *q = t.row(y);
    const float *c = pad.data() + r;
    for (int x = 0; x < a.w; x++) q[x] = k[0] * c[x];
    for (int i = 1; i <= r; i++) {
      const float ki = k[i];
      for (int x = 0; x < a.w; x++) q[x] += ki * (c[x - i] + c[x + i]);
    }
  }
  auto clampRow = [&](int y) { return t.row(y < 0 ? std::min(-y - 1, a.h - 1) : y >= a.h ? std::max(0, 2 * a.h - 1 - y) : y); };
  for (int y = 0; y < a.h; y++) {
    float *q = o.row(y);
    const float *c = t.row(y);
    for (int x = 0; x < a.w; x++) q[x] = k[0] * c[x];
    for (int i = 1; i <= r; i++) {
      const float *u = clampRow(y - i), *v = clampRow(y + i);
      const float ki = k[i];
      for (int x = 0; x < a.w; x++) q[x] += ki * (u[x] + v[x]);
    }
  }
}

// ------------------------------------------------------------------ features (SIFT, square-rooted)

struct Feature {
  float x, y, size, angle, strength;
  uint8_t d[128];
};

const int kScales = 3;
const float kSigma = 1.6f;

void describe(const Gray &g, float x, float y, float sigma, float angle, uint8_t *out) {
  float hist[6][6][9];
  std::memset(hist, 0, sizeof hist);
  const float c = std::cos(angle), s = std::sin(angle), cell = 3 * sigma;
  const int R = std::min((int)std::lround(cell * 1.41421356f * 2.5f), (int)std::hypot(g.w, g.h));
  const int xi = (int)std::lround(x), yi = (int)std::lround(y);
  const float fx = x - xi, fy = y - yi, wk = -1.0f / 8.0f, turn = 8 / 6.28318531f;
  for (int j = -R; j <= R; j++) {
    const int yy = yi + j;
    if (yy < 1 || yy >= g.h - 1) continue;
    const float *p = g.row(yy);
    for (int i = -R; i <= R; i++) {
      const int xx = xi + i;
      if (xx < 1 || xx >= g.w - 1) continue;
      const float dx = i - fx, dy = j - fy;
      const float u = (c * dx + s * dy) / cell, v = (-s * dx + c * dy) / cell;
      const float bu = u + 1.5f, bv = v + 1.5f;
      if (bu <= -1 || bu >= 4 || bv <= -1 || bv >= 4) continue;
      const float gx = p[xx + 1] - p[xx - 1], gy = p[xx + g.w] - p[xx - g.w];
      const float m = std::sqrt(gx * gx + gy * gy) * std::exp(wk * (u * u + v * v));
      float o = (std::atan2(gy, gx) - angle) * turn;
      while (o < 0) o += 8;
      while (o >= 8) o -= 8;
      const int iu = (int)std::floor(bu), iv = (int)std::floor(bv), io = (int)o;
      const float ru = bu - iu, rv = bv - iv, ro = o - io;
      const float m1 = m * ru, m0 = m - m1, m11 = m1 * rv, m10 = m1 - m11, m01 = m0 * rv, m00 = m0 - m01;
      float *h00 = hist[iv + 1][iu + 1], *h01 = hist[iv + 2 > 5 ? 5 : iv + 2][iu + 1];
      float *h10 = hist[iv + 1][iu + 2], *h11 = hist[iv + 2 > 5 ? 5 : iv + 2][iu + 2];
      h00[io] += m00 * (1 - ro), h00[io + 1] += m00 * ro;
      h01[io] += m01 * (1 - ro), h01[io + 1] += m01 * ro;
      h10[io] += m10 * (1 - ro), h10[io + 1] += m10 * ro;
      h11[io] += m11 * (1 - ro), h11[io + 1] += m11 * ro;
    }
  }
  float v[128], n = 0;
  int k = 0;
  for (int a = 1; a <= 4; a++)
    for (int b = 1; b <= 4; b++) {
      hist[a][b][0] += hist[a][b][8];
      for (int o = 0; o < 8; o++) v[k] = hist[a][b][o], n += v[k] * v[k], k++;
    }
  n = 0.2f * std::sqrt(n);
  float sum = 1e-9f;
  for (float &q : v) q = std::min(q, n), sum += q;
  for (int i = 0; i < 128; i++) out[i] = (uint8_t)std::min(255.0f, 512.0f * std::sqrt(v[i] / sum) + 0.5f);
}

std::vector<Feature> features(const Gray &src, bool upsample, int max, float peak = 1.1f) {
  std::vector<Feature> out;
  Gray base;
  float unitSize = 1;
  if (upsample) {
    Gray up(src.w * 2, src.h * 2);
    for (int y = 0; y < up.h; y++) {
      const float sy = std::max(0.0f, y * 0.5f - 0.25f);
      const int y0 = std::min((int)sy, src.h - 1), y1 = std::min(y0 + 1, src.h - 1);
      const float fy = sy - y0;
      for (int x = 0; x < up.w; x++) {
        const float sx = std::max(0.0f, x * 0.5f - 0.25f);
        const int x0 = std::min((int)sx, src.w - 1), x1 = std::min(x0 + 1, src.w - 1);
        const float fx = sx - x0;
        up.row(y)[x] = (1 - fy) * ((1 - fx) * src.row(y0)[x0] + fx * src.row(y0)[x1]) + fy * ((1 - fx) * src.row(y1)[x0] + fx * src.row(y1)[x1]);
      }
    }
    blur(up, base, std::sqrt(kSigma * kSigma - 1.0f));
    unitSize = 0.5f;
  } else {
    blur(src, base, std::sqrt(kSigma * kSigma - 0.25f));
  }
  const float k = std::pow(2.0f, 1.0f / kScales);
  struct Raw {
    float x, y, s, strength;
    int layer;
  };
  std::vector<Gray> g(kScales + 3), dog(kScales + 2);
  for (float unitNow = unitSize; std::min(base.w, base.h) >= 24; unitNow *= 2) {
    g[0] = base;
    for (int i = 1; i < kScales + 3; i++) {
      const float a = kSigma * std::pow(k, (float)(i - 1)), b = a * k;
      blur(g[i - 1], g[i], std::sqrt(b * b - a * a));
      dog[i - 1] = Gray(base.w, base.h);
      for (size_t j = 0; j < dog[i - 1].d.size(); j++) dog[i - 1].d[j] = g[i].d[j] - g[i - 1].d[j];
    }
    const int W = base.w, H = base.h;
    std::vector<Raw> raw;
    for (int l = 1; l <= kScales; l++) {
      for (int y = 6; y < H - 6; y++) {
        const float *p = dog[l].row(y), *a = dog[l - 1].row(y), *b = dog[l + 1].row(y);
        for (int x = 6; x < W - 6; x++) {
          const float v = p[x];
          if (std::fabs(v) < 0.8f * peak) continue;
          bool ok = true;
          if (v > 0) {
            for (int j = -1; ok && j <= 1; j++)
              for (int i = -1; i <= 1; i++) {
                const int q = x + i + j * W;
                if (a[q] > v || b[q] > v || p[q] > v) {
                  ok = false;
                  break;
                }
              }
          } else {
            for (int j = -1; ok && j <= 1; j++)
              for (int i = -1; i <= 1; i++) {
                const int q = x + i + j * W;
                if (a[q] < v || b[q] < v || p[q] < v) {
                  ok = false;
                  break;
                }
              }
          }
          if (!ok) continue;
          // where exactly
          int xi = x, yi = y, li = l;
          float ox = 0, oy = 0, os = 0, val = 0;
          bool good = false;
          for (int it = 0; it < 4; it++) {
            const float *P = dog[li].row(yi) + xi, *A = dog[li - 1].row(yi) + xi, *B = dog[li + 1].row(yi) + xi;
            const float dx = 0.5f * (P[1] - P[-1]), dy = 0.5f * (P[W] - P[-W]), ds = 0.5f * (B[0] - A[0]);
            const float dxx = P[1] + P[-1] - 2 * P[0], dyy = P[W] + P[-W] - 2 * P[0], dss = B[0] + A[0] - 2 * P[0];
            const float dxy = 0.25f * (P[W + 1] - P[W - 1] - P[-W + 1] + P[-W - 1]);
            const float dxs = 0.25f * (B[1] - B[-1] - A[1] + A[-1]), dys = 0.25f * (B[W] - B[-W] - A[W] + A[-W]);
            const float c0 = dyy * dss - dys * dys, c1 = dxs * dys - dxy * dss, c2 = dxy * dys - dxs * dyy;
            const float det = dxx * c0 + dxy * c1 + dxs * c2;
            if (std::fabs(det) < 1e-12f) break;
            const float inv = -1 / det;
            ox = inv * (c0 * dx + c1 * dy + c2 * ds);
            oy = inv * (c1 * dx + (dxx * dss - dxs * dxs) * dy + (dxy * dxs - dxx * dys) * ds);
            os = inv * (c2 * dx + (dxy * dxs - dxx * dys) * dy + (dxx * dyy - dxy * dxy) * ds);
            if (std::fabs(ox) < 0.6f && std::fabs(oy) < 0.6f && std::fabs(os) < 0.6f) {
              val = P[0] + 0.5f * (dx * ox + dy * oy + ds * os);
              const float tr = dxx + dyy, dt = dxx * dyy - dxy * dxy;
              good = std::fabs(val) > peak && dt > 0 && tr * tr * 10 < 121 * dt;
              break;
            }
            xi += (int)std::lround(std::max(-1.0f, std::min(1.0f, ox)));
            yi += (int)std::lround(std::max(-1.0f, std::min(1.0f, oy)));
            li += (int)std::lround(std::max(-1.0f, std::min(1.0f, os)));
            if (li < 1 || li > kScales || xi < 6 || yi < 6 || xi >= W - 6 || yi >= H - 6) break;
          }
          if (good) raw.push_back({xi + ox, yi + oy, kSigma * std::pow(k, li + os), std::fabs(val), li});
        }
      }
    }
    if ((int)raw.size() > max) {
      std::nth_element(raw.begin(), raw.begin() + max, raw.end(), [](const Raw &a, const Raw &b) { return a.strength > b.strength; });
      raw.resize(max);
    }
    for (const Raw &r : raw) {
      // which way it points
      const Gray &im = g[r.layer];
      float h[36] = {0};
      const float sw = 1.5f * r.s;
      const int R = (int)std::lround(3 * sw), xi = (int)std::lround(r.x), yi = (int)std::lround(r.y);
      for (int j = -R; j <= R; j++) {
        const int yy = yi + j;
        if (yy < 1 || yy >= H - 1) continue;
        const float *p = im.row(yy);
        for (int i = -R; i <= R; i++) {
          const int xx = xi + i;
          if (xx < 1 || xx >= W - 1) continue;
          const float gx = p[xx + 1] - p[xx - 1], gy = p[xx + W] - p[xx - W];
          int b = (int)std::lround(std::atan2(gy, gx) * (36 / 6.28318531f));
          b = b < 0 ? b + 36 : b >= 36 ? b - 36 : b;
          h[b] += std::sqrt(gx * gx + gy * gy) * std::exp(-0.5f * (i * i + j * j) / (sw * sw));
        }
      }
      float f[36], top = 0;
      for (int i = 0; i < 36; i++) {
        f[i] = 0.375f * h[i] + 0.25f * (h[(i + 1) % 36] + h[(i + 35) % 36]) + 0.0625f * (h[(i + 2) % 36] + h[(i + 34) % 36]);
        top = std::max(top, f[i]);
      }
      for (int i = 0; i < 36; i++) {
        const float a = f[(i + 35) % 36], b = f[i], c = f[(i + 1) % 36];
        if (b < 0.8f * top || b <= a || b < c) continue;
        Feature o;
        o.angle = (i + 0.5f * (a - c) / (a - 2 * b + c)) * (6.28318531f / 36);
        describe(im, r.x, r.y, r.s, o.angle, o.d);
        o.x = (r.x + 0.5f) * unitNow - 0.5f;
        o.y = (r.y + 0.5f) * unitNow - 0.5f;
        o.size = r.s * unitNow;
        o.strength = r.strength;
        out.push_back(o);
      }
    }
    // next octave: every second pixel of the picture with twice the blur
    const Gray &n = g[kScales];
    Gray s(n.w / 2, n.h / 2);
    for (int y = 0; y < s.h; y++)
      for (int x = 0; x < s.w; x++) {
        const float *p = n.row(2 * y) + 2 * x;
        s.row(y)[x] = 0.25f * (p[0] + p[1] + p[W] + p[W + 1]);
      }
    base = std::move(s);
  }
  if ((int)out.size() > max) {
    std::nth_element(out.begin(), out.begin() + max, out.end(), [](const Feature &a, const Feature &b) { return a.strength > b.strength; });
    out.resize(max);
  }
  return out;
}

/// Squared distance, given up as soon as it passes `limit`.
inline int distance(const uint8_t *a, const uint8_t *b, int limit) {
  int s = 0;
  for (int k = 0; k < 128 && s < limit; k += 32)
    for (int i = k; i < k + 32; i++) {
      const int d = (int)a[i] - b[i];
      s += d * d;
    }
  return s;
}

// ------------------------------------------------------------------ the model of one wall

using Pyramid = std::vector<Gray>;

Pyramid pyramid(Gray base, int levels) {
  Pyramid p;
  p.push_back(std::move(base));
  while ((int)p.size() < levels && std::min(p.back().w, p.back().h) >= 48) p.push_back(half(p.back()));
  return p;
}

struct KeyView {  // a picture the wall's surface is copied from
  Cam K;
  Pose pose;
  Pyramid img;
  std::vector<int> points;  // the surface points that look good in it
};

struct Point {
  V3 p, n;
  int view;
};

struct Model {
  int wall = 0;
  bool flat = true;
  double tall = 1;               // height / width of a flat one
  std::vector<V3> at, facing;    // of each feature
  std::vector<uint8_t> desc;     // 128 each
  std::vector<KeyView> views;
  std::vector<Point> points;
};

/// Corners spread over the picture, strongest first in each small square.
std::vector<std::pair<float, float>> corners(const Pyramid &py, int cells) {
  std::vector<std::pair<float, float>> out;
  for (int l = 0; l < std::min(3, (int)py.size()); l++) {
    const Gray &g = py[l];
    const int step = std::max(8, std::max(g.w, g.h) / (cells >> l));
    for (int y0 = 7; y0 + step <= g.h - 7; y0 += step)
      for (int x0 = 7; x0 + step <= g.w - 7; x0 += step) {
        float best = 0;
        int bx = 0, by = 0;
        for (int y = y0; y < y0 + step; y += 2)
          for (int x = x0; x < x0 + step; x += 2) {
            float a = 0, b = 0, c = 0;
            for (int j = -3; j <= 3; j++) {
              const float *p = g.row(y + j) + x;
              for (int i = -3; i <= 3; i++) {
                const float gx = p[i + 1] - p[i - 1], gy = p[i + g.w] - p[i - g.w];
                a += gx * gx, b += gx * gy, c += gy * gy;
              }
            }
            const float e = 0.5f * (a + c - std::sqrt((a - c) * (a - c) + 4 * b * b)) / 49;
            if (e > best) best = e, bx = x, by = y;
          }
        if (best > 12) out.push_back({(bx + 0.5f) * (1 << l) - 0.5f, (by + 0.5f) * (1 << l) - 0.5f});
      }
  }
  return out;
}

// ------------------------------------------------------------------ following

struct Found {
  int model = -1;
  Pose pose;
  float share = 0, error = 0;
  int matches = 0, fits = 0;
};

const int kPatch = 9;       // pixels on a side
const int kPatience = 15;   // frames to wait for a wall that slipped away
const float kShare = 0.22f;
// A photo on a screen that was itself taken from the side, seen from the side again: no single place of the camera
// explains it fully, so fewer points fit. When the search was this sure, fewer are enough.
const float kLowShare = 0.13f;
const int kSure = 30;

inline bool sample(const Gray &g, float x, float y, float &v) {
  if (!(x >= 0 && y >= 0 && x < g.w - 1 && y < g.h - 1)) return false;
  const int xi = (int)x, yi = (int)y;
  const float fx = x - xi, fy = y - yi;
  const float *p = g.d.data() + (size_t)yi * g.w + xi;
  v = (1 - fy) * (p[0] + fx * (p[1] - p[0])) + fy * (p[g.w] + fx * (p[g.w + 1] - p[g.w]));
  return true;
}

/// Finds one bit of the surface near where it should be. (x, y): level pixels, updated.
bool align(const KeyView &kv, float ku, float kv_, const double *B /* key pixels per image pixel */, const Gray &img, float &x, float &y, float need, float reach) {
  const float scale = (float)std::sqrt(std::fabs(B[0] * B[3] - B[1] * B[2]));
  int l = scale > 1.4f ? (int)std::lround(std::log2(scale)) : 0;
  if (scale < 0.12f) return false;  // too close: the picture has no detail left
  l = std::min(l, (int)kv.img.size() - 1);
  const Gray &src = kv.img[l];
  const float ik = 1.0f / (1 << l);
  const float su = (ku + 0.5f) * ik - 0.5f, sv = (kv_ + 0.5f) * ik - 0.5f;
  const int P = kPatch + 2, h = P / 2;
  float big[P * P];
  for (int j = 0; j < P; j++)
    for (int i = 0; i < P; i++) {
      const float a = (float)(i - h), b = (float)(j - h);
      if (!sample(src, su + (float)(B[0] * a + B[1] * b) * ik, sv + (float)(B[2] * a + B[3] * b) * ik, big[j * P + i])) return false;
    }
  const int N = kPatch * kPatch;
  float T[N], Gx[N], Gy[N], mean = 0, mx = 0, my = 0;
  int n = 0;
  for (int j = 1; j <= kPatch; j++)
    for (int i = 1; i <= kPatch; i++, n++) {
      const float *p = big + j * P + i;
      T[n] = p[0], Gx[n] = 0.5f * (p[1] - p[-1]), Gy[n] = 0.5f * (p[P] - p[-P]);
      mean += T[n], mx += Gx[n], my += Gy[n];
    }
  mean /= N, mx /= N, my /= N;
  float tt = 0, a = 0, b = 0, c = 0;
  for (int i = 0; i < N; i++) {
    T[i] -= mean, Gx[i] -= mx, Gy[i] -= my;
    tt += T[i] * T[i], a += Gx[i] * Gx[i], b += Gx[i] * Gy[i], c += Gy[i] * Gy[i];
  }
  const float det = a * c - b * b, tr = a + c;
  if (tt < 9.0f * N || det < 0.004f * tr * tr) return false;  // plain, or a straight edge
  const float x0 = x, y0 = y;
  const int half = kPatch / 2;
  float score = 0;
  for (int it = 0; it < 12; it++) {
    const float px = x - half, py = y - half;
    if (!(px >= 0 && py >= 0 && px + kPatch < img.w - 1 && py + kPatch < img.h - 1)) return false;
    const int xi = (int)px, yi = (int)py;
    const float fx = px - xi, fy = py - yi;
    const float w00 = (1 - fx) * (1 - fy), w01 = fx * (1 - fy), w10 = (1 - fx) * fy, w11 = fx * fy;
    float I[N], m = 0;
    n = 0;
    for (int j = 0; j < kPatch; j++) {
      const float *p = img.row(yi + j) + xi, *q = p + img.w;
      for (int i = 0; i < kPatch; i++, n++) I[n] = w00 * p[i] + w01 * p[i + 1] + w10 * q[i] + w11 * q[i + 1], m += I[n];
    }
    m /= N;
    float it_ = 0, ii = 0, gx = 0, gy = 0;
    for (int i = 0; i < N; i++) {
      const float v = I[i] - m;
      it_ += v * T[i], ii += v * v, gx += Gx[i] * v, gy += Gy[i] * v;
    }
    if (ii < 1e-3f) return false;
    score = it_ / std::sqrt(ii * tt);
    const float gain = std::max(it_ / tt, 0.15f);
    float ex = 0, ey = 0;
    for (int i = 0; i < N; i++) ex += Gx[i] * T[i], ey += Gy[i] * T[i];
    const float rx = gx / gain - ex, ry = gy / gain - ey;
    const float dx = (c * rx - b * ry) / det, dy = (a * ry - b * rx) / det;
    x -= dx, y -= dy;
    if (std::fabs(x - x0) > reach || std::fabs(y - y0) > reach || !std::isfinite(x + y)) return false;
    if (dx * dx + dy * dy < 0.0004f) break;
  }
  return score > need;
}

struct Frame {
  Cam K;
  Pyramid img;
  double turn[9];
  bool hasTurn = false;
  // the same moment with more detail, only when looking for a small or far wall
  Cam fineK;
  Gray fine;
};

/// Moves the pose from where it was to where the wall is in this frame.
/// tried: the points looked for in the full picture (first), and those that were there (second = 1).
/// need: the share of the points looked for that must be there.
bool follow(const Model &m, const Frame &fr, Pose &pose, float *share, float *error, bool wide, std::vector<std::pair<int, int>> *tried_, float need) {
  if (!sound(pose)) return false;
  const int levels = (int)fr.img.size();
  // the view of the model that was taken from nearest to here
  const V3 eye = pose.eye();
  std::vector<int> use;
  if (m.views.size() == 1) {
    use.push_back(0);
  } else {
    int best = -1, second = -1;
    double sb = -2, ss = -2;
    for (int i = 0; i < (int)m.views.size(); i++) {
      const double c = dot(unit(m.views[i].pose.eye()), unit(eye));
      if (c > sb) second = best, ss = sb, best = i, sb = c;
      else if (c > ss) second = i, ss = c;
    }
    if (best < 0) return false;
    use.push_back(best);
    if (second >= 0) use.push_back(second);
  }
  std::vector<Match> ms;
  std::vector<int> where;  // of each match in tried_
  float got = 0, tried = 1;
  for (int l = wide ? levels - 1 : std::min(levels - 1, 2); l >= 0; l--) {
    const Gray &img = fr.img[l];
    const Cam K = zoomed(fr.K, pose.zoom);
    const double k = 1.0 / (1 << l);
    const int want = l >= 2 ? 70 : l == 1 ? 110 : 150;
    ms.clear();
    where.clear();
    if (tried_) tried_->clear();
    int seen = 0;
    for (int vi : use) {
      const KeyView &kv = m.views[vi];
      // those that should be in the picture, evenly
      std::vector<int> in;
      in.reserve(kv.points.size());
      for (int pi : kv.points) {
        const V3 q = pose.at(m.points[pi].p);
        if (q.z < 1e-3) continue;
        const double u = K.fx * q.x / q.z + K.cx, v = K.fy * q.y / q.z + K.cy;
        const double edge = 6.0 * (1 << l);
        if (u < edge || v < edge || u > K.w - edge || v > K.h - edge) continue;
        if (dot(pose.rot(m.points[pi].n), q) > -0.12 * norm(q)) continue;  // seen from the side or behind
        in.push_back(pi);
      }
      const int quota = want / (int)use.size();
      const double step = std::max(1.0, (double)in.size() / quota);
      for (double at = 0; at < in.size(); at += step) {
        const Point &pt = m.points[in[(size_t)at]];
        const V3 q = pose.at(pt.p), c = kv.pose.at(pt.p);
        // how a small step on the surface moves both pictures
        const V3 e1 = unit(std::fabs(pt.n.y) < 0.8 ? cross(pt.n, {0, 1, 0}) : cross(pt.n, {1, 0, 0})), e2 = cross(pt.n, e1);
        auto jac = [](const Cam &K, V3 p, V3 a, V3 b, double *J) {
          const double iz = 1 / p.z, x = p.x * iz, y = p.y * iz;
          J[0] = K.fx * iz * (a.x - x * a.z), J[1] = K.fx * iz * (b.x - x * b.z);
          J[2] = K.fy * iz * (a.y - y * a.z), J[3] = K.fy * iz * (b.y - y * b.z);
        };
        double Ji[4], Jk[4];
        jac(K, q, pose.rot(e1), pose.rot(e2), Ji);
        jac(kv.K, c, kv.pose.rot(e1), kv.pose.rot(e2), Jk);
        const double d = Ji[0] * Ji[3] - Ji[1] * Ji[2];
        if (std::fabs(d) < 1e-12) continue;
        const double inv[4] = {Ji[3] / d, -Ji[1] / d, -Ji[2] / d, Ji[0] / d};
        const double s = 1 << l;
        const double B[4] = {s * (Jk[0] * inv[0] + Jk[1] * inv[2]), s * (Jk[0] * inv[1] + Jk[1] * inv[3]),
                             s * (Jk[2] * inv[0] + Jk[3] * inv[2]), s * (Jk[2] * inv[1] + Jk[3] * inv[3])};
        const double u = K.fx * q.x / q.z + K.cx, v = K.fy * q.y / q.z + K.cy;
        float x = (float)((u + 0.5) * k - 0.5), y = (float)((v + 0.5) * k - 0.5);
        seen++;
        if (tried_) tried_->push_back({in[(size_t)at], 0});
        if (!align(kv, (float)(kv.K.fx * c.x / c.z + kv.K.cx), (float)(kv.K.fy * c.y / c.z + kv.K.cy), B, img, x, y, l >= 2 ? 0.55f : 0.65f, l >= 2 ? 6.0f : 4.0f)) continue;
        ms.push_back({pt.p, (x + 0.5) * s - 0.5, (y + 0.5) * s - 0.5});
        where.push_back(seen - 1);
      }
    }
    if ((int)ms.size() < 12) {
      if (l == 0 || l == levels - 1) return false;
      if (l < 2) return false;
      continue;
    }
    Pose next = pose;
    refine(next, ms, fr.K, 8.0 * (1 << l), 4);
    double left = 0;
    int n = refine(next, ms, fr.K, l ? 2.5 * (1 << l) : 2.0, 8, &left);
    if (n < 10) {
      if (l < 2) return false;
      continue;
    }
    pose = next;
    if (l == 0) {
      // the lens, a little better with every picture: only when the wall is seen so that it shows
      for (const double s : {1.03, 1 / 1.03}) {
        Pose other = next;
        double c = 0;
        other.zoom *= s, other.t.z *= s;
        if (other.zoom < 0.3 || other.zoom > 4) continue;
        const int k = refine(other, ms, fr.K, 2.0, 6, &c);
        if (c < 0.99 * left && k >= n) pose = other, left = c, n = k;
      }
      refine(next = pose, ms, fr.K, 2.0, 0);
    }
    got = (float)n, tried = (float)std::max(1, seen);
  }
  double e = 0;
  int n = 0;
  for (size_t i = 0; i < ms.size(); i++) {
    if (ms[i].err >= 2.0) continue;
    e += ms[i].err * ms[i].err, n++;
    if (tried_) (*tried_)[(size_t)where[i]].second = 1;
  }
  *error = n ? (float)std::sqrt(e / n) : 9;
  *share = got / tried;
  return n >= 14 && got > need * tried;
}

// ------------------------------------------------------------------ searching

struct Rng {
  uint32_t s = 2463534242u;
  uint32_t next() {
    s ^= s << 13, s ^= s >> 17, s ^= s << 5;
    return s;
  }
};

Found searchModel(const Model &m, int index, const std::vector<Feature> &fs, const Cam &lens) {
  Found best;
  best.model = -1;
  const int n = (int)m.at.size();
  struct Pair {
    int f, p;
    float ratio;
  };
  std::vector<Pair> pairs;
  const double apart = 0.02 * 0.02;
  for (int i = 0; i < (int)fs.size(); i++) {
    int d1 = 1 << 30, d2 = 130000, j1 = -1;  // further than this is never a match
    for (int j = 0; j < n; j++) {
      const int d = distance(fs[i].d, &m.desc[(size_t)j * 128], d2);
      if (d < d2) {
        if (d < d1) {
          if (j1 >= 0 && dot(m.at[j] - m.at[j1], m.at[j] - m.at[j1]) > apart) d2 = d1;
          d1 = d, j1 = j;
        } else if (dot(m.at[j] - m.at[j1], m.at[j] - m.at[j1]) > apart) {
          d2 = d;
        }
      }
    }
    if (j1 >= 0 && d1 < 0.7f * d2) pairs.push_back({i, j1, (float)d1 / d2});
  }
  best.matches = (int)pairs.size();
  if (pairs.size() < 8) return best;
  std::sort(pairs.begin(), pairs.end(), [](const Pair &a, const Pair &b) { return a.ratio < b.ratio; });
  std::vector<V3> ray(pairs.size());
  std::vector<double> tol(pairs.size());
  for (size_t i = 0; i < pairs.size(); i++) {
    const Feature &f = fs[pairs[i].f];
    ray[i] = unit({(f.x - lens.cx) / lens.fx, (f.y - lens.cy) / lens.fy, 1});
    tol[i] = std::max(4.0, 1.5 * f.size);
  }
  auto fits = [&](const Pose &p, std::vector<int> *in) {
    const Cam K = zoomed(lens, p.zoom);
    int c = 0;
    if (in) in->clear();
    for (size_t i = 0; i < pairs.size(); i++) {
      const V3 q = p.at(m.at[pairs[i].p]);
      if (!(q.z >= 1e-3)) continue;
      const Feature &f = fs[pairs[i].f];
      const double du = K.fx * q.x / q.z + K.cx - f.x, dv = K.fy * q.y / q.z + K.cy - f.y;
      if (!(du * du + dv * dv <= tol[i] * tol[i])) continue;
      if (dot(p.rot(m.facing[pairs[i].p]), q) > 0) continue;
      c++;
      if (in) in->push_back((int)i);
    }
    return c;
  };
  Rng rng;
  int top = 0;
  Pose pose;
  int rounds = 1500;
  for (int it = 0; it < rounds; it++) {
    // the best matches first, then everything
    const int pool = std::min((int)pairs.size(), 8 + it / 2);
    int a[3];
    a[0] = rng.next() % pool;
    do a[1] = rng.next() % pool;
    while (a[1] == a[0]);
    do a[2] = rng.next() % pool;
    while (a[2] == a[0] || a[2] == a[1]);
    const V3 P[3] = {m.at[pairs[a[0]].p], m.at[pairs[a[1]].p], m.at[pairs[a[2]].p]};
    if (norm(cross(P[1] - P[0], P[2] - P[0])) < 1e-3) continue;
    const V3 f[3] = {ray[a[0]], ray[a[1]], ray[a[2]]};
    Pose c[4];
    const int k = p3p(P, f, c);
    for (int j = 0; j < k; j++) {
      const int s = fits(c[j], nullptr);
      if (s > top) {
        top = s, pose = c[j];
        const double w = (double)top / pairs.size();
        const double needed = std::log(0.001) / std::log(1 - std::min(0.999, w * w * w));
        rounds = std::min(rounds, std::max(it + 1, (int)std::min(1500.0, needed + pairs.size())));
      }
    }
  }
  if (top < 8) return best;
  std::vector<int> in;
  std::vector<Match> ms;
  for (const Pair &p : pairs) ms.push_back({m.at[p.p], fs[p.f].x, fs[p.f].y, 1.0 / (1 + 0.25 * fs[p.f].size)});
  double left = 0;
  refine(pose, ms, lens, 6.0, 10, &left);
  auto lensStep = [&](std::initializer_list<double> steps) {
    const Pose from = pose;
    bool better = false;
    for (const double s : steps) {
      Pose other = from;
      double c = 0;
      other.zoom *= s, other.t.z *= s;
      refine(other, ms, lens, 12.0, 8);
      refine(other, ms, lens, 6.0, 10, &c);
      if (c < 0.985 * left && other.zoom > 0.3 && other.zoom < 4 && sound(other)) pose = other, left = c, better = true;
    }
    return better;
  };
  lensStep({0.5, 0.7, 1.4, 2.0, 2.8});
  for (int r = 0; r < 3 && lensStep({1.12, 1 / 1.12}); r++) {
  }
  for (int r = 0; r < 3; r++) {
    fits(pose, &in);
    ms.clear();
    for (int i : in) ms.push_back({m.at[pairs[i].p], fs[pairs[i].f].x, fs[pairs[i].f].y, 1.0 / (1 + 0.25 * fs[pairs[i].f].size)});
    if (ms.size() < 6) return best;
    refine(pose, ms, lens, 6.0, 10);
  }
  top = fits(pose, &in);
  // different places, not one place many times
  std::vector<uint32_t> cells;
  for (int i : in) cells.push_back(((uint32_t)fs[pairs[i].f].x / 12) * 4096u + (uint32_t)fs[pairs[i].f].y / 12);
  std::sort(cells.begin(), cells.end());
  cells.erase(std::unique(cells.begin(), cells.end()), cells.end());
  best.fits = (int)cells.size();
  if (best.fits < 10 || best.fits < 6 + 0.12 * pairs.size()) return best;
  best.model = index;
  best.pose = pose;
  return best;
}

}  // namespace

// ------------------------------------------------------------------ the public part

/// Which part of a flat wall is really there, from the points that are never found where they should be.
struct Seen {
  static const int kBins = 32;
  float hit[2][kBins], all[2][kBins];
  float edge[4];  // left, top, right, bottom: how much is missing
  int frames;

  Seen() { clear(); }
  void clear() {
    std::memset(this, 0, sizeof *this);
  }
  void add(const Model &m, const std::vector<std::pair<int, int>> &tried) {
    for (int a = 0; a < 2; a++)
      for (int i = 0; i < kBins; i++) hit[a][i] *= 0.95f, all[a][i] *= 0.95f;
    for (const auto &t : tried) {
      const V3 p = m.points[(size_t)t.first].p;
      const double at[2] = {p.x + 0.5, p.y / m.tall + 0.5};
      for (int a = 0; a < 2; a++) {
        const int i = std::min(kBins - 1, std::max(0, (int)(at[a] * kBins)));
        all[a][i] += 1, hit[a][i] += (float)t.second;
      }
    }
    frames++;
    for (int a = 0; a < 2; a++) {
      float best = 0;
      for (int i = 0; i + 1 < kBins; i++) {
        const float n = all[a][i] + all[a][i + 1];
        if (n >= 8) best = std::max(best, (hit[a][i] + hit[a][i + 1]) / n);
      }
      for (int side = 0; side < 2; side++) {
        int gone = 0, bad = 0;
        float looked = 0;
        for (int k = 0; k < kBins * 7 / 10; k++) {
          const int i = side ? kBins - 1 - k : k;
          if (all[a][i] < 3) continue;  // out of the camera's view, or a plain part
          if (hit[a][i] > 0.2f * best * all[a][i]) break;
          gone = k + 1, bad++, looked += all[a][i];
        }
        if (bad < 2 || looked < 25) gone = 0;  // one moving branch is not a missing side
        float &e = edge[a + 2 * side];
        const float want = (float)gone / kBins;
        e = frames < 8 ? want : e + std::max(-0.02f, std::min(0.02f, want - e));
      }
    }
  }
};

struct WV {
  std::vector<std::shared_ptr<Model>> models;
  Seen seen;
  // following
  int now = -1;
  Pose pose;
  int missed = 0;
  float need = kShare;
  std::deque<std::shared_ptr<Frame>> recent;
  // searching
  bool threaded = false, stop = false, busy = false, hasAnswer = false;
  std::thread worker;
  std::mutex mu;
  std::condition_variable cv;
  std::shared_ptr<Frame> job, looking, jobFrame;
  Found answer;
  int generation = 0, jobGeneration = 0;
  int looks = 0;  // since it was last found

  std::atomic<int> last[4] = {{0}, {0}, {-1}, {0}};

  Found search(const Frame &f) {
    const auto t0 = std::chrono::steady_clock::now();
    Found best;
    int near = -1;
    const bool fine = !f.fine.d.empty();
    const auto fs = fine ? features(f.fine, false, 1400) : features(f.img[0], false, 900);
    for (int i = 0; i < (int)models.size(); i++) {
      Found r = searchModel(*models[i], i, fs, fine ? f.fineK : f.K);
      if (r.model >= 0 && (best.model < 0 || r.fits > best.fits)) best = r, near = i;
      else if (best.model < 0 && r.fits > best.fits) best = r, near = i;
      else if (best.model < 0 && r.fits == best.fits && r.matches > best.matches) best.matches = r.matches;
    }
    last[0] = best.matches, last[1] = best.fits, last[2] = near < 0 ? -1 : models[near]->wall;
    last[3] = (int)std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - t0).count();
    return best;
  }

  void run() {
    for (;;) {
      std::shared_ptr<Frame> f;
      {
        std::unique_lock<std::mutex> l(mu);
        cv.wait(l, [&] { return stop || job; });
        if (stop) return;
        f = std::move(job);
        job.reset();
      }
      Found r = search(*f);
      std::lock_guard<std::mutex> l(mu);
      answer = r, jobFrame = f, hasAnswer = true, busy = false;
    }
  }
};

extern "C" {

WV *wv_create(int threaded) {
  WV *w = new WV();
  w->threaded = threaded != 0;
  if (w->threaded) w->worker = std::thread([w] { w->run(); });
  return w;
}

void wv_destroy(WV *w) {
  if (!w) return;
  if (w->threaded) {
    {
      std::lock_guard<std::mutex> l(w->mu);
      w->stop = true;
    }
    w->cv.notify_all();
    w->worker.join();
  }
  delete w;
}

int wv_add_image(WV *w, int wall, const uint8_t *gray, int wd, int ht, int stride) {
  if (wd < 64 || ht < 64) return -1;
  auto m = std::make_shared<Model>();
  m->wall = wall;
  m->flat = true;
  // features from the detailed picture, so it is known from far away and from very close
  const Gray big = load(gray, wd, ht, stride, 1000, nullptr);
  const auto fs = features(big, false, 5000, 0.9f);
  const double iw = 1.0 / big.w;
  m->tall = big.h * iw;
  for (const Feature &f : fs) {
    m->at.push_back({(f.x + 0.5) * iw - 0.5, (f.y + 0.5 - 0.5 * big.h) * iw, 0});
    m->facing.push_back({0, 0, -1});
    m->desc.insert(m->desc.end(), f.d, f.d + 128);
  }
  KeyView v;
  v.K = {(double)big.w, (double)big.w, 0.5 * big.w - 0.5, 0.5 * big.h - 0.5, big.w, big.h};
  v.pose.t = {0, 0, 1};
  v.img = pyramid(big, 6);
  for (const auto &c : corners(v.img, 26)) {
    v.points.push_back((int)m->points.size());
    m->points.push_back({{(c.first + 0.5) * iw - 0.5, (c.second + 0.5 - 0.5 * big.h) * iw, 0}, {0, 0, -1}, 0});
  }
  // no order: taking every n-th must still cover the whole wall
  Rng rng;
  for (size_t i = v.points.size(); i > 1; i--) std::swap(v.points[i - 1], v.points[rng.next() % i]);
  m->views.push_back(std::move(v));
  if (m->at.size() < 60 || m->points.size() < 40) return -1;
  w->models.push_back(m);
  return (int)m->at.size();
}

int wv_add_model(WV *w, int wall, const uint8_t *data, int size) {
  // tools/prepare_statue.py writes it (little endian):
  // "WVM1", int32 views, features, points
  // each view: int32 w, h; float K[4], pose[12]; w*h grey
  // features: float xyz + facing each; then 128 bytes each
  // points: float xyz + normal, int32 view
  const uint8_t *p = data, *end = data + size;
  auto need = [&](int64_t n) { return end - p >= n; };
  auto ints = [&](int32_t *o, int n) { std::memcpy(o, p, 4 * (size_t)n), p += 4 * n; };
  auto reals = [&](float *o, int n) { std::memcpy(o, p, 4 * (size_t)n), p += 4 * n; };
  int32_t n[3];
  if (!need(16) || std::memcmp(p, "WVM1", 4) != 0) return -1;
  p += 4;
  ints(n, 3);
  if (n[0] < 1 || n[0] > 200 || n[1] < 60 || n[1] > 60000 || n[2] < 40 || n[2] > 200000) return -1;
  auto m = std::make_shared<Model>();
  m->wall = wall;
  m->flat = false;
  for (int i = 0; i < n[0]; i++) {
    int32_t s[2];
    float v[16];
    if (!need(72)) return -1;
    ints(s, 2);
    reals(v, 16);
    if (s[0] < 64 || s[1] < 64 || s[0] > 4096 || s[1] > 4096 || !need((int64_t)s[0] * s[1])) return -1;
    KeyView k;
    k.K = {v[0], v[1], v[2], v[3], s[0], s[1]};
    for (int r = 0; r < 3; r++)
      for (int c = 0; c < 3; c++) k.pose.r[r * 3 + c] = v[4 + r * 4 + c];
    k.pose.t = {v[7], v[11], v[15]};
    Gray g;
    g.w = s[0], g.h = s[1];
    g.d.resize((size_t)s[0] * s[1]);
    for (size_t j = 0; j < g.d.size(); j++) g.d[j] = p[j];
    p += g.d.size();
    k.img = pyramid(std::move(g), 5);
    m->views.push_back(std::move(k));
  }
  if (!need((int64_t)n[1] * 152 + (int64_t)n[2] * 28)) return -1;
  for (int i = 0; i < n[1]; i++) {
    float v[6];
    reals(v, 6);
    m->at.push_back({v[0], v[1], v[2]});
    m->facing.push_back({v[3], v[4], v[5]});
  }
  m->desc.assign(p, p + (size_t)n[1] * 128);
  p += (size_t)n[1] * 128;
  for (int i = 0; i < n[2]; i++) {
    float v[6];
    int32_t view;
    reals(v, 6);
    ints(&view, 1);
    if (view < 0 || view >= n[0]) return -1;
    m->views[(size_t)view].points.push_back((int)m->points.size());
    m->points.push_back({{v[0], v[1], v[2]}, {v[3], v[4], v[5]}, view});
  }
  w->models.push_back(m);
  return n[1];
}

void wv_last_search(WV *w, int *out) {
  for (int i = 0; i < 4; i++) out[i] = w->last[i];
}

void wv_seen(WV *w, float *out) {
  const float *e = w->seen.edge;
  out[0] = e[0] > 0 ? e[0] : -1, out[1] = e[1] > 0 ? e[1] : -1;
  out[2] = e[2] > 0 ? 1 - e[2] : 2, out[3] = e[3] > 0 ? 1 - e[3] : 2;
}

void wv_reset(WV *w) {
  w->now = -1;
  w->missed = 0, w->looks = 0;
  w->seen.clear();
  w->recent.clear();
  std::lock_guard<std::mutex> l(w->mu);
  w->generation++;
}

static void put(const Pose &p, float *out) {
  for (int r = 0; r < 3; r++)
    for (int c = 0; c < 3; c++) out[r * 4 + c] = (float)p.r[r * 3 + c];
  out[3] = (float)p.t.x, out[7] = (float)p.t.y, out[11] = (float)p.t.z;
}

int wv_frame(WV *w, const uint8_t *gray, int wd, int ht, int stride, const float K[4], const float *turn, float *out) {
  auto fr = std::make_shared<Frame>();
  fr->K = {K[0], K[1], K[2], K[3], wd, ht};
  fr->img = pyramid(load(gray, wd, ht, stride, 560, &fr->K), 4);
  if (turn) {
    Pose t;
    for (int i = 0; i < 9; i++) t.r[i] = fr->turn[i] = turn[i];
    fr->hasTurn = sound(t);
  }
  float share = 0, error = 9;
  std::vector<std::pair<int, int>> tried;
  auto advance = [&](const Model &m, const Frame &f, Pose &p, bool wide, float need) {
    Pose q = p;
    if (f.hasTurn) {
      mul3(f.turn, p.r, q.r);
      Pose t;
      std::memcpy(t.r, f.turn, sizeof t.r);
      q.t = t.rot(p.t);
    }
    if (follow(m, f, q, &share, &error, wide, m.flat ? &tried : nullptr, need)) {
      p = q;
      return true;
    }
    if (f.hasTurn) {  // perhaps the turn was wrong
      q = p;
      if (follow(m, f, q, &share, &error, true, m.flat ? &tried : nullptr, need)) {
        p = q;
        return true;
      }
    }
    return false;
  };

  if (w->now >= 0) {
    Pose p = w->pose;
    if (advance(*w->models[w->now], *fr, p, true, w->need)) {
      w->pose = p;
      w->missed = 0;
      if (w->models[w->now]->flat) w->seen.add(*w->models[w->now], tried);
    } else {
      // a shake or a hand in front: keep the place for a moment, and look for it again meanwhile
      share = 0, error = 9;
      if (fr->hasTurn) {
        Pose t;
        std::memcpy(t.r, fr->turn, sizeof t.r);
        mul3(fr->turn, w->pose.r, p.r);
        p.t = t.rot(w->pose.t);
        w->pose = p;
      }
      if (++w->missed > kPatience) w->now = -1, w->seen.clear();
    }
  }
  w->recent.push_back(fr);
  if (w->recent.size() > 16) {
    // a slow phone looks for longer than this: keep every second picture, and the turns between them
    std::shared_ptr<Frame> looking;
    if (w->threaded) {
      std::lock_guard<std::mutex> l(w->mu);
      looking = w->looking;
    }
    std::deque<std::shared_ptr<Frame>> kept;
    Pose turned;
    bool whole = true, drop = false;
    for (const auto &r : w->recent) {
      Pose t;
      if (r->hasTurn) std::memcpy(t.r, r->turn, sizeof t.r);
      else whole = false;
      mul3(t.r, turned.r, turned.r);
      drop = !drop && r != looking && r != fr;
      if (drop) continue;
      if (r != looking) {
        std::memcpy(r->turn, turned.r, sizeof r->turn);
        r->hasTurn = whole;
      }
      turned = Pose(), whole = true;
      kept.push_back(r);
    }
    w->recent.swap(kept);
  }
  // each second look is at a finer picture: slower, and it sees a wall that is far away
  const auto look = [&] {
    if (w->looks++ % 2 == 0) return;
    fr->fineK = {K[0], K[1], K[2], K[3], wd, ht};
    fr->fine = load(gray, wd, ht, stride, 900, &fr->fineK);
    if (fr->fine.w <= fr->img[0].w) fr->fine = Gray();
  };

  if (w->now < 0 || w->missed > 0) {
    Found r;
    std::shared_ptr<Frame> from;
    if (w->threaded) {
      std::lock_guard<std::mutex> l(w->mu);
      if (w->hasAnswer) {
        w->hasAnswer = false;
        if (w->jobGeneration == w->generation) r = w->answer, from = w->jobFrame;
      }
    } else {
      look();
      r = w->search(*fr), from = fr;
    }
    if (r.model >= 0) {
      // the answer is for a picture from a moment ago: walk it forward to now
      const Model &m = *w->models[r.model];
      Pose p = r.pose;
      auto it = std::find(w->recent.begin(), w->recent.end(), from);
      bool ok = it != w->recent.end();
      const float need = m.flat && r.fits >= kSure ? kLowShare : kShare;
      if (ok) {
        Frame first = **it;
        first.hasTurn = false;
        ok = advance(m, first, p, false, need);
        for (++it; ok && it != w->recent.end(); ++it) ok = advance(m, **it, p, true, need);
      }
      if (ok) {
        if (w->now != r.model) w->seen.clear();
        w->now = r.model, w->pose = p, w->missed = 0, w->looks = 0, w->need = need;
      }
      else share = 0, error = 9;
    }
    if ((w->now < 0 || w->missed > 0) && w->threaded) {
      std::lock_guard<std::mutex> l(w->mu);
      if (!w->busy) {
        look();
        w->busy = true, w->job = w->looking = fr, w->jobGeneration = w->generation;
        w->cv.notify_one();
      }
    }
  }
  if (w->now < 0) return -1;
  put(w->pose, out);
  out[12] = share, out[13] = error, out[14] = (float)w->pose.zoom;
  return w->models[w->now]->wall;
}

int wv_features(const uint8_t *gray, int w, int h, int stride, int upsample, int max, float *kp, uint8_t *desc) {
  const Gray g = load(gray, w, h, stride, 1 << 20, nullptr);
  const auto fs = features(g, upsample != 0, max);
  for (size_t i = 0; i < fs.size(); i++) {
    kp[4 * i] = fs[i].x, kp[4 * i + 1] = fs[i].y, kp[4 * i + 2] = fs[i].size, kp[4 * i + 3] = fs[i].angle;
    std::memcpy(desc + 128 * i, fs[i].d, 128);
  }
  return (int)fs.size();
}

int wv_search(WV *w, const uint8_t *gray, int wd, int ht, int stride, const float K[4], float *out, int *info) {
  Frame f;
  f.K = {K[0], K[1], K[2], K[3], wd, ht};
  f.img = pyramid(load(gray, wd, ht, stride, 560, &f.K), 4);
  const Found r = w->search(f);
  if (info) info[0] = r.matches, info[1] = r.fits;
  if (r.model < 0) return -1;
  put(r.pose, out);
  return w->models[r.model]->wall;
}

}  // extern "C"
