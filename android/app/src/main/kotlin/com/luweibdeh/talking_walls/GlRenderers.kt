package com.luweibdeh.talking_walls

import android.graphics.Bitmap
import android.opengl.GLES11Ext
import android.opengl.GLES20
import android.opengl.GLES30
import android.opengl.GLUtils
import com.google.ar.core.Coordinates2d
import com.google.ar.core.Frame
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

/** بيرسم صورة الكاميرا كخلفية (نفس طريقة أمثلة ARCore الرسمية). */
internal class BackgroundRenderer {
    var textureId = -1
        private set
    private var program = 0
    private var aPos = 0
    private var aUv = 0
    private val ndcQuad = Gl.floats(-1f, -1f, 1f, -1f, -1f, 1f, 1f, 1f)
    private val uvQuad = Gl.floats(0f, 0f, 0f, 0f, 0f, 0f, 0f, 0f)

    fun create() {
        val ids = IntArray(1)
        GLES20.glGenTextures(1, ids, 0)
        textureId = ids[0]
        val target = GLES11Ext.GL_TEXTURE_EXTERNAL_OES
        GLES20.glBindTexture(target, textureId)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_S, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_WRAP_T, GLES20.GL_CLAMP_TO_EDGE)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MIN_FILTER, GLES20.GL_LINEAR)
        GLES20.glTexParameteri(target, GLES20.GL_TEXTURE_MAG_FILTER, GLES20.GL_LINEAR)
        program = Gl.program(
            """
            attribute vec4 a_Position;
            attribute vec2 a_TexCoord;
            varying vec2 v_TexCoord;
            void main() {
              gl_Position = a_Position;
              v_TexCoord = a_TexCoord;
            }
            """.trimIndent(),
            """
            #extension GL_OES_EGL_image_external : require
            precision mediump float;
            varying vec2 v_TexCoord;
            uniform samplerExternalOES sTexture;
            void main() {
              gl_FragColor = texture2D(sTexture, v_TexCoord);
            }
            """.trimIndent(),
        )
        aPos = GLES20.glGetAttribLocation(program, "a_Position")
        aUv = GLES20.glGetAttribLocation(program, "a_TexCoord")
    }

    fun draw(frame: Frame) {
        if (frame.hasDisplayGeometryChanged()) {
            ndcQuad.position(0)
            uvQuad.position(0)
            frame.transformCoordinates2d(
                Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, ndcQuad,
                Coordinates2d.TEXTURE_NORMALIZED, uvQuad,
            )
            ndcQuad.position(0)
            uvQuad.position(0)
        }
        if (frame.timestamp == 0L) return

        GLES20.glDisable(GLES20.GL_DEPTH_TEST)
        GLES20.glDepthMask(false)
        GLES20.glDisable(GLES20.GL_BLEND)
        GLES20.glUseProgram(program)
        GLES20.glActiveTexture(GLES20.GL_TEXTURE0)
        GLES20.glBindTexture(GLES11Ext.GL_TEXTURE_EXTERNAL_OES, textureId)
        GLES20.glVertexAttribPointer(aPos, 2, GLES20.GL_FLOAT, false, 0, ndcQuad)
        GLES20.glVertexAttribPointer(aUv, 2, GLES20.GL_FLOAT, false, 0, uvQuad)
        GLES20.glEnableVertexAttribArray(aPos)
        GLES20.glEnableVertexAttribArray(aUv)
        GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, 0, 4)
        GLES20.glDisableVertexAttribArray(aPos)
        GLES20.glDisableVertexAttribArray(aUv)
        GLES20.glDepthMask(true)
    }
}

/**
 * بيرسم مربع عليه صورة (عين، تم، إيد) نايم على سطح الرسمة.
 * المربع بمستوى XZ (Y هو العمودي على الحيط)، وهاد نفس اتجاه صورة ARCore:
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

/** تحويل من إحداثيات الشاشة (NDC) لإحداثيات صورة الكاميرا، بيتحدّث كل فريم. */
internal class CameraMapping {
    private val ndcPts = Gl.floats(0f, 0f, 1f, 0f, 0f, 1f)
    private val uvPts = Gl.floats(0f, 0f, 0f, 0f, 0f, 0f)
    val ndcToUv = FloatArray(9)

    /** لازم ينعمل كل فريم قبل الرسم: الشاشة ممكن تلف أو تتغير. */
    fun update(frame: Frame) {
        ndcPts.position(0)
        uvPts.position(0)
        frame.transformCoordinates2d(
            Coordinates2d.OPENGL_NORMALIZED_DEVICE_COORDINATES, ndcPts,
            Coordinates2d.TEXTURE_NORMALIZED, uvPts,
        )
        val u0 = uvPts.get(0)
        val v0 = uvPts.get(1)
        // الأعمدة (column-major): uv = A * ndc + b
        ndcToUv[0] = uvPts.get(2) - u0
        ndcToUv[1] = uvPts.get(3) - v0
        ndcToUv[2] = 0f
        ndcToUv[3] = uvPts.get(4) - u0
        ndcToUv[4] = uvPts.get(5) - v0
        ndcToUv[5] = 0f
        ndcToUv[6] = u0
        ndcToUv[7] = v0
        ndcToUv[8] = 1f
    }
}
