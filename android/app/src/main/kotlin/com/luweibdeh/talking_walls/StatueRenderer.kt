package com.luweibdeh.talking_walls

import android.opengl.GLES20
import android.opengl.GLES30
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** كيف بتتحرك بنات النافورة (native/statue، نفس الكود بالآيفون). */
internal class StatueFigures(data: ByteArray) {
    private var handle = create(data)

    init {
        require(handle != 0L) { "ملف المجسّم مش مزبوط" }
    }

    /** أي وحدة قدّام الشخص اللي واقف عند eye. */
    fun facing(eye: FloatArray): Int = facing(handle, eye)

    fun acts(list: FloatArray, now: Double) = acts(handle, list, list.size / 6, now)

    /** 0: زي ما هي واقفة، 1: وجهها بس، 2: تحرّكت. */
    fun pose(figure: Int, eye: FloatArray, now: Double, joints: FloatArray, face: FloatArray): Int =
        pose(handle, figure, eye, now, joints, face)

    fun light(luma: ByteBuffer, w: Int, h: Int, k: FloatArray, pose: FloatArray, part: Float, gain: FloatArray): Int =
        light(handle, luma, w, h, w, k, pose, part, gain)

    fun close() {
        if (handle != 0L) destroy(handle)
        handle = 0L
    }

    private external fun create(data: ByteArray): Long
    private external fun destroy(h: Long)
    private external fun facing(h: Long, eye: FloatArray): Int
    private external fun acts(h: Long, list: FloatArray, count: Int, now: Double)
    private external fun pose(h: Long, figure: Int, eye: FloatArray, now: Double, joints: FloatArray, face: FloatArray): Int
    private external fun light(
        h: Long, luma: ByteBuffer, w: Int, ht: Int, stride: Int, k: FloatArray, pose: FloatArray, part: Float, gain: FloatArray,
    ): Int

    companion object {
        const val JOINTS = 12
        const val FLOATS = 16

        init {
            System.loadLibrary("wallvision")
        }
    }
}

/**
 * بيرسم المجسّم فوق النافورة الحقيقية. الثابت منه ما بينرسم: بكسلات الكاميرا نفسها. واللي
 * بيتحرك بياخد لونه من مكانه الحقيقي بالصورة الحية.
 *
 * أربع مراحل: (1) وين كل إشي هلق، (2) تعبية اللي ورا الإيد، (3) الرسم، (4) للشاشة.
 * نفسها بـ tools/statue_preview.py وبالآيفون (StatueRenderer.swift).
 */
internal class StatueRenderer {
    private class Figure(val angle: Float, val first: Int, val count: Int, val pivots: FloatArray, val face: FloatArray)

    private class Loaded(
        val figures: StatueFigures, val list: List<Figure>, val still: Figure, val vbo: Int, val ibo: Int,
    )

    private class Program(val id: Int) {
        private val at = HashMap<String, Int>()
        fun u(name: String): Int = at.getOrPut(name) { GLES20.glGetUniformLocation(id, name) }
        fun use() = GLES20.glUseProgram(id)
    }

    private var ready = false
    private var restProgram = Program(0)
    private var fillProgram = Program(0)
    private var mainProgram = Program(0)
    private var copyProgram = Program(0)
    private val loaded = HashMap<String, Loaded?>()

    // صور الشغل: بتنعمل من جديد لما يتغيّر حجم الشاشة
    private var width = 0
    private var height = 0
    private val names = ArrayList<Int>() // كل الـ textures
    private val buffers = ArrayList<Int>() // renderbuffers
    private val frames = ArrayList<Int>()
    private var restTex = 0
    private var madeTex = 0 // نفس المجسّم بالألوان اللي منعرفها
    private var restFrame = 0
    private var camTex = 0
    private var camFrame = 0
    private class Level(val w: Int, val h: Int, val down: Int, val downFrame: Int, val up: Int, val upFrame: Int)
    private val levels = ArrayList<Level>() // اللون
    private val lighter = ArrayList<Level>() // قديش الصورة الحية أفتح من المجسّم
    private var smoothFrame = 0
    private var outTex = 0
    private var outFrame = 0

    private val gain = floatArrayOf(1f, 0f, 0f, 0f)
    private var lit = false
    private var detail = 1080f // أقصر ضلع للصورة اللي بنرسمها
    private var pace = 0.033f
    private var paced = 0
    private var drawnAt = 0.0
    private var told: FloatArray? = null
    private val eye = FloatArray(3)
    private val view = FloatArray(16)
    private val place = FloatArray(16)
    private val model = FloatArray(16)
    private val mvp = FloatArray(16)
    private val joints = Array(9) { FloatArray(StatueFigures.JOINTS * StatueFigures.FLOATS) }
    private val faces = Array(9) { FloatArray(4) }
    private val parent = FloatArray(36 * 4)
    private val turns = FloatArray(12 * 4)
    private val corners = Gl.floats(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)

    /** لازم بكل مرة بينعمل فيها سياق رسم جديد. */
    fun create(read: (String) -> ByteArray?) {
        ready = false
        for (l in loaded.values) l?.figures?.close()
        loaded.clear()
        width = 0
        names.clear()
        buffers.clear()
        frames.clear()
        levels.clear()
        lighter.clear()
        fun text(name: String) = String(read("assets/shaders/$name") ?: error("$name مش موجود"), Charsets.UTF_8)
        val vs = text("statue.vert")
        val quad = """
            #version 300 es
            layout(location = 0) in vec2 a_Pos;
            out vec2 v_Uv;
            void main() {
              v_Uv = a_Pos * 0.5 + 0.5;
              gl_Position = vec4(a_Pos, 0.0, 1.0);
            }
        """.trimIndent()
        restProgram = Program(Gl.program(vs, text("statue_rest.frag")))
        mainProgram = Program(Gl.program(vs, text("statue.frag")))
        fillProgram = Program(Gl.program(quad, text("statue_fill.frag")))
        copyProgram = Program(
            Gl.program(
                quad,
                """
                #version 300 es
                precision mediump float;
                uniform sampler2D u_Tex;
                in vec2 v_Uv;
                out vec4 o_Color;
                void main() { o_Color = vec4(texture(u_Tex, v_Uv).rgb, 1.0); }
                """.trimIndent(),
            ),
        )
        ready = true
    }

    fun has(asset: String): Boolean = ready && loaded[asset] != null

    fun load(asset: String, read: (String) -> ByteArray?) {
        loaded[asset] = null
        val data = read(asset) ?: return
        val b = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN)
        val figures = StatueFigures(data)
        val n = b.getInt(4)
        val lamps = b.getInt(8)
        val vertices = b.getInt(12)
        val indices = b.getInt(16)
        var p = 20
        val list = ArrayList<Figure>()
        repeat(n) {
            val f = FloatArray(53) { i -> b.getFloat(p + 20 + 4 * i) }
            val pivots = FloatArray(StatueFigures.JOINTS * 4)
            fun put(joint: Int, from: Int) = System.arraycopy(f, from, pivots, 4 * joint, 3)
            put(1, 0)
            for (a in 0..1) {
                val arm = 3 + 15 * a
                val j = 2 + 5 * a
                put(j, arm)
                put(j + 1, arm + 3)
                put(j + 2, arm + 3)
                put(j + 3, arm + 6)
                put(j + 4, arm + 9)
            }
            list.add(Figure(b.getFloat(p), b.getInt(p + 12), b.getInt(p + 16), pivots, f.copyOfRange(33, 53)))
            p += 20 + 53 * 4
        }
        p += lamps * 28
        val still = Figure(0f, b.getInt(p), b.getInt(p + 4), FloatArray(StatueFigures.JOINTS * 4), FloatArray(20))
        p += 8
        require(data.size == p + vertices * STRIDE + indices * 4) { "حجم ملف المجسّم غلط" }
        val ids = IntArray(2)
        GLES20.glGenBuffers(2, ids, 0)
        val direct = ByteBuffer.allocateDirect(data.size - p)
        direct.put(data, p, data.size - p)
        direct.position(0)
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, ids[0])
        GLES20.glBufferData(GLES20.GL_ARRAY_BUFFER, vertices * STRIDE, direct, GLES20.GL_STATIC_DRAW)
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0)
        direct.position(vertices * STRIDE)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, ids[1])
        GLES20.glBufferData(GLES20.GL_ELEMENT_ARRAY_BUFFER, indices * 4, direct, GLES20.GL_STATIC_DRAW)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, 0)
        loaded[asset] = Loaded(figures, list, still, ids[0], ids[1])
    }

    /** حيط تاني أو ضاعت: الضو بينحسب من أول. */
    fun forget() {
        lit = false
        told = null
    }

    /** أي وحدة قدّام الكاميرا. */
    fun facing(asset: String, pose: FloatArray): Int {
        val m = loaded[asset] ?: return -1
        stand(pose)
        return m.figures.facing(eye)
    }

    private fun stand(p: FloatArray) {
        for (c in 0..2) eye[c] = -(p[c] * p[3] + p[4 + c] * p[7] + p[8 + c] * p[11])
    }

    /** ضو اليوم من صورة الكاميرا. */
    fun light(asset: String, luma: ByteBuffer, w: Int, h: Int, lens: FloatArray, pose: FloatArray) {
        val m = loaded[asset] ?: return
        if (m.figures.light(luma, w, h, lens, pose, if (lit) 0.08f else 1f, gain) > 0) lit = true
    }

    /**
     * pose: [R|t] صف صف، الكاميرا من النافورة. proj: من الكاميرا للشاشة. acts: مين شو بتعمل هلق.
     * بيرسم فوق صورة الكاميرا اللي عالشاشة.
     */
    fun draw(
        asset: String, picture: CameraPicture, pose: FloatArray, proj: FloatArray, acts: FloatArray, now: Double,
        viewW: Int, viewH: Int,
    ) {
        val m = loaded[asset] ?: return
        stand(pose)
        if (acts !== told) { // رسالة جديدة من Flutter
            told = acts
            m.figures.acts(acts, now)
        }
        var busy = 0
        for (i in m.list.indices) busy = max(busy, m.figures.pose(i, eye, now, joints[i], faces[i]))
        if (busy == 0) return // كلهم زي ما هم: الصورة الحية بتكفي

        keepUp(now)
        val scale = min(1f, detail / min(viewW, viewH))
        sizes((viewW * scale).toInt() / 2 * 2, (viewH * scale).toInt() / 2 * 2)
        for (r in 0..2) for (c in 0..3) view[c * 4 + r] = pose[r * 4 + c]
        view[3] = 0f
        view[7] = 0f
        view[11] = 0f
        view[15] = 1f
        // حوالين الإيد: كم بكسل بنعتبرهم منها (بيكبر لما تقرّب)
        val focal = (abs(proj[0]) + abs(proj[4])) * 0.5f * width
        val reach = (0.0095f * focal / max(1f, hypot(eye[0], eye[2]))).coerceIn(3f, 16f)

        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glDisable(GLES20.GL_CULL_FACE)

        // 1: وين كل إشي بالحقيقة
        val hw = width / 2
        val hh = height / 2
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, restFrame)
        GLES20.glViewport(0, 0, hw, hh)
        GLES20.glEnable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthFunc(GLES20.GL_LEQUAL)
        GLES20.glDepthMask(true)
        GLES20.glClear(GLES20.GL_DEPTH_BUFFER_BIT)
        GLES30.glClearBufferfv(GLES30.GL_COLOR, 0, FAR, 0)
        GLES30.glClearBufferfv(GLES30.GL_COLOR, 1, NONE, 0)
        GLES20.glClearColor(0f, 0f, 0f, 1f)
        bind(m)
        meshes(restProgram, m, proj, picture, reach, true)
        unbind()

        // 2: الصورة بلا اللي بيتحرك
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, camFrame)
        picture.draw()
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        fillProgram.use()
        GLES20.glUniform1i(fillProgram.u("u_Fine"), 0)
        GLES20.glUniform1i(fillProgram.u("u_Rough"), 1)
        GLES20.glUniform1i(fillProgram.u("u_Made"), 2)
        texture(2, madeTex)
        fill(levels, 0f, reach)
        fill(lighter, 3f, reach)

        // 3: الرسم، بأطراف ناعمة
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, smoothFrame)
        GLES20.glViewport(0, 0, width, height)
        GLES20.glClear(GLES20.GL_COLOR_BUFFER_BIT or GLES20.GL_DEPTH_BUFFER_BIT)
        texture(0, picture.textureId)
        texture(1, restTex)
        texture(2, levels[0].up)
        texture(3, lighter[0].up)
        texture(4, lighter.last().down)
        bind(m)
        backdrop(picture, reach)
        GLES20.glEnable(GLES20.GL_DEPTH_TEST)
        meshes(mainProgram, m, proj, picture, reach, false)
        unbind()
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glBindFramebuffer(GLES30.GL_READ_FRAMEBUFFER, smoothFrame)
        GLES20.glBindFramebuffer(GLES30.GL_DRAW_FRAMEBUFFER, outFrame)
        GLES30.glBlitFramebuffer(0, 0, width, height, 0, 0, width, height, GLES20.GL_COLOR_BUFFER_BIT, GLES20.GL_NEAREST)

        // 4: للشاشة
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        GLES20.glViewport(0, 0, viewW, viewH)
        copyProgram.use()
        texture(0, outTex)
        GLES20.glUniform1i(copyProgram.u("u_Tex"), 0)
        quad()
        for (unit in 4 downTo 1) texture(unit, 0)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
    }

    /** موبايل ما بيلحّق (أقل من 20 فريم بالثانية): بنرسم أصغر شوي بدل ما تصير الحركة تقطّع. */
    private fun keepUp(now: Double) {
        val dt = (now - drawnAt).toFloat()
        drawnAt = now
        if (dt <= 0f || dt > 0.5f) return // كانوا واقفين
        pace += (dt - pace) * 0.04f
        if (++paced < 60 || pace < 0.05f || detail <= 540f) return
        detail *= 0.75f
        paced = 0
        pace = 0.033f
    }

    /** من كبير لصغير، وبعدين من صغير لكبير: المكان الفاضي بياخد من اللي حواليه. */
    private fun fill(list: List<Level>, start: Float, reach: Float) {
        for ((i, l) in list.withIndex()) {
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, l.downFrame)
            GLES20.glViewport(0, 0, l.w, l.h)
            texture(0, if (i == 0) camTex else list[i - 1].down)
            texture(1, restTex)
            val w = if (i == 0) width / 2 else list[i - 1].w
            val h = if (i == 0) height / 2 else list[i - 1].h
            GLES20.glUniform4f(fillProgram.u("u_Step"), 1f / w, 1f / h, if (i == 0) start else 1f, reach / 2 + 1.5f)
            quad()
        }
        for (i in list.indices.reversed()) {
            val l = list[i]
            val last = i == list.size - 1
            val rough = if (last) l else list[i + 1]
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, l.upFrame)
            GLES20.glViewport(0, 0, l.w, l.h)
            texture(0, l.down)
            texture(1, if (last) l.down else rough.up)
            GLES20.glUniform4f(fillProgram.u("u_Step"), 1f / rough.w, 1f / rough.h, 2f, 0f)
            quad()
        }
    }

    private fun meshes(p: Program, m: Loaded, proj: FloatArray, picture: CameraPicture, reach: Float, rest: Boolean) {
        p.use()
        if (!rest) samplers(p, picture, reach)
        for (i in 0..m.list.size) {
            val f = if (i < m.list.size) m.list[i] else m.still
            val s = sin(f.angle)
            val c = cos(f.angle)
            // من مكان البنت للعالم
            place.fill(0f)
            place[0] = c
            place[2] = -s
            place[5] = 1f
            place[8] = s
            place[10] = c
            place[15] = 1f
            android.opengl.Matrix.multiplyMM(model, 0, view, 0, place, 0)
            android.opengl.Matrix.multiplyMM(mvp, 0, proj, 0, model, 0)
            GLES20.glUniformMatrix4fv(p.u("u_Mvp"), 1, false, mvp, 0)
            if (i < m.list.size) {
                val j = joints[i]
                for (k in 0 until StatueFigures.JOINTS) {
                    System.arraycopy(j, k * 16, parent, k * 12, 12)
                    System.arraycopy(j, k * 16 + 12, turns, k * 4, 4)
                }
            } else {
                for (k in 0 until StatueFigures.JOINTS) {
                    for (q in 0 until 12) parent[k * 12 + q] = if (q % 5 == 0) 1f else 0f
                    for (q in 0..3) turns[k * 4 + q] = if (q == 3) 1f else 0f
                }
            }
            GLES20.glUniform4fv(p.u("u_Parent"), 36, parent, 0)
            GLES20.glUniform4fv(p.u("u_Turn"), 12, turns, 0)
            GLES20.glUniform4fv(p.u("u_Pivot"), 12, f.pivots, 0)
            GLES20.glUniform4f(p.u("u_Pass"), if (rest) 1f else 0f, 0f, 0f, 0f)
            val row = if (rest) "u_Row" else "u_RowF"
            GLES20.glUniform4f(p.u(row), model[2], model[6], model[10], model[14])
            GLES20.glUniform4f(p.u("u_Gain"), gain[0], c * gain[1] - s * gain[3], gain[2], s * gain[1] + c * gain[3])
            if (!rest) {
                GLES20.glUniformMatrix4fv(p.u("u_MvpF"), 1, false, mvp, 0)
                GLES20.glUniform4f(p.u("u_Eye"), c * eye[0] - s * eye[2], eye[1], s * eye[0] + c * eye[2], 0f)
                val a = f.face
                val out = floatArrayOf(
                    a[0], a[1], a[2], 0f, a[3], a[4], a[5], 0f, a[6], a[7], a[8], 0f,
                    a[4] * a[8] - a[5] * a[7], a[5] * a[6] - a[3] * a[8], a[3] * a[7] - a[4] * a[6], 0f,
                )
                GLES20.glUniform4fv(p.u("u_FaceAt"), 4, out, 0)
                GLES20.glUniform4fv(p.u("u_Mouth"), 1, a, 9)
                GLES20.glUniform4fv(p.u("u_Eyes"), 2, floatArrayOf(a[13], a[14], a[17], a[18], a[15], a[16], a[17], a[18]), 0)
                val now = if (i < m.list.size) faces[i] else NONE
                GLES20.glUniform4f(p.u("u_Now"), now[0], now[1], now[2], 0f)
            }
            GLES20.glDrawElements(GLES20.GL_TRIANGLES, f.count, GLES20.GL_UNSIGNED_INT, f.first * 4)
        }
    }

    private fun samplers(p: Program, picture: CameraPicture, reach: Float) {
        GLES20.glUniform1i(p.u("u_Cam"), 0)
        GLES20.glUniform1i(p.u("u_RestTex"), 1)
        GLES20.glUniform1i(p.u("u_Filled"), 2)
        GLES20.glUniform1i(p.u("u_Lighter"), 3)
        GLES20.glUniform1i(p.u("u_Tone"), 4)
        GLES20.glUniform4f(p.u("u_Tint"), 1f, 1f, 1f, 1f)
        GLES20.glUniformMatrix3fv(p.u("u_NdcToUv"), 1, false, picture.ndcToUv, 0)
        GLES20.glUniform4f(p.u("u_Px"), 1f / width, 1f / height, reach / width, reach / height)
    }

    /** الخلفية: نفس برنامج الرسم، بمثلث بيغطّي الشاشة. */
    private fun backdrop(picture: CameraPicture, reach: Float) {
        val p = mainProgram
        p.use()
        samplers(p, picture, reach)
        GLES20.glUniform4f(p.u("u_Eye"), 0f, 0f, 0f, 1f)
        GLES20.glUniform4f(p.u("u_Pass"), 2f, 0f, 0f, 0f)
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLES, 0, 3)
    }

    private fun texture(unit: Int, id: Int) {
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0 + unit)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, id)
    }

    private fun quad() {
        GLES20.glVertexAttribPointer(0, 2, GLES20.GL_FLOAT, false, 0, corners)
        GLES20.glEnableVertexAttribArray(0)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(0)
    }

    private fun bind(m: Loaded) {
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, m.vbo)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, m.ibo)
        GLES20.glVertexAttribPointer(0, 3, GLES20.GL_FLOAT, false, STRIDE, 0)
        GLES20.glVertexAttribPointer(1, 4, GLES20.GL_BYTE, true, STRIDE, 12)
        GLES20.glVertexAttribPointer(2, 4, GLES20.GL_UNSIGNED_BYTE, true, STRIDE, 16)
        GLES20.glVertexAttribPointer(3, 4, GLES20.GL_UNSIGNED_BYTE, true, STRIDE, 20)
        for (i in 0..3) GLES20.glEnableVertexAttribArray(i)
    }

    private fun unbind() {
        for (i in 0..3) GLES20.glDisableVertexAttribArray(i)
        GLES20.glBindBuffer(GLES20.GL_ARRAY_BUFFER, 0)
        GLES20.glBindBuffer(GLES20.GL_ELEMENT_ARRAY_BUFFER, 0)
    }

    // ---------------------------------------------------------------- الصور اللي منشتغل عليها

    private fun sizes(w: Int, h: Int) {
        if (w == width && h == height) return
        if (width != 0) {
            GLES20.glDeleteTextures(names.size, names.toIntArray(), 0)
            GLES20.glDeleteRenderbuffers(buffers.size, buffers.toIntArray(), 0)
            GLES20.glDeleteFramebuffers(frames.size, frames.toIntArray(), 0)
            names.clear()
            buffers.clear()
            frames.clear()
            levels.clear()
            lighter.clear()
        }
        width = w
        height = h
        val hw = w / 2
        val hh = h / 2
        restTex = picture(hw, hh, GLES20.GL_NEAREST)
        madeTex = picture(hw, hh, GLES20.GL_LINEAR)
        restFrame = frame(restTex)
        GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES30.GL_COLOR_ATTACHMENT1, GLES20.GL_TEXTURE_2D, madeTex, 0)
        GLES30.glDrawBuffers(2, intArrayOf(GLES20.GL_COLOR_ATTACHMENT0, GLES30.GL_COLOR_ATTACHMENT1), 0)
        depth(hw, hh, 0)
        check(GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER) == GLES20.GL_FRAMEBUFFER_COMPLETE) { "rest" }
        camTex = picture(hw, hh, GLES20.GL_LINEAR)
        camFrame = frame(camTex)
        var lw = hw
        var lh = hh
        while (min(lw, lh) > 2) {
            for (list in listOf(levels, lighter)) {
                if (list === lighter && lw == hw) continue // نص الدقة بتكفّيها
                val a = picture(lw, lh, GLES20.GL_LINEAR)
                val b = picture(lw, lh, GLES20.GL_LINEAR)
                list.add(Level(lw, lh, a, frame(a), b, frame(b)))
            }
            lw = (lw + 1) / 2
            lh = (lh + 1) / 2
        }
        outTex = picture(w, h, GLES20.GL_LINEAR)
        outFrame = frame(outTex)
        val most = IntArray(1)
        GLES20.glGetIntegerv(GLES30.GL_MAX_SAMPLES, most, 0)
        val samples = min(4, max(1, most[0]))
        val ids = IntArray(1)
        GLES20.glGenFramebuffers(1, ids, 0)
        smoothFrame = ids[0]
        frames.add(ids[0])
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, smoothFrame)
        GLES20.glGenRenderbuffers(1, ids, 0)
        buffers.add(ids[0])
        GLES20.glBindRenderbuffer(GLES20.GL_RENDERBUFFER, ids[0])
        GLES30.glRenderbufferStorageMultisample(GLES20.GL_RENDERBUFFER, samples, GLES30.GL_RGBA8, w, h)
        GLES20.glFramebufferRenderbuffer(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_RENDERBUFFER, ids[0])
        depth(w, h, samples)
        check(GLES20.glCheckFramebufferStatus(GLES20.GL_FRAMEBUFFER) == GLES20.GL_FRAMEBUFFER_COMPLETE) { "framebuffer" }
        GLES20.glBindRenderbuffer(GLES20.GL_RENDERBUFFER, 0)
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
    }

    private fun picture(w: Int, h: Int, filter: Int): Int {
        val id = IntArray(1)
        GLES20.glGenTextures(1, id, 0)
        names.add(id[0])
        texture(0, id[0])
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, filter)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, filter)
        GLES30.glTexStorage2D(GLES20.GL_TEXTURE_2D, 1, GLES30.GL_RGBA8, w, h)
        return id[0]
    }

    private fun frame(texture: Int): Int {
        val id = IntArray(1)
        GLES20.glGenFramebuffers(1, id, 0)
        frames.add(id[0])
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, id[0])
        GLES20.glFramebufferTexture2D(GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, texture, 0)
        return id[0]
    }

    /** عمق للـ framebuffer اللي شغّال هلق. */
    private fun depth(w: Int, h: Int, samples: Int) {
        val id = IntArray(1)
        GLES20.glGenRenderbuffers(1, id, 0)
        buffers.add(id[0])
        GLES20.glBindRenderbuffer(GLES20.GL_RENDERBUFFER, id[0])
        if (samples > 0) {
            GLES30.glRenderbufferStorageMultisample(GLES20.GL_RENDERBUFFER, samples, GLES30.GL_DEPTH_COMPONENT24, w, h)
        } else {
            GLES20.glRenderbufferStorage(GLES20.GL_RENDERBUFFER, GLES30.GL_DEPTH_COMPONENT24, w, h)
        }
        GLES20.glFramebufferRenderbuffer(GLES20.GL_FRAMEBUFFER, GLES20.GL_DEPTH_ATTACHMENT, GLES20.GL_RENDERBUFFER, id[0])
    }

    private companion object {
        const val STRIDE = 24
        val NONE = FloatArray(4)
        val FAR = floatArrayOf(1f, 1f, 0f, 0f)
    }
}
