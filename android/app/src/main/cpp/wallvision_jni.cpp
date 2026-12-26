#include <jni.h>

#include <cstring>
#include <vector>

#include "wallvision.h"

#define FN(ret, name) extern "C" JNIEXPORT ret JNICALL Java_com_luweibdeh_talking_1walls_WallTracker_##name

FN(jlong, create)(JNIEnv *, jobject) { return reinterpret_cast<jlong>(wv_create(1)); }

FN(void, destroy)(JNIEnv *, jobject, jlong h) { wv_destroy(reinterpret_cast<WV *>(h)); }

FN(void, reset)(JNIEnv *, jobject, jlong h) { wv_reset(reinterpret_cast<WV *>(h)); }

FN(jint, addImage)(JNIEnv *env, jobject, jlong h, jint wall, jintArray argb, jint w, jint ht) {
  std::vector<uint8_t> gray(static_cast<size_t>(w) * ht);
  jint *p = env->GetIntArrayElements(argb, nullptr);
  if (!p) return -1;
  for (size_t i = 0; i < gray.size(); i++) {
    const uint32_t c = static_cast<uint32_t>(p[i]);
    gray[i] = static_cast<uint8_t>((77 * ((c >> 16) & 255) + 150 * ((c >> 8) & 255) + 29 * (c & 255) + 128) >> 8);
  }
  env->ReleaseIntArrayElements(argb, p, JNI_ABORT);
  return wv_add_image(reinterpret_cast<WV *>(h), wall, gray.data(), w, ht, w);
}

FN(jint, addModel)(JNIEnv *env, jobject, jlong h, jint wall, jbyteArray data) {
  jbyte *p = env->GetByteArrayElements(data, nullptr);
  if (!p) return -1;
  const int r = wv_add_model(reinterpret_cast<WV *>(h), wall, reinterpret_cast<const uint8_t *>(p), env->GetArrayLength(data));
  env->ReleaseByteArrayElements(data, p, JNI_ABORT);
  return r;
}

FN(jint, frame)
(JNIEnv *env, jobject, jlong h, jobject luma, jint w, jint ht, jint stride, jfloatArray k, jfloatArray turn, jfloatArray out) {
  auto *gray = static_cast<const uint8_t *>(env->GetDirectBufferAddress(luma));
  if (!gray || env->GetDirectBufferCapacity(luma) < static_cast<jlong>(stride) * (ht - 1) + w) return -1;
  float K[4], T[9], O[14] = {0};
  env->GetFloatArrayRegion(k, 0, 4, K);
  if (turn) env->GetFloatArrayRegion(turn, 0, 9, T);
  const int r = wv_frame(reinterpret_cast<WV *>(h), gray, w, ht, stride, K, turn ? T : nullptr, O);
  env->SetFloatArrayRegion(out, 0, 14, O);
  return r;
}

FN(void, seen)(JNIEnv *env, jobject, jlong h, jfloatArray out) {
  float v[4];
  wv_seen(reinterpret_cast<WV *>(h), v);
  env->SetFloatArrayRegion(out, 0, 4, v);
}

FN(void, lastSearch)(JNIEnv *env, jobject, jlong h, jintArray out) {
  int v[4] = {0};
  wv_last_search(reinterpret_cast<WV *>(h), v);
  jint j[4] = {v[0], v[1], v[2], v[3]};
  env->SetIntArrayRegion(out, 0, 4, j);
}

extern "C" JNIEXPORT jboolean JNICALL Java_com_luweibdeh_talking_1walls_WallTracker_pack(
    JNIEnv *env, jclass, jobject luma, jint lumaStride, jobject u, jobject v, jint step, jint stride, jint w, jint h,
    jobject out) {
  auto *y = static_cast<const uint8_t *>(env->GetDirectBufferAddress(luma));
  auto *a = static_cast<const uint8_t *>(env->GetDirectBufferAddress(u));
  auto *b = static_cast<const uint8_t *>(env->GetDirectBufferAddress(v));
  auto *o = static_cast<uint8_t *>(env->GetDirectBufferAddress(out));
  const int cw = w / 2, ch = h / 2;
  const jlong needY = static_cast<jlong>(lumaStride) * (h - 1) + w;
  const jlong needC = static_cast<jlong>(stride) * (ch - 1) + static_cast<jlong>(step) * (cw - 1) + 1;
  if (!y || !a || !b || !o || env->GetDirectBufferCapacity(luma) < needY || env->GetDirectBufferCapacity(u) < needC ||
      env->GetDirectBufferCapacity(v) < needC ||
      env->GetDirectBufferCapacity(out) < static_cast<jlong>(w) * h + static_cast<jlong>(cw) * ch * 2) {
    return JNI_FALSE;
  }
  for (int r = 0; r < h; r++, y += lumaStride, o += w) std::memcpy(o, y, static_cast<size_t>(w));
  for (int r = 0; r < ch; r++, a += stride, b += stride, o += 2 * cw) {
    if (step == 2) {
      for (int x = 0; x < cw; x++) o[2 * x] = a[2 * x], o[2 * x + 1] = b[2 * x];
    } else {
      for (int x = 0; x < cw; x++) o[2 * x] = a[step * x], o[2 * x + 1] = b[step * x];
    }
  }
  return JNI_TRUE;
}
