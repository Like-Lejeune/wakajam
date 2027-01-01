package cm.wakajam.passerelle

import android.content.Context
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.TimeUnit

/** Envoie un appel reçu au serveur ; réessaie tout seul si le réseau manque. */
class SendCallWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result = withContext(Dispatchers.IO) {
        val settings = Settings(applicationContext)
        val caller = inputData.getString(KEY_CALLER) ?: return@withContext Result.failure()
        val receivedAt = inputData.getString(KEY_AT)
        if (!settings.configured) {
            settings.log("Pas configurée : bip non transmis")
            return@withContext Result.failure()
        }
        // Au-delà de la durée de validité d'une vérification, inutile d'insister
        if (runAttemptCount > 8) return@withContext Result.failure()
        try {
            val (code, body) = post(settings, JSONObject().put("caller", caller).put("received_at", receivedAt))
            when {
                code in 200..299 -> {
                    val n = runCatching { JSONObject(body).optInt("confirmed") }.getOrDefault(0)
                    settings.log(if (n > 0) "Vérifié : ${Settings.mask(caller)}" else "Aucune vérification en attente pour ${Settings.mask(caller)}")
                    Result.success()
                }
                code == 401 -> { settings.log("Jeton refusé par le serveur"); Result.failure() }
                else -> { settings.log("Serveur : erreur $code, nouvel essai"); Result.retry() }
            }
        } catch (e: Exception) {
            settings.log("Réseau indisponible, nouvel essai")
            Result.retry()
        }
    }

    companion object {
        private const val KEY_CALLER = "caller"
        private const val KEY_AT = "received_at"

        fun enqueue(context: Context, caller: String) {
            val iso = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.US).apply { timeZone = TimeZone.getTimeZone("UTC") }
            val request = OneTimeWorkRequestBuilder<SendCallWorker>()
                .setInputData(workDataOf(KEY_CALLER to caller, KEY_AT to iso.format(Date())))
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.LINEAR, 10, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueue(request)
        }

        fun post(settings: Settings, json: JSONObject): Pair<Int, String> {
            val conn = URL("${settings.serverUrl}/passerelle/appels").openConnection() as HttpURLConnection
            return try {
                conn.requestMethod = "POST"
                conn.connectTimeout = 10_000
                conn.readTimeout = 10_000
                conn.doOutput = true
                conn.setRequestProperty("Content-Type", "application/json")
                conn.setRequestProperty("X-Passerelle-Token", settings.token)
                conn.outputStream.use { it.write(json.toString().toByteArray()) }
                val code = conn.responseCode
                val stream = if (code < 400) conn.inputStream else conn.errorStream
                code to (stream?.bufferedReader()?.use { it.readText() } ?: "")
            } finally {
                conn.disconnect()
            }
        }
    }
}
