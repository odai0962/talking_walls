#include "statue.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <vector>

namespace {

struct V {
  float x = 0, y = 0, z = 0;
};
V operator+(V a, V b) { return {a.x + b.x, a.y + b.y, a.z + b.z}; }
V operator-(V a, V b) { return {a.x - b.x, a.y - b.y, a.z - b.z}; }
V operator*(V a, float s) { return {a.x * s, a.y * s, a.z * s}; }
float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
V cross(V a, V b) { return {a.y * b.z - a.z * b.y, a.z * b.x - a.x * b.z, a.x * b.y - a.y * b.x}; }
float len(V a) { return std::sqrt(dot(a, a)); }
V unit(V a) {
  const float n = len(a);
  return n > 1e-9f ? a * (1 / n) : V{1, 0, 0};
}
V mix(V a, V b, float k) { return a + (b - a) * k; }
/// what is left of a when its part along the unit vector n is taken away
V flat(V a, V n) { return a - n * dot(a, n); }
float clamp(float v, float a, float b) { return v < a ? a : v > b ? b : v; }
float smooth(float t) {
  t = clamp(t, 0, 1);
  return t * t * t * (t * (6 * t - 15) + 10);  // starts and stops without a jerk
}

struct Q {
  float x = 0, y = 0, z = 0, w = 1;
};
Q about(V axis, float angle) {
  const float s = std::sin(angle / 2);
  return {axis.x * s, axis.y * s, axis.z * s, std::cos(angle / 2)};
}
Q operator*(Q a, Q b) {
  return {a.w * b.x + a.x * b.w + a.y * b.z - a.z * b.y, a.w * b.y - a.x * b.z + a.y * b.w + a.z * b.x,
          a.w * b.z + a.x * b.y - a.y * b.x + a.z * b.w, a.w * b.w - a.x * b.x - a.y * b.y - a.z * b.z};
}
Q back(Q a) { return {-a.x, -a.y, -a.z, a.w}; }
V turn(Q q, V v) {
  const V u{q.x, q.y, q.z}, t = cross(u, v) * 2;
  return v + t * q.w + cross(u, t);
}
Q norm(Q q) {
  const float n = 1 / std::sqrt(q.x * q.x + q.y * q.y + q.z * q.z + q.w * q.w);
  return {q.x * n, q.y * n, q.z * n, q.w * n};
}
Q slerp(Q a, Q b, float k) {
  float c = a.x * b.x + a.y * b.y + a.z * b.z + a.w * b.w;
  if (c < 0) b = {-b.x, -b.y, -b.z, -b.w}, c = -c;
  float p = 1 - k, q = k;
  if (c < 0.9995f) {
    const float o = std::acos(c), s = std::sin(o);
    p = std::sin((1 - k) * o) / s, q = std::sin(k * o) / s;
  }
  return norm({a.x * p + b.x * q, a.y * p + b.y * q, a.z * p + b.z * q, a.w * p + b.w * q});
}
/// the turn that takes the frame (a, b) to the frame (c, d); b and d need not be square to a and c
Q frame(V a, V b, V c, V d) {
  auto rows = [](V x, V y, float *m) {  // columns x, y', z
    x = unit(x);
    const V z = unit(cross(x, y)), v = cross(z, x);
    const float r[9] = {x.x, v.x, z.x, x.y, v.y, z.y, x.z, v.z, z.z};
    std::memcpy(m, r, sizeof r);
  };
  float p[9], q[9], m[9];
  rows(a, b, p), rows(c, d, q);
  for (int i = 0; i < 3; i++)
    for (int j = 0; j < 3; j++) m[i * 3 + j] = q[i * 3] * p[j * 3] + q[i * 3 + 1] * p[j * 3 + 1] + q[i * 3 + 2] * p[j * 3 + 2];
  Q o;
  const float t = m[0] + m[4] + m[8];
  if (t > 0) {
    const float s = std::sqrt(t + 1) * 2;
    o = {(m[7] - m[5]) / s, (m[2] - m[6]) / s, (m[3] - m[1]) / s, s / 4};
  } else if (m[0] > m[4] && m[0] > m[8]) {
    const float s = std::sqrt(1 + m[0] - m[4] - m[8]) * 2;
    o = {s / 4, (m[1] + m[3]) / s, (m[2] + m[6]) / s, (m[7] - m[5]) / s};
  } else if (m[4] > m[8]) {
    const float s = std::sqrt(1 + m[4] - m[0] - m[8]) * 2;
    o = {(m[1] + m[3]) / s, s / 4, (m[5] + m[7]) / s, (m[2] - m[6]) / s};
  } else {
    const float s = std::sqrt(1 + m[8] - m[0] - m[4]) * 2;
    o = {(m[2] + m[6]) / s, (m[5] + m[7]) / s, s / 4, (m[3] - m[1]) / s};
  }
  return norm(o);
}

/// Everything moved with a joint: p -> turn(q, p) + t
struct Rigid {
  Q q;
  V t;
  V at(V p) const { return turn(q, p) + t; }
};

enum Joint { kStill, kHead, kLeft, kRight = kLeft + 5 };
enum { kShoulder, kElbow, kTwist, kWrist, kFingers };  // of an arm

struct Arm {
  V s, e, w, k, f;  // shoulder, elbow, wrist, knuckles, finger tips
};

struct Figure {
  float angle;  // about the fountain's axis
  V neck;
  Arm arm[2];   // her left (x < 0, on the right of the picture), her right
  int free;     // the hand she lets go with
  int shut;     // her eyes are closed in the metal
};

struct Lamp {  // a spot whose colour we know
  V p, n;
  float grey;
};

struct Reader {
  const uint8_t *p, *end;
  bool ok = true;
  float f() {
    float v = 0;
    if (end - p < 4) ok = false;
    else std::memcpy(&v, p, 4), p += 4;
    return v;
  }
  int i() {
    int32_t v = 0;
    if (end - p < 4) ok = false;
    else std::memcpy(&v, p, 4), p += 4;
    return v;
  }
  V v() {
    V a;
    a.x = f(), a.y = f(), a.z = f();
    return a;
  }
};

/// where a hand goes: from her shoulder, in lengths of her arm (out = away from her body, down, towards the person)
struct Hand {
  V to;
  V fingers, palm;  // which way they point, `out` first as well
  V elbow;          // which way the elbow points
  float curl;       // fingers, radians: 0 straight, plus towards the palm
};

}  // namespace

/// what a figure is in the middle of
struct Act {
  int act = 0;
  double t = 0, len = 0;  // seconds, at the time `at`
  double at = -1;
  bool told = false;      // it was in the last list
  float talk = 0, talking = 0, mouth = 0, wide = 0;  // as told, and as it is (soft)
  void run(double now) {
    if (at < 0) at = now;
    const double dt = std::max(0.0, std::min(0.2, now - at));
    at = now;
    t += dt;
    if (act && t >= len) act = 0;
    const float want = told && act ? mouth : 0;
    wide += (want - wide) * (1 - std::exp(-(float)dt * (want > wide ? 42.f : 21.f)));
    talking += ((told && act ? talk : 0) - talking) * (1 - std::exp(-(float)dt * 7));
  }
};

struct ST {
  std::vector<Act> doing;
  std::vector<Figure> fig;
  std::vector<Lamp> lamps;
};

extern "C" {

ST *st_create(const uint8_t *data, int size) {
  if (size < 32 || std::memcmp(data, "STA1", 4) != 0) return nullptr;
  Reader r{data + 4, data + size};
  const int figures = r.i(), lamps = r.i();
  r.i(), r.i();  // vertices, indices: for the drawing
  if (figures < 1 || figures > 8 || lamps < 0 || lamps > 20000) return nullptr;
  auto *s = new ST;
  for (int i = 0; i < figures; i++) {
    Figure f;
    f.angle = r.f();
    f.free = r.i(), f.shut = r.i();
    r.i(), r.i();  // her triangles: first, count
    f.neck = r.v();
    for (Arm &a : f.arm) a.s = r.v(), a.e = r.v(), a.w = r.v(), a.k = r.v(), a.f = r.v();
    for (int k = 0; k < 20; k++) r.f();  // her face: for the shaders
    s->fig.push_back(f);
    s->doing.push_back({});
  }
  for (int i = 0; i < lamps; i++) {
    Lamp l;
    l.p = r.v(), l.n = r.v(), l.grey = r.f();
    s->lamps.push_back(l);
  }
  if (!r.ok) {
    delete s;
    return nullptr;
  }
  return s;
}

void st_destroy(ST *s) { delete s; }

int st_figures(ST *s) { return (int)s->fig.size(); }

static V toFigure(const Figure &f, V p) {  // the world turned by -angle about the axis (y down)
  const float c = std::cos(f.angle), s = std::sin(f.angle);
  return {c * p.x - s * p.z, p.y, s * p.x + c * p.z};
}

int st_facing(ST *s, const float eye[3]) {
  int best = 0;
  float top = -2;
  for (size_t i = 0; i < s->fig.size(); i++) {
    const V e = toFigure(s->fig[i], {eye[0], 0, eye[2]});
    const float c = e.z / std::max(1e-6f, len(e));
    if (c > top) top = c, best = (int)i;
  }
  return best;
}

static const float kGo = 0.45f, kDown = 1.05f, kUp = 1.0f;

void st_acts(ST *s, const float *v, int count, double now) {
  for (Act &a : s->doing) a.run(now), a.told = false;
  for (int i = 0; i < count; i++, v += 6) {
    const int f = (int)v[0];
    if (f < 0 || f >= (int)s->doing.size()) continue;
    Act &a = s->doing[(size_t)f];
    // the sound's clock comes in steps: follow it softly, jump only when it did
    if (a.act != (int)v[1] || std::fabs(a.t - v[2]) > .35) a.act = (int)v[1], a.t = v[2];
    else a.t += (v[2] - a.t) * .15;
    a.len = v[3], a.talk = v[4], a.mouth = v[5], a.told = true;
  }
  for (Act &a : s->doing)  // stopped in the middle: the hand goes back from where it is
    if (a.act && !a.told) a.len = std::min(a.len, a.t + kUp + .1);
}

int st_pose(ST *s, int figure, const float eye_[3], double now, float *out, float face[4]) {
  Act &doing = s->doing[(size_t)figure];
  doing.run(now);
  int act = doing.act;
  const float t = (float)doing.t, length = (float)doing.len, talk = doing.talking, time = (float)std::fmod(now, 3600.0);
  const Figure &f = s->fig[(size_t)figure];
  Rigid parent[ST_JOINTS];
  Q local[ST_JOINTS];
  V pivot[ST_JOINTS];
  int busy = 0;
  const V eye = toFigure(f, {eye_[0], eye_[1], eye_[2]});

  int side = f.free;
  if (act < 0) act = -act, side = 1 - side;
  // she looks at her hand, lets go, comes down; before the end she goes back to where she was
  const float go = kGo, down = kDown, up = kUp;
  const bool hand = act != 0 && act != 5 && length > go + down + up;
  const float k = hand ? smooth((t - go) / down) * (1 - smooth((t - (length - up - 0.1f)) / up)) : 0;
  const float mind = act ? smooth(t / 0.4f) * (1 - smooth((t - (length - 0.5f)) / 0.5f)) : 0;  // her head is in it
  auto wave = [&](float hz, float phase) { return std::sin(6.2832f * (hz * time + phase)); };

  for (int a = 0; a < 2; a++) {
    const Arm &m = f.arm[a];
    const int J = a ? kRight : kLeft;
    pivot[J + kShoulder] = m.s, pivot[J + kElbow] = m.e, pivot[J + kTwist] = m.e, pivot[J + kWrist] = m.w, pivot[J + kFingers] = m.k;
    // the fingers open a moment before the hand leaves, and close again when it is back
    const float loose = hand ? smooth((t - go + .30f) / .55f) * (1 - smooth((t - (length - .42f)) / .4f)) : 0;
    if (a != side || (k <= 0 && loose <= 0)) continue;
    busy = 2;
    const float o = a ? 1.f : -1.f;  // away from her body
    const float p = std::max(0.f, t - go - down);  // since the hand arrived
    // people stand below her: an open hand shows them its palm
    Hand h{{.58f, .20f, .52f}, {.55f, .20f, .75f}, {-.1f, -.75f, .65f}, {.55f, .8f, -.2f}, .25f};
    float sway = 0;
    switch (act) {
      case 1: {  // a wave, then an open palm
        const float w = 1 - smooth((p - 1.9f) / 0.8f);
        const Hand hi{{.60f, -.50f, .42f}, {.12f, -1, .1f}, {-.05f, -.1f, 1}, {.5f, .85f, .1f}, -.05f};
        h = {mix(h.to, hi.to, w), mix(h.fingers, hi.fingers, w), mix(h.palm, hi.palm, w), mix(h.elbow, hi.elbow, w), h.curl + (hi.curl - h.curl) * w};
        sway = 0.32f * w * std::sin(6.2832f * 1.55f * p) * smooth(p / 0.3f);
        break;
      }
      case 2: {  // down along her hair, then an open palm
        const float w = 1 - smooth((p - 2.0f) / 0.9f), d = smooth(p / 1.8f);
        const Hand hi{{.16f, -.62f + .42f * d, .40f}, {-.55f, -.75f, -.25f}, {-.45f, .1f, -.9f}, {.75f, .65f, .2f}, .35f};
        h = {mix(h.to, hi.to, w), mix(h.fingers, hi.fingers, w), mix(h.palm, hi.palm, w), mix(h.elbow, hi.elbow, w), h.curl + (hi.curl - h.curl) * w};
        break;
      }
      case 3:  // here you are
        h = {{.40f, .34f, .68f}, {.22f, .55f, .8f}, {-.05f, -.72f, .7f}, {.6f, .8f, -.1f}, .16f};
        h.to.y -= .05f * std::sin(6.2832f * .32f * p);
        break;
      case 4:  // careful!
        h = {{.42f, -.40f, .62f}, {.05f, -1, .12f}, {-.1f, -.1f, 1}, {.6f, .8f, .1f}, -.05f};
        sway = 0.13f * std::sin(6.2832f * 2.1f * p) * (0.5f + 0.5f * std::sin(6.2832f * .45f * p));
        break;
      default:
        break;
    }
    const float L = len(m.e - m.s) + len(m.w - m.e);
    auto dir = [&](V v) { return V{v.x * o, v.y, v.z}; };
    // the small movements of somebody who is talking
    const V live{.018f * wave(.43f, 0) + .02f * talk * wave(1.1f, .2f), .02f * wave(.37f, .4f) - .035f * talk * std::fabs(wave(.8f, .1f)), .02f * wave(.31f, .7f) + .03f * talk * wave(.7f, .6f)};
    const V to = m.s + dir(h.to + live) * L;
    const V over = m.w + dir({.16f, .05f, .42f}) * L;  // first towards the person, out from under the stone
    const V w = m.w * ((1 - k) * (1 - k)) + over * (2 * k * (1 - k)) + to * (k * k);

    // shoulder and elbow
    const float A = len(m.e - m.s), B = len(m.w - m.e);
    const V d0 = m.w - m.s, d1 = w - m.s;
    const float rest = len(d0), D = clamp(len(d1), std::fabs(A - B) + .02f, std::max(rest, .985f * (A + B)));
    const V n0 = unit(d0), n1 = unit(d1);
    const V p0 = unit(flat(m.e - m.s, n0)), p1 = unit(flat(mix(p0, unit(dir(h.elbow)), k), n1));
    const float c = clamp((A * A + D * D - B * B) / (2 * A * D), -1, 1);
    const V e = m.s + n1 * (A * c) + p1 * (A * std::sqrt(1 - c * c)), w1 = m.s + n1 * D;
    const V hinge0 = cross(m.e - m.s, m.w - m.e), hinge1 = cross(e - m.s, w1 - e);
    const Q qs = frame(m.e - m.s, hinge0, e - m.s, hinge1);
    // the elbow in the space of the upper arm as it was
    const V fore = turn(back(qs), w1 - e);
    const V hn = unit(hinge0);
    const float bend = std::atan2(dot(cross(m.w - m.e, fore), hn), dot(m.w - m.e, fore));
    const Q qe = about(hn, bend);
    // the hand: what the arm has not turned yet is turned by the forearm (twist), then by the wrist
    // her palm lies under the stone, the fingers are bent up over its edge
    const V f0 = unit(m.k - m.w), u0 = unit(flat(m.f - m.k, f0));
    const float bent = std::atan2(dot(m.f - m.k, u0), dot(m.f - m.k, f0));
    const Q hold = {0, 0, 0, 1};
    Q want = slerp(hold, frame(f0, u0, unit(dir(h.fingers)), unit(dir(h.palm))), k);
    want = about({0, 0, 1}, sway * k * o) * want;
    const Q left = back(qs * qe) * want;
    const V ax = unit(m.w - m.e);
    const float along = left.x * ax.x + left.y * ax.y + left.z * ax.z;
    const float tw = std::remainder(2 * std::atan2(along, left.w), 6.2831853f);
    const Q qt = about(ax, clamp(tw, -1.9f, 1.9f)), qw = back(qt) * left;
    const V knuckle = unit(cross(f0, u0));
    const float curl = (h.curl + .06f * wave(.6f, .3f) + .08f * talk * wave(1.3f, .5f) - bent) * std::max(k, loose);

    local[J + kShoulder] = qs, local[J + kElbow] = qe, local[J + kTwist] = qt, local[J + kWrist] = norm(qw), local[J + kFingers] = about(knuckle, curl);
  }

  // her head: to her hand, to the person, and what goes with talking
  {
    pivot[kHead] = f.neck;
    const V up_{0, 1, 0}, right{1, 0, 0}, front{0, 0, 1};
    const V d = eye - (f.neck + V{0, -.1f, .05f});
    float yaw = clamp(std::atan2(d.x, std::max(.2f, d.z)), -.42f, .42f), pitch = clamp(std::atan2(-d.y, std::max(.4f, std::hypot(d.x, d.z))), -.2f, .2f);
    const float look = hand ? smooth(t / .3f) * (1 - smooth((t - go - .35f) / .6f)) + smooth((t - (length - up)) / .4f) * (1 - smooth((t - length + .3f) / .3f)) : 0;
    const float o = side ? 1.f : -1.f;
    yaw = .42f * yaw * (1 - look) + .15f * o * look, pitch = .5f * pitch * (1 - look) + .11f * look;
    float roll = 0;
    if (act == 5) pitch += .10f - .05f * std::fabs(wave(.9f, 0));
    if (act == 1) roll = .06f * o;
    if (act == 2) roll = .09f * o * smooth((t - 1.5f) / .8f);
    if (act == 4) yaw += .10f * std::sin(6.2832f * 1.1f * t) * talk;
    yaw += .022f * wave(.23f, .1f) + .03f * talk * wave(.61f, .3f);
    pitch += .012f * wave(.19f, .5f) - .035f * talk * std::max(0.f, wave(1.05f, .2f));
    roll += .015f * wave(.27f, .8f);
    if (mind > 0) busy = 2;
    // y is down: about(up_) with a plus takes z to x
    local[kHead] = slerp({0, 0, 0, 1}, about(up_, yaw) * about(right, pitch) * about(front, roll), mind);
  }

  // blinking, all the time; the closed ones open when they have something to say
  {
    const float every = 3.4f + 1.3f * std::sin(figure * 2.1f + 1), at = std::fmod(time + figure * 1.37f, every);
    const float blink = at < .24f ? 1 - std::fabs(at - .1f) / .14f : 0;
    float lid = f.shut ? 1 - smooth((t - .15f) / .5f) * (act ? 1.f : 0.f) * (1 - smooth((t - length + .7f) / .6f)) : 0;
    lid = std::max(lid, clamp(blink, 0, 1));
    face[0] = lid, face[1] = doing.wide < .02f ? 0 : doing.wide, face[2] = f.shut ? 1.f : 0.f, face[3] = 0;
    if (!busy && (face[1] > 0 || face[0] != face[2])) busy = 1;
  }

  // chains: what moves each joint before its own turn
  auto after = [&](int j) {  // the joint's parent, then the joint
    const Rigid &p = parent[j];
    return Rigid{norm(p.q * local[j]), p.at(pivot[j] - turn(local[j], pivot[j]))};
  };
  for (int a = 0; a < 2; a++) {
    const int J = a ? kRight : kLeft;
    for (int i = 1; i < 5; i++) parent[J + i] = after(J + i - 1);
  }
  for (int j = 0; j < ST_JOINTS; j++) {
    float *o = out + j * ST_FLOATS;
    const Rigid &p = parent[j];
    // p.at(pivot + turn(q_w, v - pivot)): the pivot goes with the parent, so the shader gets both in one
    const V x = turn(p.q, {1, 0, 0}), y = turn(p.q, {0, 1, 0}), z = turn(p.q, {0, 0, 1}), c = p.at(pivot[j]);
    const float m[12] = {x.x, y.x, z.x, c.x, x.y, y.y, z.y, c.y, x.z, y.z, z.z, c.z};
    std::memcpy(o, m, sizeof m);
    Q q = local[j];
    if (q.w < 0) q = {-q.x, -q.y, -q.z, -q.w};
    o[12] = q.x, o[13] = q.y, o[14] = q.z, o[15] = q.w;
  }
  return busy;
}

int st_light(ST *s, const uint8_t *g, int w, int h, int stride, const float K[4], const float P[12], float keep, float gain[4]) {
  double A[16] = {0}, b[4] = {0};
  int n = 0;
  float now[4] = {gain[0], gain[1], gain[2], gain[3]};
  for (int round = 0; round < 3; round++) {
    std::memset(A, 0, sizeof A), std::memset(b, 0, sizeof b), n = 0;
    // near what is usual when there is little to go by
    A[0] = 3000, b[0] = 3000, A[5] = A[10] = A[15] = 20000;
    for (const Lamp &l : s->lamps) {
      const V c{P[0] * l.p.x + P[1] * l.p.y + P[2] * l.p.z + P[3], P[4] * l.p.x + P[5] * l.p.y + P[6] * l.p.z + P[7], P[8] * l.p.x + P[9] * l.p.y + P[10] * l.p.z + P[11]};
      if (c.z < .1f) continue;
      const V m{P[0] * l.n.x + P[1] * l.n.y + P[2] * l.n.z, P[4] * l.n.x + P[5] * l.n.y + P[6] * l.n.z, P[8] * l.n.x + P[9] * l.n.y + P[10] * l.n.z};
      if (dot(m, c) > -.45f * len(c)) continue;
      const int u = (int)std::lround(K[0] * c.x / c.z + K[2]), v = (int)std::lround(K[1] * c.y / c.z + K[3]);
      if (u < 1 || v < 1 || u >= w - 1 || v >= h - 1) continue;
      const uint8_t *p = g + (size_t)v * stride + u;
      const float is = (p[0] * 4 + p[-1] + p[1] + p[-stride] + p[stride]) / 8.f;
      const float x[4] = {l.grey, l.grey * l.n.x, l.grey * l.n.y, l.grey * l.n.z};
      float q = 1;
      if (round) {  // somebody in front of her, or a glint
        const float e = is - (now[0] * x[0] + now[1] * x[1] + now[2] * x[2] + now[3] * x[3]);
        q = 1 / (1 + e * e / 400);
      }
      for (int i = 0; i < 4; i++) {
        b[i] += q * x[i] * is;
        for (int j = 0; j < 4; j++) A[i * 4 + j] += q * x[i] * x[j];
      }
      n++;
    }
    double M[16], y[4];
    std::memcpy(M, A, sizeof M), std::memcpy(y, b, sizeof y);
    for (int i = 0; i < 4; i++) {
      for (int r = i + 1; r < 4; r++) {
        const double f = M[r * 4 + i] / M[i * 4 + i];
        for (int c = i; c < 4; c++) M[r * 4 + c] -= f * M[i * 4 + c];
        y[r] -= f * y[i];
      }
    }
    for (int i = 3; i >= 0; i--) {
      for (int c = i + 1; c < 4; c++) y[i] -= M[i * 4 + c] * y[c];
      y[i] /= M[i * 4 + i];
      now[i] = (float)y[i];
    }
  }
  if (n >= 40)
    for (int i = 0; i < 4; i++) gain[i] += (now[i] - gain[i]) * keep;
  return n;
}

}  // extern "C"
