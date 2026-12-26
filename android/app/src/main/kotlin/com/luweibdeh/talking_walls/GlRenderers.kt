package com.luweibdeh.talking_walls

import android.graphics.Bitmap
import android.media.Image
import android.opengl.GLES20
import android.opengl.GLES30
import android.opengl.GLUtils
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer

internal object Gl {
    fun floats(vararg v: Float): FloatBuffer =
        ByteBuffer.allocateDirect(v.size * 4).order(ByteOrder.nativeOrder()).asFloatBuffer().apply {
            put(v)
            position(0)
        }

    private fun compile(type: Int, src: String): Int {
        val shader = GLES20.glCreateShader(type)
        GLES20.glShaderSource(shader, src)
        GLES20.glCompileShader(shader)
        val ok = IntArray(1)
        GLES20.glGetShaderiv(shader, GLES20.GL_COMPILE_STATUS, ok, 0)
        if (ok[0] == 0) {
            val log = GLES20.glGetShaderInfoLog(shader)
            GLES20.glDeleteShader(shader)
            throw RuntimeException("Shader compile failed: $log")
        }
        return shader
    }

    fun program(vs: String, fs: String): Int {
        val p = GLES20.glCreateProgram()
        GLES20.glAttachShader(p, compile(GLES20.GL_VERTEX_SHADER, vs))
        GLES20.glAttachShader(p, compile(GLES20.GL_FRAGMENT_SHADER, fs))
        GLES20.glLinkProgram(p)
        val ok = IntArray(1)
        GLES20.glGetProgramiv(p, GLES20.GL_LINK_STATUS, ok, 0)
        if (ok[0] == 0) throw RuntimeException("Program link failed: ${GLES20.glGetProgramInfoLog(p)}")
        return p
    }

    /** بيرفع صورة كـ texture مع mipmaps (الصورة بتضل ناعمة لما تصغر على البعد). */
    fun texture(bitmap: Bitmap): Int {
        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, ids[0])
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR_MIPMAP_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLUtils.texImage2D(GLES20.GL_TEXTURE_2D, 0, bitmap, 0)
        GLES30.glGenerateMipmap(GLES20.GL_TEXTURE_2D)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, 0)
        return ids[0]
    }
}

/**
 * صورة الكاميرا: بترفعها لكرت الشاشة، بتحوّلها لألوان عادية (textureId)، وبترسمها خلفية.
 * نفس الصورة اللي WallTracker عرف منها مكان الحيط، فالوجه ما بيسبق الحيط ولا بيتأخر عنه.
 */
internal class CameraPicture {
    var textureId = 0
        private set
    var width = 0
        private set
    var height = 0
        private set

    /** من إحداثيات الشاشة (-1..1، y لفوق) لمكان البكسل بصورة الكاميرا (0..1)، column-major. */
    val ndcToUv = FloatArray(9)

    /** ومن مكان البكسل (0..1) للشاشة: x = [0]u + [1]v + [2]، و y = [3]u + [4]v + [5]. */
    val uvToNdc = FloatArray(6)

    private var convert = 0
    private var show = 0
    private var luma = 0
    private var chroma = 0
    private var fbo = 0
    private var memory: ByteBuffer? = null

    /** الضو بس (بلا ألوان)، صف ورا صف بلا فراغات: للمتعرّف. */
    val gray: ByteBuffer? get() = memory
    private val corners = Gl.floats(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)

    fun create() {
        width = 0
        height = 0
        val vs = """
            #version 300 es
            layout(location = 0) in vec2 a_Pos;
            uniform mat3 u_Map;
            out vec2 v_Uv;
            void main() {
              gl_Position = vec4(a_Pos, 0.0, 1.0);
              v_Uv = (u_Map * vec3(a_Pos, 1.0)).xy;
            }
        """.trimIndent()
        convert = Gl.program(
            vs,
            """
            #version 300 es
            precision highp float;
            uniform sampler2D u_Y;
            uniform sampler2D u_C;
            in vec2 v_Uv;
            out vec4 o_Color;
            void main() {
              float y = texture(u_Y, v_Uv).r;
              vec2 c = texture(u_C, v_Uv).rg - 0.50196;
              o_Color = vec4(y + 1.402 * c.y, y - 0.344136 * c.x - 0.714136 * c.y, y + 1.772 * c.x, 1.0);
            }
            """.trimIndent(),
        )
        show = Gl.program(
            vs,
            """
            #version 300 es
            precision mediump float;
            uniform sampler2D u_Y;
            in vec2 v_Uv;
            out vec4 o_Color;
            void main() { o_Color = vec4(texture(u_Y, v_Uv).rgb, 1.0); }
            """.trimIndent(),
        )
        val ids = IntArray(3)
        GLES20.glGenTextures(3, ids, 0)
        luma = ids[0]
        chroma = ids[1]
        textureId = ids[2]
        GLES20.glGenFramebuffers(1, ids, 0)
        fbo = ids[0]
    }

    private fun storage(id: Int, format: Int, w: Int, h: Int) {
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, id)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(GLES20.GL_TEXTURE_2D, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        GLES30.glTexStorage2D(GLES20.GL_TEXTURE_2D, 1, format, w, h)
    }

    /** false: الصورة ما انفهمت، وبتضل القديمة. */
    fun upload(image: Image, viewW: Int, viewH: Int): Boolean {
        val w = image.width
        val h = image.height
        if (w != width || h != height) {
            if (width != 0) { // حجم جديد: التخزين ثابت، فبنعمل غيرهم
                val old = intArrayOf(luma, chroma, textureId)
                GLES20.glDeleteTextures(3, old, 0)
                GLES20.glGenTextures(3, old, 0)
                luma = old[0]
                chroma = old[1]
                textureId = old[2]
            }
            width = w
            height = h
            storage(luma, GLES30.GL_R8, w, h)
            storage(chroma, GLES30.GL_RG8, w / 2, h / 2)
            storage(textureId, GLES30.GL_RGBA8, w, h)
            GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo)
            GLES20.glFramebufferTexture2D(
                GLES20.GL_FRAMEBUFFER, GLES20.GL_COLOR_ATTACHMENT0, GLES20.GL_TEXTURE_2D, textureId, 0,
            )
            memory = ByteBuffer.allocateDirect(w * h + (w / 2) * (h / 2) * 2)
        }
        val m = memory ?: return false
        val y = image.planes[0]
        val u = image.planes[1]
        val v = image.planes[2]
        if (!WallTracker.pack(y.buffer, y.rowStride, u.buffer, v.buffer, u.pixelStride, u.rowStride, w, h, m)) return false

        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, luma)
        m.position(0)
        GLES20.glTexSubImage2D(GLES20.GL_TEXTURE_2D, 0, 0, 0, w, h, GLES30.GL_RED, GLES20.GL_UNSIGNED_BYTE, m)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE1)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, chroma)
        m.position(w * h)
        GLES20.glTexSubImage2D(GLES20.GL_TEXTURE_2D, 0, 0, 0, w / 2, h / 2, GLES30.GL_RG, GLES20.GL_UNSIGNED_BYTE, m)
        m.position(0)
        GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 4)

        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, fbo)
        GLES20.glViewport(0, 0, w, h)
        GLES20.glUseProgram(convert)
        GLES20.glUniform1i(GLES20.glGetUniformLocation(convert, "u_Y"), 0)
        GLES20.glUniform1i(GLES20.glGetUniformLocation(convert, "u_C"), 1)
        quad(convert, floatArrayOf(0.5f, 0f, 0f, 0f, 0.5f, 0f, 0.5f, 0.5f, 1f))
        GLES20.glBindFramebuffer(GLES20.GL_FRAMEBUFFER, 0)
        GLES20.glViewport(0, 0, viewW, viewH)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        return true
    }

    /** الصورة بتعبّي الشاشة، والزايد من الأطراف بينقص. turn: لفّة الصورة مع عقارب الساعة. */
    fun fit(turn: Int, viewW: Int, viewH: Int) {
        if (width == 0) return
        val side = turn % 180 != 0
        val w = (if (side) height else width).toFloat()
        val h = (if (side) width else height).toFloat()
        val s = maxOf(viewW / w, viewH / h)
        val sx = 2f * w * s / viewW
        val sy = -2f * h * s / viewH
        val r = when (turn) {
            90 -> floatArrayOf(0f, -1f, 1f, 0f)
            180 -> floatArrayOf(-1f, 0f, 0f, -1f)
            270 -> floatArrayOf(0f, 1f, -1f, 0f)
            else -> floatArrayOf(1f, 0f, 0f, 1f)
        }
        uvToNdc[0] = sx * r[0]
        uvToNdc[1] = sx * r[1]
        uvToNdc[2] = -0.5f * sx * (r[0] + r[1])
        uvToNdc[3] = sy * r[2]
        uvToNdc[4] = sy * r[3]
        uvToNdc[5] = -0.5f * sy * (r[2] + r[3])
        ndcToUv[0] = r[0] / sx
        ndcToUv[1] = r[1] / sx
        ndcToUv[2] = 0f
        ndcToUv[3] = r[2] / sy
        ndcToUv[4] = r[3] / sy
        ndcToUv[5] = 0f
        ndcToUv[6] = 0.5f
        ndcToUv[7] = 0.5f
        ndcToUv[8] = 1f
    }

    fun draw() {
        if (width == 0) return
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, textureId)
        GLES20.glUseProgram(show)
        GLES20.glUniform1i(GLES20.glGetUniformLocation(show, "u_Y"), 0)
        quad(show, ndcToUv)
    }

    private fun quad(program: Int, map: FloatArray) {
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)
        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glUniformMatrix3fv(GLES20.glGetUniformLocation(program, "u_Map"), 1, false, map, 0)
        GLES20.glVertexAttribPointer(0, 2, GLES20.GL_FLOAT, false, 0, corners)
        GLES20.glEnableVertexAttribArray(0)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(0)
        GLES20.glDepthMask(true)
    }
}

/**
 * بيرسم مربع عليه صورة (عين، تم، إيد) نايم على سطح الرسمة.
 * المربع بمستوى XZ (Y هو العمودي على الحيط)، نفس محاور الحيط:
 * X لليمين وZ لتحت الصورة.
 */
internal class QuadRenderer {
    private var program = 0
    private var aPos = 0
    private var aUv = 0
    private var uMvp = 0
    private var uAlpha = 0
    private var uFlip = 0
    private var uTex = 0
    private val positions = Gl.floats(
        -0.5f, 0f, -0.5f,
        -0.5f, 0f, 0.5f,
        0.5f, 0f, -0.5f,
        0.5f, 0f, 0.5f,
    )
    private val uvs = Gl.floats(
        0f, 0f,
        0f, 1f,
        1f, 0f,
        1f, 1f,
    )

    fun create() {
        program = Gl.program(
            """
            uniform mat4 u_Mvp;
            uniform float u_Flip;
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_Uv;
            void main() {
              gl_Position = u_Mvp * a_Position;
              v_Uv = vec2(mix(a_TexCoord.x, 1.0 - a_TexCoord.x, u_Flip), a_TexCoord.y);
            }
            """.trimIndent(),
            """
            precision mediump float;
            uniform sampler2D u_Tex;
            uniform float u_Alpha;
            varying vec2 v_Uv;
            void main() {
              gl_FragColor = texture2D(u_Tex, v_Uv) * u_Alpha;
            }
            """.trimIndent(),
        )
        aPos = GLES20.glGetAttribLocation(program, "a_Position")
        aUv = GLES20.glGetAttribLocation(program, "a_TexCoord")
        uMvp = GLES20.glGetUniformLocation(program, "u_Mvp")
        uAlpha = GLES20.glGetUniformLocation(program, "u_Alpha")
        uFlip = GLES20.glGetUniformLocation(program, "u_Flip")
        uTex = GLES20.glGetUniformLocation(program, "u_Tex")
    }

    fun begin() {
        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glEnable(GLES20.GL_BLEND)
        // صور أندرويد alpha فيها مضروبة مسبقاً (premultiplied)
        GLES20.glBlendFunc(GLES20.GL_ONE, GLES20.GL_ONE_MINUS_SRC_ALPHA)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glUniform1i(uTex, 0)
        GLES20.glVertexAttribPointer(aPos, 3, GLES20.GL_FLOAT, false, 0, positions)
        GLES20.glVertexAttribPointer(aUv, 2, GLES20.GL_FLOAT, false, 0, uvs)
        GLES20.glEnableVertexAttribArray(aPos)
        GLES20.glEnableVertexAttribArray(aUv)
    }

    fun draw(texture: Int, mvp: FloatArray, alpha: Float, flipX: Boolean) {
        GLES20.glBindTexture(GLES20.GL_TEXTURE_2D, texture)
        GLES20.glUniformMatrix4fv(uMvp, 1, false, mvp, 0)
        GLES20.glUniform1f(uAlpha, alpha)
        GLES20.glUniform1f(uFlip, if (flipX) 1f else 0f)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
    }

    fun end() {
        GLES20.glDisableVertexAttribArray(aPos)
        GLES20.glDisableVertexAttribArray(aUv)
        GLES20.glDisable(GLES20.GL_BLEND)
    }
}
