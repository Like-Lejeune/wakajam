package cm.wakajam.passerelle

import android.content.Context
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/** Réglages (adresse du serveur, jeton) et journal des derniers bips, gardés sur le téléphone. */
class Settings(context: Context) {
    private val prefs = context.getSharedPreferences("passerelle", Context.MODE_PRIVATE)

    var serverUrl: String
        get() = prefs.getString("server_url", "") ?: ""
        set(v) = prefs.edit().putString("server_url", v.trim().trimEnd('/')).apply()

    var token: String
        get() = prefs.getString("token", "") ?: ""
        set(v) = prefs.edit().putString("token", v.trim()).apply()

    val configured: Boolean get() = serverUrl.startsWith("http") && token.isNotEmpty()

    fun log(message: String) {
        val time = SimpleDateFormat("dd/MM HH:mm:ss", Locale.FRANCE).format(Date())
        val lines = (listOf("$time  $message") + journal()).take(MAX_LINES)
        prefs.edit().putString("journal", lines.joinToString("\n")).apply()
    }

    fun journal(): List<String> =
        (prefs.getString("journal", "") ?: "").split("\n").filter { it.isNotBlank() }

    companion object {
        private const val MAX_LINES = 30

        /** Masque le milieu du numéro dans le journal affiché. */
        fun mask(phone: String): String =
            if (phone.length > 6) phone.take(4) + "•••" + phone.takeLast(2) else phone
    }
}
