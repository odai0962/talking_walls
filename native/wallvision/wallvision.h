// يعرف الحيط من صورة الكاميرا، وبيحسب مكانه بكل فريم. نفس الكود لأندرويد وآيفون والفحص على الكمبيوتر.
// Finds a known wall in the camera image and follows it frame by frame.
//
// Model axes: x right, y down, z into the wall; the reference picture is 1 unit wide, centred on the origin.
// Camera axes: x right, y down, z forward (of the raw camera image, whatever way the phone is held).
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct WV WV;

// threaded = 1: searching runs on its own thread, wv_frame never waits for it.
WV *wv_create(int threaded);
void wv_destroy(WV *);

// A flat wall from its reference picture (8-bit grey). wall: number that wv_frame returns. Several pictures may share it.
int wv_add_image(WV *, int wall, const uint8_t *gray, int w, int h, int stride);
// A solid object (the fountain) from a prepared model file.
int wv_add_model(WV *, int wall, const uint8_t *data, int size);

// One camera image. K = fx, fy, cx, cy in its pixels. turn: how the camera turned since the last call
// (3x3, new camera from old camera), or NULL. Returns the wall in view, or -1.
// out[0..11] = [R|t] by rows, camera from wall. out[12] = share of the points that fit; 0 = lost just now, the place is
// a guess for a few frames. out[13] = error in pixels. out[14]: the wall shows what the lens really is, K's fx and fy
// times this. Draw with it.
int wv_frame(WV *, const uint8_t *gray, int w, int h, int stride, const float K[4], const float *turn, float *out);

// How the last search went, for the hints on the screen: likenesses, fits, nearest wall (or -1), milliseconds.
void wv_last_search(WV *, int *out);

// How much of the followed flat wall is really there: left, top, right, bottom as a share of its picture. A photo of
// the wall on a screen may be cut, and nothing should come out of the table around it. -1 / 2: the whole side is there.
void wv_seen(WV *, float *out);

// Forget what is being followed and search again.
void wv_reset(WV *);

// For the tools: features of one picture. kp: x, y, size, angle. desc: 128 bytes each.
int wv_features(const uint8_t *gray, int w, int h, int stride, int upsample, int max, float *kp, uint8_t *desc);
// For the tools: what the network (eye.h) sees in an upright picture. at: x, y. desc: 64 numbers each. Without weights:
// how many it has.
int wv_look(const float *weights, const uint8_t *gray, int w, int h, int stride, int max, float *at, float *desc);
// For the tools: search only, no following. info: matches, fits.
int wv_search(WV *, const uint8_t *gray, int w, int h, int stride, const float K[4], float *out, int *info);

#ifdef __cplusplus
}
#endif
