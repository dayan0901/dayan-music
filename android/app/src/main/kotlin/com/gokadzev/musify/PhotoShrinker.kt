package com.gokadzev.musify

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import kotlin.math.max

/**
 * Makes photos small enough to send. The new picture has none of the hidden
 * details of the original, such as the place where it was taken.
 */
object PhotoShrinker {
    fun shrink(bytes: ByteArray, maxSide: Int): Map<String, Any>? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, bounds)
        val longest = max(bounds.outWidth, bounds.outHeight)
        if (longest <= 0) return null

        var sample = 1
        while (longest / (sample * 2) >= maxSide) sample *= 2
        val picture = BitmapFactory.decodeByteArray(
            bytes, 0, bytes.size,
            BitmapFactory.Options().apply { inSampleSize = sample },
        ) ?: return null

        val matrix = Matrix()
        val scale = maxSide.toFloat() / max(picture.width, picture.height)
        if (scale < 1) matrix.postScale(scale, scale)
        matrix.postRotate(rotationOf(bytes))
        val result = Bitmap.createBitmap(
            picture, 0, 0, picture.width, picture.height, matrix, true,
        )

        val output = ByteArrayOutputStream()
        result.compress(Bitmap.CompressFormat.JPEG, 80, output)
        val answer = mapOf(
            "bytes" to output.toByteArray(),
            "width" to result.width,
            "height" to result.height,
        )
        if (result != picture) result.recycle()
        picture.recycle()
        return answer
    }

    private fun rotationOf(bytes: ByteArray): Float = try {
        when (
            ExifInterface(ByteArrayInputStream(bytes))
                .getAttributeInt(ExifInterface.TAG_ORIENTATION, 0)
        ) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
    } catch (e: Exception) {
        0f
    }
}
