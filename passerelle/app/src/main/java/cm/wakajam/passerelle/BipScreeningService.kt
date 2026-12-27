package cm.wakajam.passerelle

import android.telecom.Call
import android.telecom.CallScreeningService

/**
 * Chaque appel entrant est rejeté aussitôt (l'appelant ne paie rien) et son numéro est
 * transmis au serveur WakaJam, qui confirme la vérification en attente pour ce numéro.
 */
class BipScreeningService : CallScreeningService() {

    override fun onScreenCall(callDetails: Call.Details) {
        if (callDetails.callDirection != Call.Details.DIRECTION_INCOMING) {
            respondToCall(callDetails, CallResponse.Builder().build())
            return
        }
        respondToCall(
            callDetails,
            CallResponse.Builder()
                .setDisallowCall(true)
                .setRejectCall(true)
                .setSkipNotification(true)
                .setSkipCallLog(false)
                .build(),
        )
        val caller = callDetails.handle?.schemeSpecificPart.orEmpty()
        val settings = Settings(this)
        if (caller.isBlank()) {
            settings.log("Appel en numéro masqué : ignoré")
            return
        }
        settings.log("Bip de ${Settings.mask(caller)}")
        SendCallWorker.enqueue(this, caller)
    }
}
