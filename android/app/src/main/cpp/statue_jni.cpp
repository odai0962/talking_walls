#include <jni.h>

#include "statue.h"

#define FN(ret, name) extern "C" JNIEXPORT ret JNICALL Java_com_luweibdeh_talking_1walls_StatueFigures_##name

FN(jlong, create)(JNIEnv *env, jobject, jbyteArray data) {
  jbyte *p = env->GetByteArrayElements(data, nullptr);
  if (!p) return 0;
  ST *s = st_create(reinterpret_cast<const uint8_t *>(p), env->GetArrayLength(data));
  env->ReleaseByteArrayElements(data, p, JNI_ABORT);
  return reinterpret_cast<jlong>(s);
}

FN(void, destroy)(JNIEnv *, jobject, jlong h) { st_destroy(reinterpret_cast<ST *>(h)); }

FN(jint, facing)(JNIEnv *env, jobject, jlong h, jfloatArray eye) {
  float e[3];
  env->GetFloatArrayRegion(eye, 0, 3, e);
  return st_facing(reinterpret_cast<ST *>(h), e);
}

FN(void, acts)(JNIEnv *env, jobject, jlong h, jfloatArray list, jint count, jdouble now) {
  jfloat *p = env->GetFloatArrayElements(list, nullptr);
  if (!p) return;
  st_acts(reinterpret_cast<ST *>(h), p, env->GetArrayLength(list) >= 6 * count ? count : 0, now);
  env->ReleaseFloatArrayElements(list, p, JNI_ABORT);
}

FN(jint, pose)(JNIEnv *env, jobject, jlong h, jint figure, jfloatArray eye, jdouble now, jfloatArray joints, jfloatArray face) {
  float e[3], j[ST_JOINTS * ST_FLOATS], f[4];
  env->GetFloatArrayRegion(eye, 0, 3, e);
  const int busy = st_pose(reinterpret_cast<ST *>(h), figure, e, now, j, f);
  env->SetFloatArrayRegion(joints, 0, ST_JOINTS * ST_FLOATS, j);
  env->SetFloatArrayRegion(face, 0, 4, f);
  return busy;
}

FN(jint, light)
(JNIEnv *env, jobject, jlong h, jobject luma, jint w, jint ht, jint stride, jfloatArray k, jfloatArray pose, jfloat part, jfloatArray gain) {
  auto *gray = static_cast<const uint8_t *>(env->GetDirectBufferAddress(luma));
  if (!gray || env->GetDirectBufferCapacity(luma) < static_cast<jlong>(stride) * (ht - 1) + w) return 0;
  float K[4], P[12], g[4];
  env->GetFloatArrayRegion(k, 0, 4, K);
  env->GetFloatArrayRegion(pose, 0, 12, P);
  env->GetFloatArrayRegion(gain, 0, 4, g);
  const int n = st_light(reinterpret_cast<ST *>(h), gray, w, ht, stride, K, P, part, g);
  env->SetFloatArrayRegion(gain, 0, 4, g);
  return n;
}
