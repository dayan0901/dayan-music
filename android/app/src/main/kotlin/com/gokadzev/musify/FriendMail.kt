package com.gokadzev.musify

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.util.Base64
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.GeneralSecurityException
import java.util.concurrent.Executors
import java.util.zip.GZIPInputStream
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * Looks into the friends' mailboxes about every 15 minutes while the app is
 * closed, and shows a notification for a new message. Messages are opened on
 * the phone only. Confirming and storing them is left to the app.
 */
object FriendMail {
    private const val JOB = 7501
    private const val CHANNEL = "friend_messages"
    private const val MAX_BYTES = 600_000

    /** Set while the app is on the screen and gets its messages itself. */
    @Volatile
    var isAppVisible = false

    /** Never part of a backup, as the keys belong to this phone. */
    private fun file(context: Context) = File(context.noBackupFilesDir, "friend_mail.json")

    private fun read(context: Context): JSONObject? = try {
        JSONObject(file(context).readText())
    } catch (e: Exception) {
        null
    }

    private fun write(context: Context, mail: JSONObject) {
        val target = file(context)
        val draft = File(target.path + ".new")
        draft.writeText(mail.toString())
        draft.renameTo(target)
    }

    /** [mail] comes from the app: friends, their mailboxes and what was seen. */
    @Synchronized
    fun save(context: Context, mail: String?) {
        if (mail == null) {
            file(context).delete()
        } else {
            write(context, JSONObject(mail))
        }
        schedule(context)
    }

    fun schedule(context: Context) {
        val scheduler = context.getSystemService(JobScheduler::class.java) ?: return
        if (!file(context).exists()) {
            scheduler.cancel(JOB)
            return
        }
        if (scheduler.allPendingJobs.any { it.id == JOB }) return
        val job = JobInfo.Builder(JOB, ComponentName(context, FriendMailJob::class.java))
            .setPeriodic(15 * 60_000L)
            .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
            .setPersisted(true)
            .build()
        try {
            scheduler.schedule(job)
        } catch (e: IllegalArgumentException) {
            // Without the permission to start after a reboot; not ours.
        }
    }

    private fun load(address: String): String? {
        val connection = URL(address).openConnection() as HttpURLConnection
        return try {
            connection.connectTimeout = 12_000
            connection.readTimeout = 12_000
            connection.instanceFollowRedirects = false
            if (connection.responseCode != 200) return null
            connection.inputStream.use { input ->
                val output = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                while (true) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    output.write(buffer, 0, count)
                    if (output.size() > MAX_BYTES) break
                }
                output.toString("UTF-8")
            }
        } catch (e: java.io.IOException) {
            null
        } finally {
            connection.disconnect()
        }
    }

    private fun decode(text: String): ByteArray = Base64.decode(text, Base64.URL_SAFE)

    /** The content of a message, or null when it is not from this friend. */
    fun open(body: String, topic: String, key: ByteArray): JSONObject? = try {
        val sealed = decode(body)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(
            Cipher.DECRYPT_MODE,
            SecretKeySpec(key, "AES"),
            GCMParameterSpec(128, sealed, 0, 12),
        )
        cipher.updateAAD(topic.toByteArray())
        val packed = cipher.doFinal(sealed, 12, sealed.size - 12)
        val output = ByteArrayOutputStream()
        GZIPInputStream(ByteArrayInputStream(packed)).use { input ->
            val buffer = ByteArray(8192)
            while (output.size() < MAX_BYTES) {
                val count = input.read(buffer)
                if (count < 0) break
                output.write(buffer, 0, count)
            }
        }
        JSONObject(output.toString("UTF-8"))
    } catch (e: GeneralSecurityException) {
        null
    } catch (e: IllegalArgumentException) {
        null
    } catch (e: JSONException) {
        null
    } catch (e: java.io.IOException) {
        null
    }

    private val piece = Regex("^#([\\w-]{1,20})\\.(\\d{1,2})\\.(\\d{1,2})\\.")

    /** Puts long messages together. Returns pairs of mailbox and text. */
    private fun messagesIn(answer: String): List<Pair<String, String>> {
        val whole = mutableListOf<Pair<String, String>>()
        val pieces = mutableMapOf<String, Array<String?>>()
        for (line in answer.lineSequence()) {
            val event = try {
                JSONObject(line)
            } catch (e: JSONException) {
                continue
            }
            if (event.optString("event") != "message") continue
            val topic = event.optString("topic")
            val body = event.optString("message")
            val match = piece.find(body)
            if (match == null) {
                whole.add(topic to body)
                continue
            }
            val (id, index, count) = match.destructured
            if (count.toInt() !in 1..20 || index.toInt() >= count.toInt()) continue
            val parts = pieces.getOrPut("$topic/$id") { arrayOfNulls(count.toInt()) }
            if (index.toInt() < parts.size) parts[index.toInt()] = body.substring(match.value.length)
            if (parts.all { it != null }) whole.add(topic to parts.joinToString(""))
        }
        return whole
    }

    @Synchronized
    fun check(context: Context) {
        val mail = read(context) ?: return
        val friends = mail.optJSONArray("friends") ?: return
        val relays = mail.optJSONArray("relays") ?: return
        if (friends.length() == 0 || isAppVisible) return
        val now = System.currentTimeMillis() / 1000
        val since = maxOf(mail.optLong("since", now - 900) - 60, now - 12 * 3600)

        val byTopic = (0 until friends.length()).map(friends::getJSONObject)
            .associateBy { it.getString("topic") }
        val seen = LinkedHashSet<String>()
        mail.optJSONArray("seen")?.let { ids -> repeat(ids.length()) { seen.add(ids.getString(it)) } }

        val fresh = mutableMapOf<String, MutableList<JSONObject>>()
        var answered = 0
        for (index in 0 until relays.length()) {
            // Each message is on only two of them, so all are asked.
            val answer = load(
                "${relays.getString(index)}/${byTopic.keys.joinToString(",")}/json?poll=1&since=$since",
            ) ?: continue
            answered++
            for ((topic, body) in messagesIn(answer)) {
                val friend = byTopic[topic] ?: continue
                val message = open(body, topic, decode(friend.getString("key"))) ?: continue
                if (message.optString("from") != friend.getString("id")) continue
                val id = message.optString("id")
                val isMessage = message.optString("kind") in KINDS
                if (!isMessage || id.isEmpty() || !seen.add(id)) continue
                fresh.getOrPut(topic) { mutableListOf() }.add(message)
            }
        }
        if (answered == 0) return
        // The app may have been opened while this was on its way.
        if (isAppVisible) return
        for ((topic, messages) in fresh) show(context, mail, byTopic.getValue(topic), messages)
        mail.put("since", now)
        mail.put("seen", JSONArray(seen.toList().takeLast(400)))
        write(context, mail)
    }

    private val KINDS = setOf("text", "song", "playlist", "photo", "voice")

    private fun lineFor(message: JSONObject, texts: JSONObject): String {
        val text = message.optString("text").take(300)
        return when (message.optString("kind")) {
            "photo" -> "📷 " + texts.optString("photo", "Photo")
            "voice" -> "🎤 " + texts.optString("voice", "Voice message")
            "playlist" -> "🎶 $text"
            "song" -> "🎵 " +
                message.optJSONArray("songs")?.optJSONObject(0)?.optString("t").orEmpty().take(200)
            else -> text
        }.trim()
    }

    private fun show(context: Context, mail: JSONObject, friend: JSONObject, messages: List<JSONObject>) {
        val manager = context.getSystemService(NotificationManager::class.java)
        val texts = mail.optJSONObject("texts") ?: JSONObject()
        fun builder() = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL,
                    texts.optString("channel", "Messages from friends"),
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply { lockscreenVisibility = Notification.VISIBILITY_PRIVATE },
            )
            Notification.Builder(context, CHANNEL)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setDefaults(Notification.DEFAULT_ALL)
        }

        val id = friend.getString("id")
        val lines = friend.optJSONArray("lines") ?: JSONArray()
        messages.forEach { lines.put(lineFor(it, texts)) }
        friend.put("lines", lines)
        val shown = (maxOf(0, lines.length() - 5) until lines.length()).map(lines::getString)

        val open = PendingIntent.getActivity(
            context,
            id.hashCode(),
            Intent(Intent.ACTION_VIEW, Uri.parse("dayan://chat/${Uri.encode(id)}"))
                .setClass(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val name = friend.optString("name")
        val style = Notification.InboxStyle().also { style -> shown.forEach(style::addLine) }
        // Someone else who looks at the locked phone sees only that there is one.
        val hidden = builder()
            .setSmallIcon(R.drawable.ic_notification_dayan)
            .setContentTitle("Dayan")
            .setContentText(texts.optString("hidden", "New message"))
            .build()
        val notification = builder()
            .setSmallIcon(R.drawable.ic_notification_dayan)
            .setColor(0xFF1ED760.toInt())
            .setContentTitle(name)
            .setContentText(shown.lastOrNull().orEmpty())
            .setStyle(if (shown.size > 1) style else Notification.BigTextStyle().bigText(shown.lastOrNull()))
            .setNumber(lines.length())
            .setCategory(Notification.CATEGORY_MESSAGE)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(hidden)
            .setAutoCancel(true)
            .setContentIntent(open)
            .build()
        manager.notify("friend/$id", 1, notification)
    }

    /** The app is open and shows the messages itself. */
    fun clear(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.activeNotifications.filter { it.tag?.startsWith("friend/") == true }
            .forEach { manager.cancel(it.tag, it.id) }
    }
}

class FriendMailJob : JobService() {
    override fun onStartJob(params: JobParameters): Boolean {
        worker.execute {
            try {
                FriendMail.check(applicationContext)
            } catch (e: Exception) {
                android.util.Log.w("Dayan", "Friend mail failed", e)
            }
            jobFinished(params, false)
        }
        return true
    }

    override fun onStopJob(params: JobParameters) = false

    private companion object {
        val worker = Executors.newSingleThreadExecutor()
    }
}
