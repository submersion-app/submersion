package app.submersion

import android.app.KeyguardManager
import android.app.PendingIntent
import android.app.appfunctions.AppFunctionException
import android.app.appfunctions.AppFunctionService
import android.app.appfunctions.ExecuteAppFunctionRequest
import android.app.appfunctions.ExecuteAppFunctionResponse
import android.app.appsearch.GenericDocument
import android.content.Intent
import android.content.pm.SigningInfo
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.OutcomeReceiver
import androidx.annotation.RequiresApi

/**
 * What an Android assistant can do in Submersion (issue #5935). The functions
 * are described to it in assets/voice_app_functions.xml.
 *
 * The manifest enables the service from Android 16 on, where its base class
 * first exists.
 */
@RequiresApi(36)
class VoiceAppFunctionService : AppFunctionService() {
    override fun onExecuteFunction(
        request: ExecuteAppFunctionRequest,
        callingPackage: String,
        callingPackageSigningInfo: SigningInfo,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<ExecuteAppFunctionResponse, AppFunctionException>,
    ) {
        when (val function = request.functionIdentifier) {
            "showLastDive" -> callback.onResult(showLastDive())
            "lastDive" -> answer("last_dive", cancellationSignal, callback)
            "divesThisYear" -> answer("dives_this_year", cancellationSignal, callback)
            else -> callback.onError(
                AppFunctionException(
                    AppFunctionException.ERROR_FUNCTION_NOT_FOUND,
                    "Submersion has no function $function",
                ),
            )
        }
    }

    private fun answer(
        question: String,
        cancellationSignal: CancellationSignal,
        callback: OutcomeReceiver<ExecuteAppFunctionResponse, AppFunctionException>,
    ) {
        // Dart then declines in the phone's language and reads nothing.
        val locked = getSystemService(KeyguardManager::class.java).isDeviceLocked
        val cancel = VoiceActionRunner.shared(this)
            .ask(if (locked) "device_locked" else question) { text ->
                if (text == null) {
                    callback.onError(
                        AppFunctionException(
                            AppFunctionException.ERROR_APP_UNKNOWN_ERROR,
                            "Submersion did not answer",
                        ),
                    )
                } else {
                    val result = GenericDocument.Builder<GenericDocument.Builder<*>>("", "", "")
                        .setPropertyString(ExecuteAppFunctionResponse.PROPERTY_RETURN_VALUE, text)
                        .build()
                    callback.onResult(ExecuteAppFunctionResponse(result))
                }
            }
        // Arrives on a binder thread.
        cancellationSignal.setOnCancelListener { mainExecutor.execute(cancel) }
    }

    /** Hands the assistant what opens the app on the last dive. */
    private fun showLastDive(): ExecuteAppFunctionResponse {
        val open = Intent(Intent.ACTION_VIEW, Uri.parse("submersion://last-dive"))
            .setClass(this, MainActivity::class.java)
        val extras = Bundle()
        extras.putParcelable(
            ExecuteAppFunctionResponse.PROPERTY_RETURN_VALUE,
            PendingIntent.getActivity(this, 0, open, PendingIntent.FLAG_IMMUTABLE),
        )
        val empty = GenericDocument.Builder<GenericDocument.Builder<*>>("", "", "").build()
        return ExecuteAppFunctionResponse(empty, extras)
    }
}
