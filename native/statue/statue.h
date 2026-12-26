// The four women of the fountain: how they let go with one hand, talk, and hold on again.
//
// One small C library, shared by Android (JNI), iPhone (bridging header) and the preview tool.
// It only does the arithmetic of the pose; the drawing is in the shaders (assets/shaders/statue.*).
//
// Space of a figure: metres, x to her right (the left of the picture), y down, z from the fountain
// towards the person looking at her. The world of the fountain: the same, turned about its axis by the figure's angle.
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define ST_JOINTS 12   // see enum Joint in statue.cpp
#define ST_FLOATS 16   // of each joint: parent (3 rows of 4), then the turn (quaternion x y z w)

typedef struct ST ST;

/// data: the file written by tools/prepare_statue.py (only its header is read here). NULL if it is not one.
ST *st_create(const uint8_t *data, int size);
void st_destroy(ST *);

int st_figures(ST *);

/// Which figure somebody at `eye` (world, metres) is in front of.
int st_facing(ST *, const float eye[3]);

/// What they are doing, as often as it is known. acts: `count` times these six numbers:
///   figure, act, seconds since it began, how long it is, 1 if she is the one talking, how open her mouth is (0..1)
/// act: 0 still, 1 wave, 2 comb, 3 give, 4 warn, 5 push, 6 answer (minus: with her other hand).
/// A figure that is no longer in the list puts her hand back where it was, without a jump.
/// now: a clock in seconds that runs on, the same as in st_pose.
void st_acts(ST *, const float *acts, int count, double now);

/// The pose of one figure at this moment. eye: where the person is (world).
/// joints: ST_JOINTS * ST_FLOATS floats. face: lids (0 open .. 1 shut), mouth (0..1), 1 if her eyes are shut in the metal, 0.
/// Returns 0 if she is exactly as she stands, 1 if only her face is alive, 2 if she moved.
int st_pose(ST *, int figure, const float eye[3], double now, float *joints, float face[4]);

/// How the light falls on her today, against the day she was photographed: gain = g[c][0] + g[c][1..3] . normal.
/// gray + the camera (fx fy cx cy) + the pose (3x4) as in wallvision. Smoothed over the frames by the caller's k (0..1).
/// Returns how many points were used.
int st_light(ST *, const uint8_t *gray, int w, int h, int stride, const float K[4], const float pose[12], float k, float gain[4]);

#ifdef __cplusplus
}
#endif
