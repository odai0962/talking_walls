package com.luweibdeh.talking_walls

import android.graphics.Bitmap
import java.nio.ByteBuffer

/**
 * المتعرّف تبعنا (native/wallvision، نفس الكود بالآيفون): بيعرف الحيط من أي جزء باين منه،
 * على الحيط نفسه أو على شاشة أو ورقة، وبيحسب مكانه بكل فريم. ما بده الشخص يتحرك.
 */
internal class WallTracker {
    private var handle = create()

    /** [R|t] صف صف (الكاميرا من الحيط، وعرض الرسمة = 1)، وبعدهم قديش النقاط راكبة، والغلط بالبكسل، وتصحيح العدسة. */
    val pose = FloatArray(15)

    /** العدسة زي ما الرسمة نفسها بتبيّنها: في موبايلات أرقامها غلط، والصورة على شاشة انأخدت بعدسة تانية. */
    val lens = FloatArray(4)

    /** آخر بحث: شبه، راكب، رقم الحيط الأقرب، الوقت بالميلي ثانية. */
    val search = IntArray(4)

    /** ضاع هلق (رجفة أو إيد قدّام الكاميرا)، والمكان تخمين لكم فريم. */
    val guessing: Boolean get() = pose[12] == 0f

    fun add(wall: Int, picture: Bitmap): Boolean {
        val px = IntArray(picture.width * picture.height)
        picture.getPixels(px, 0, picture.width, 0, 0, picture.width, picture.height)
        return addImage(handle, wall, px, picture.width, picture.height) > 0
    }

    fun add(wall: Int, model: ByteArray): Boolean = addModel(handle, wall, model) > 0

    /** رقم الحيط اللي قدّام الكاميرا، أو -1. */
    fun look(luma: ByteBuffer, w: Int, h: Int, stride: Int, k: FloatArray, turn: FloatArray?): Int {
        val wall = frame(handle, luma, w, h, stride, k, turn, pose)
        lastSearch(handle, search)
        k.copyInto(lens)
        if (wall >= 0 && pose[14] > 0f) {
            lens[0] *= pose[14]
            lens[1] *= pose[14]
        }
        return wall
    }

    /** وين بتخلص الرسمة إذا الصورة مقصوصة: يسار، فوق، يمين، تحت (نسبة). -1 و 2: الجهة كاملة. */
    fun part(out: FloatArray) = seen(handle, out)

    fun reset() = reset(handle)

    fun close() {
        if (handle != 0L) destroy(handle)
        handle = 0L
    }

    private external fun create(): Long
    private external fun destroy(h: Long)
    private external fun reset(h: Long)
    private external fun addImage(h: Long, wall: Int, argb: IntArray, w: Int, ht: Int): Int
    private external fun addModel(h: Long, wall: Int, data: ByteArray): Int
    private external fun frame(
        h: Long, luma: ByteBuffer, w: Int, ht: Int, stride: Int, k: FloatArray, turn: FloatArray?, out: FloatArray,
    ): Int
    private external fun lastSearch(h: Long, out: IntArray)
    private external fun seen(h: Long, out: FloatArray)

    companion object {
        init {
            System.loadLibrary("wallvision")
        }

        /**
         * بينسخ صورة الكاميرا لذاكرة عادية: الضو (w*h)، وبعده الألوان (U و V جنب بعض، بنص الحجم)،
         * كيف ما كانت الكاميرا مرتّبتهم. ذاكرة الكاميرا نفسها بطيئة، وفي أجهزة كرت الشاشة ما بيقرأ منها.
         */
        @JvmStatic
        external fun pack(
            y: ByteBuffer, yStride: Int, u: ByteBuffer, v: ByteBuffer, step: Int, stride: Int, w: Int, h: Int, out: ByteBuffer,
        ): Boolean
    }
}
