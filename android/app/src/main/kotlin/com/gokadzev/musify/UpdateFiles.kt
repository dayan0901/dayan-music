package com.gokadzev.musify

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import androidx.core.content.FileProvider
import java.io.File

/** Lets Android's installer read a downloaded version of this app, and nothing else. */
class UpdateFiles : FileProvider() {
    companion object {
        /** Opens the installer, which shows the app and asks the user. */
        fun install(context: Context, path: String): Boolean {
            val file = File(path)
            if (!file.exists()) return false
            val uri = getUriForFile(context, "${context.packageName}.updates", file)
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            return try {
                context.startActivity(intent)
                true
            } catch (e: ActivityNotFoundException) {
                false
            }
        }
    }
}
