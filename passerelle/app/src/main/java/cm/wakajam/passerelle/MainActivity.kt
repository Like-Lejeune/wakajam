package cm.wakajam.passerelle

import android.app.Activity
import android.app.role.RoleManager
import android.graphics.Typeface
import android.os.Bundle
import android.text.InputType
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.EditText
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import org.json.JSONObject
import kotlin.concurrent.thread

/** Réglages de la passerelle : serveur, jeton, rôle de filtrage des appels, test, journal. */
class MainActivity : Activity() {
    private lateinit var settings: Settings
    private lateinit var status: TextView
    private lateinit var journal: TextView

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        settings = Settings(this)
        val pad = (16 * resources.displayMetrics.density).toInt()
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL; setPadding(pad, pad, pad, pad) }

        fun label(text: String) = TextView(this).apply { this.text = text; setPadding(0, pad, 0, pad / 4) }

        root.addView(TextView(this).apply {
            text = "WakaJam passerelle"
            textSize = 22f
            setTypeface(typeface, Typeface.BOLD)
        })
        root.addView(TextView(this).apply {
            text = "Ce téléphone porte la puce du numéro à biper. Chaque appel reçu est rejeté (gratuit pour " +
                "l'appelant) et son numéro est transmis au serveur pour confirmer la vérification."
        })
        root.addView(label("Adresse du serveur"))
        val url = EditText(this).apply {
            setText(settings.serverUrl)
            hint = "https://api.wakajam.psikalab.space"
            inputType = InputType.TYPE_TEXT_VARIATION_URI
        }
        root.addView(url, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))
        root.addView(label("Jeton de la passerelle (BIP_GATEWAY_TOKEN du serveur)"))
        val token = EditText(this).apply {
            setText(settings.token)
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_VARIATION_PASSWORD
        }
        root.addView(token, LinearLayout.LayoutParams(MATCH_PARENT, WRAP_CONTENT))

        root.addView(Button(this).apply {
            text = "Enregistrer et tester la connexion"
            setOnClickListener {
                settings.serverUrl = url.text.toString()
                settings.token = token.text.toString()
                testConnection()
            }
        })
        root.addView(Button(this).apply {
            text = "Activer le filtrage des appels"
            setOnClickListener { requestRole() }
        })
        status = TextView(this).apply { setPadding(0, pad, 0, 0) }
        root.addView(status)
        root.addView(label("Derniers événements"))
        journal = TextView(this).apply { typeface = Typeface.MONOSPACE; textSize = 12f }
        root.addView(journal)

        setContentView(ScrollView(this).apply { addView(root) })
    }

    override fun onResume() {
        super.onResume()
        refresh()
    }

    private fun roleHeld(): Boolean =
        getSystemService(RoleManager::class.java).isRoleHeld(RoleManager.ROLE_CALL_SCREENING)

    private fun requestRole() {
        val rm = getSystemService(RoleManager::class.java)
        if (!rm.isRoleAvailable(RoleManager.ROLE_CALL_SCREENING)) {
            status.text = "Ce téléphone ne permet pas le filtrage des appels."
            return
        }
        @Suppress("DEPRECATION")
        startActivityForResult(rm.createRequestRoleIntent(RoleManager.ROLE_CALL_SCREENING), REQUEST_ROLE)
    }

    @Deprecated("Activity sans AndroidX")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        refresh()
    }

    private fun testConnection() {
        if (!settings.configured) {
            status.text = "Indiquez l'adresse du serveur (http… ou https…) et le jeton."
            return
        }
        status.text = "Test en cours…"
        thread {
            val result = try {
                // Un numéro sans vérification en attente : le serveur répond sans rien confirmer
                val (code, _) = SendCallWorker.post(settings, JSONObject().put("caller", "000000"))
                when (code) {
                    in 200..299 -> "Connexion au serveur : OK"
                    401 -> "Le serveur refuse ce jeton"
                    503 -> "Le serveur n'a pas de jeton de passerelle configuré"
                    else -> "Le serveur répond avec l'erreur $code"
                }
            } catch (e: Exception) {
                "Serveur injoignable : ${e.javaClass.simpleName}"
            }
            settings.log(result)
            runOnUiThread { refresh(result) }
        }
    }

    private fun refresh(extra: String? = null) {
        val parts = mutableListOf<String>()
        parts += if (roleHeld()) "✔ Filtrage des appels actif" else "✘ Filtrage des appels inactif : touchez « Activer »"
        parts += if (settings.configured) "✔ Serveur configuré" else "✘ Serveur à configurer"
        if (extra != null) parts += extra
        status.text = parts.joinToString("\n")
        journal.text = settings.journal().joinToString("\n").ifEmpty { "Aucun événement pour l'instant." }
    }

    companion object {
        private const val REQUEST_ROLE = 1
    }
}
