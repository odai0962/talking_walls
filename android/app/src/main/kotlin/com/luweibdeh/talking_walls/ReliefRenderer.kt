package com.luweibdeh.talking_walls

import android.opengl.GLES20
import android.opengl.GLES30
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.cos
import kotlin.math.sin

/**
 * شكل الرسمة الـ 3D من ملف ‎.relief (بيطلع من tools/prepare_wall.py، والصيغة
 * مكتوبة فيه). بيتحوّل لشبكة: كل نقطة فيها مكانها، ارتفاعها، وزن الراس، الظل،
 * الضو، ومن وين بناخد لون الحيط اللي وراها. و‎TWR2 فيه كمان من وين الرسمة بتاخد
 * لونها مكان الأسلاك اللي قدّامها.
 */
internal class ReliefMesh private constructor(
    val vertices: ByteBuffer,
    val indices: ByteBuffer,
    val indexCount: Int,
    val mask: ByteBuffer,
    val maskW: Int,
    val maskH: Int,
) {
    companion object {
        const val FLOATS = 11

        /** رسمة مستوية: مربّع واحد بلا عمق (عيونها وتمها بس بيتحركوا). */
        fun flat(): ReliefMesh {
            val v = ByteBuffer.allocateDirect(4 * FLOATS * 4).order(ByteOrder.nativeOrder())
            for (i in 0 until 4) {
                v.putFloat((i % 2).toFloat())
                v.putFloat((i / 2).toFloat())
                repeat(FLOATS - 2) { v.putFloat(0f) }
            }
            v.position(0)
            val idx = ByteBuffer.allocateDirect(12).order(ByteOrder.nativeOrder())
            for (k in intArrayOf(0, 2, 1, 1, 2, 3)) idx.putShort(k.toShort())
            idx.position(0)
            val m = ByteBuffer.allocateDirect(1)
            m.put(0, 255.toByte())
            return ReliefMesh(v, idx, 6, m, 1, 1)
        }

        fun parse(bytes: ByteArray): ReliefMesh {
            val b = ByteBuffer.wrap(bytes).order(ByteOrder.LITTLE_ENDIAN)
            val kind = if (bytes.size > 12) String(bytes, 0, 4, Charsets.US_ASCII) else ""
            require(kind == "TWR1" || kind == "TWR2") { "ملف العمق مش مزبوط" }
            val mends = kind == "TWR2"
            val nx = b.getShort(4).toInt() and 0xffff
            val ny = b.getShort(6).toInt() and 0xffff
            val mw = b.getShort(8).toInt() and 0xffff
            val mh = b.getShort(10).toInt() and 0xffff
            val n = nx * ny
            require(nx > 1 && ny > 1 && n < 65536 && bytes.size == 12 + (if (mends) 14 else 9) * n + mw * mh) { "حجم ملف العمق غلط" }
            val depth = 12
            val fillU = depth + 2 * n
            val fillV = fillU + 2 * n
            val head = fillV + 2 * n
            val shadow = head + n
            val light = shadow + n
            val mendU = light + n
            val mendV = mendU + 2 * n
            val mend = mendV + 2 * n
            val mask = if (mends) mend + n else mendU

            val v = ByteBuffer.allocateDirect(n * FLOATS * 4).order(ByteOrder.nativeOrder())
            for (i in 0 until n) {
                v.putFloat((i % nx) / (nx - 1f))
                v.putFloat((i / nx) / (ny - 1f))
                v.putFloat(if (mends) (bytes[mend + i].toInt() and 0xff) / 255f else 0f)
                v.putFloat((b.getShort(depth + 2 * i).toInt() and 0xffff) / 65535f)
                v.putFloat((bytes[head + i].toInt() and 0xff) / 255f)
                v.putFloat((bytes[shadow + i].toInt() and 0xff) / 255f)
                v.putFloat(bytes[light + i] / 127f)
                v.putFloat(b.getShort(fillU + 2 * i) / 65535f)
                v.putFloat(b.getShort(fillV + 2 * i) / 65535f)
                v.putFloat(if (mends) b.getShort(mendU + 2 * i) / 65535f else 0f)
                v.putFloat(if (mends) b.getShort(mendV + 2 * i) / 65535f else 0f)
            }
            v.position(0)

            val count = (nx - 1) * (ny - 1) * 6
            val idx = ByteBuffer.allocateDirect(count * 2).order(ByteOrder.nativeOrder())
            for (j in 0 until ny - 1) for (i in 0 until nx - 1) {
                val a = j * nx + i
                for (k in intArrayOf(a, a + nx, a + 1, a + 1, a + nx, a + nx + 1)) idx.putShort(k.toShort())
            }
            idx.position(0)

            val m = ByteBuffer.allocateDirect(mw * mh).order(ByteOrder.nativeOrder())
            m.put(bytes, mask, mw * mh)
            m.position(0)
            return ReliefMesh(v, idx, count, m, mw, mh)
        }
    }
}

/**
 * بيطلّع الرسمة 3D من الحيط، وبيحرّك عيونها وتمها بنفس الوقت.
 *
 * طبقتين: (1) الحيط ورا الشخص مع ظل خفيف، (2) الشخص نفسه طالع لبرا. وكل
 * الألوان من الكاميرا الحية. الحيط اللي ما إله ملف عمق بيضل مستوي، بس عيونه
 * وتمه بيتحركوا بنفس الطريقة.
 *
 * الـ shader بملفات assets/shaders/relief.*، ونفسه بيشتغل بـ
 * tools/relief_preview.py، وبيتحوّل للآيفون بـ tools/make_ios_shaders.py.
 */
internal class ReliefRenderer {
    private class Loaded(val vbo: Int, val ibo: Int, val mask: Int, val count: Int)

    private var program = 0
    private val uniforms = HashMap<String, Int>()
    private val loaded = HashMap<String, Loaded?>()
    private var flat: Loaded? = null
    private val rot = FloatArray(9)
    private val eyes = FloatArray(8)
    private val box = FloatArray(4)
    private val tilt = FloatArray(4)
    private val iris = FloatArray(8)

    /** لازم بكل مرة بينعمل فيها سياق رسم جديد. */
    fun create(vs: String, fs: String) {
        loaded.clear()
        uniforms.clear()
        program = Gl.program(vs, fs)
        flat = upload(ReliefMesh.flat())
    }

    private fun u(name: String): Int = uniforms.getOrPut(name) { GLES20.glGetUniformLocation(program, name) }

    fun has(asset: String): Boolean = loaded[asset] != null

    /** بيرفع الشبكة والقناع لكرت الشاشة. read بيقرأ الملف (أول مرة بس). */
    fun load(asset: String, read: (String) -> ByteArray?): Boolean {
        if (loaded.containsKey(asset)) return loaded[asset] != null
        loaded[asset] = null
        loaded[asset] = upload(ReliefMesh.parse(read(asset) ?: return false))
        return true
    }

    private fun upload(mesh: ReliefMesh): Loaded {
        val ids = IntArray(3)
        GLES20.glGenBuffers(2, ids, 0)
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, ids[0])
        GLES20.glBufferData(GLES20.GL_ARRAY_BUFFER, mesh.vertices.capacity(), mesh.vertices, GLES20.GL_STATIC_DRAW)
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, ids[1])
        GLES20.glBufferData(GLES20.GL_ELEMENT_ARRAY_BUFFER, mesh.indices.capacity(), mesh.indices, GLES20.GL_STATIC_DRAW)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, 0)
        GLES20.glGenTextures(1, ids, 2)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, ids[2])
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
        GLES20.glTexImage2D(
            GLES20.GL_TEXTURE_2D, 0, GLES30.GL_R8, mesh.maskW, mesh.maskH, 0,
            GLES30.GL_RED, GLES20.GL_UNSIGNED_BYTE, mesh.mask,
        )
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 4)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0)
        return Loaded(ids[0], ids[1], ids[2], mesh.indexCount)
    }

    /**
     * x يمين، y لبرا الحيط، z لتحت (محاور الحيط).
     * pitch موجب: الراس لتحت. yaw موجب: لليمين. roll موجب: مايل.
     * نفس الحساب بـ tools/relief_preview.py (rotation) وبالآيفون. النتيجة column-major.
     */
    private fun headRotation(pitch: Float, yaw: Float, roll: Float) {
        val cp = cos(pitch); val sp = sin(pitch)
        val cy = cos(yaw); val sy = sin(yaw)
        val cr = cos(roll); val sr = sin(roll)
        // Ry(roll) * Rz(yaw) * Rx(pitch)
        rot[0] = cr * cy; rot[1] = -sy; rot[2] = -sr * cy
        rot[3] = cr * sy * cp + sr * sp; rot[4] = cy * cp; rot[5] = -sr * sy * cp + cr * sp
        rot[6] = -cr * sy * sp + sr * cp; rot[7] = -cy * sp; rot[8] = sr * sy * sp + cr * cp
    }

    /** spec = null: رسمة مستوية، والحركة بتكبر وبتصغر مع ظهور الوجه. */
    fun draw(
        spec: Relief?,
        parts: List<FacePart>,
        cameraTexture: Int,
        ndcToUv: FloatArray,
        mvp: FloatArray,
        extentX: Float,
        extentZ: Float,
        a: FaceAnimator,
        seen: FloatArray,
    ) {
        val m = (if (spec == null) flat else loaded[spec.asset]) ?: return
        val height = (spec?.depth ?: 0f) * extentX
        val rise = if (spec == null) 0f else a.rise
        val power = if (spec == null) (a.vis * a.face).coerceIn(0f, 1f) else 1f

        eyes.fill(0f)
        box.fill(0f)
        tilt.fill(0f)
        iris.fill(0f)
        var covered = 0f
        var e = 0
        // عمود أو إشي ثابت قدّامها: الجزء اللي وراه بيضل زي ما هو مرسوم
        var eyesFree = 1f
        var mouthFree = 1f
        for (p in parts) {
            if (!p.isWarp) continue
            val free = spec?.inView(p, a.eyeX / extentX + 0.5f, a.eyeOut / extentX) ?: 1f
            if (p.kind == "eye") eyesFree = minOf(eyesFree, free) else if (p.kind == "mouth") mouthFree = free
            if (p.kind == "eye" && e < 2) {
                eyes[4 * e] = p.x; eyes[4 * e + 1] = p.y; eyes[4 * e + 2] = p.w; eyes[4 * e + 3] = p.h
                for (k in p.iris.indices) iris[4 * e + k] = p.iris[k]
                tilt[e++] = p.tilt
            } else if (p.kind == "mouth") {
                box[0] = p.x; box[1] = p.y; box[2] = p.w; box[3] = p.h
                tilt[2] = p.tilt
                tilt[3] = p.bow
                covered = if (p.covered) 1f else 0f
            }
        }
        headRotation(a.headPitch * rise, a.headYaw * rise, a.headRoll * rise)

        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE1)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, m.mask)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, cameraTexture)
        GLES20.glUniform1i(u("u_Cam"), 0)
        GLES20.glUniform1i(u("u_Mask"), 1)
        GLES20.glUniformMatrix4fv(u("u_Mvp"), 1, false, mvp, 0)
        GLES20.glUniformMatrix4fv(u("u_MvpF"), 1, false, mvp, 0)
        GLES20.glUniform3f(u("u_Size"), extentX, extentZ, height)
        GLES20.glUniform3f(u("u_SizeF"), extentX, extentZ, height)
        GLES20.glUniformMatrix3fv(u("u_NdcToUv"), 1, false, ndcToUv, 0)
        GLES20.glUniformMatrix3fv(u("u_HeadRot"), 1, false, rot, 0)
        GLES20.glUniform3f(
            u("u_Neck"),
            ((spec?.neckX ?: 0.5f) - 0.5f) * extentX, 0.25f * height * rise, ((spec?.neckY ?: 0.5f) - 0.5f) * extentZ,
        )
        GLES20.glUniform4fv(u("u_Eyes"), 2, eyes, 0)
        GLES20.glUniform4fv(u("u_Mouth"), 1, box, 0)
        GLES20.glUniform4fv(u("u_Tilt"), 1, tilt, 0)
        GLES20.glUniform4fv(u("u_Iris"), 2, iris, 0)
        // العيون بتترك مكانها المرسوم شوي شوي وهي طالعة
        val look = (if (spec == null) power else rise) * eyesFree
        GLES20.glUniform4f(u("u_Face"), a.eyeClose * power * eyesFree, a.gazeX * look, a.gazeY * look, a.mouth * power * mouthFree)
        GLES20.glUniform4f(u("u_Glint"), (spec?.glint ?: 0f) * a.talk * rise, a.glintPhase, spec?.lid ?: 0f, covered)
        GLES20.glUniform4fv(u("u_Seen"), 1, seen, 0)
        GLES20.glUniform2f(u("u_Wind"), (spec?.wind ?: 0f) * extentX * a.gust, a.windPhase)

        val stride = ReliefMesh.FLOATS * 4
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, m.vbo)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, m.ibo)
        GLES20.glVertexAttribPointer(0, 3, GLES20.GL_FLOAT, false, stride, 0)
        GLES20.glVertexAttribPointer(1, 4, GLES20.GL_FLOAT, false, stride, 12)
        GLES20.glVertexAttribPointer(2, 4, GLES20.GL_FLOAT, false, stride, 28)
        for (i in 0..2) GLES20.glEnableVertexAttribArray(i)

        GLES20.glDisable(GLES20.GL_CULL_FACE)
        val light = spec?.light ?: 0f
        for (layer in (if (spec == null) 1 else 0)..1) {
            GLES20.glUniform4f(u("u_Move"), rise, a.breath, layer.toFloat(), light)
            GLES20.glUniform4f(u("u_MoveF"), rise, a.breath, layer.toFloat(), light)
            if (layer == 0 || spec == null) {
                GLES20.glDisable(GLES20.GL_DEPTH_TEST)
                GLES20.glDisable(GLES20.GL_BLEND)
            } else {
                // الأنف بيغطّي الخد لما تطلّع من الجنب
                GLES20.glEnable(GLES20.GL_DEPTH_TEST)
                GLES20.glDepthMask(true)
                GLES20.glDepthFunc(GLES20.GL_LEQUAL)
                GLES20.glEnable(GLES20.GL_BLEND)
                GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
            }
            GLES20.glDrawElements(GLES20.GL_TRIANGLES, m.count, GLES20.GL_UNSIGNED_SHORT, 0)
        }

        // الرسّامين التانيين بيستخدموا مصفوفات من الذاكرة، فلازم نفك الـ buffers
        for (i in 0..2) GLES20.glDisableVertexAttribArray(i)
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, 0)
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDisable(GLES20.GL_BLEND)
    }
}
