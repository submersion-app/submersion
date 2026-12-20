package app.submersion

import android.content.Intent
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Bundle
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Tells Dart that a dive computer download cable was plugged in and opened
 * the app (issue #5689).
 *
 * The manifest lists the cables (res/xml/dive_cable_filter.xml) under
 * USB_DEVICE_ATTACHED, so Android offers to open Submersion when one is
 * attached. Accepting that offer also grants the app USB permission for the
 * device, so the download that follows asks for nothing more.
 *
 * The latest cable waits here until Dart says it opened its screen
 * (`cableOpened`): one that launched the app, one pushed as `cableAttached`
 * before Dart listened (during startup), and one Dart held while setup ran
 * and lost to a restart of the app root are all still handed over by
 * `pendingCable` when Dart listens again. One still waiting when Android
 * rebuilds the activity is carried over in its saved state ([saveState]).
 */
class DiveCableAttachHandler(
    private val channel: MethodChannel,
    launchIntent: Intent?,
    savedCable: Bundle? = null,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "app.submersion/dive_cable_attach"
    }

    private var nextAttachId = 1
    private var pendingCable: Map<String, Any?>? =
        cableFrom(launchIntent) ?: cableFromSaved(savedCable)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pendingCable" -> result.success(pendingCable)
            "cableOpened" -> {
                // Only the cable Dart opened: a later attach still waits.
                val attachId = call.argument<Int>("attachId")
                if (attachId != null && pendingCable?.get("attachId") == attachId) {
                    pendingCable = null
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /** An intent that reached the running activity (launchMode singleTask). */
    fun onNewIntent(intent: Intent) {
        val cable = cableFrom(intent) ?: return
        pendingCable = cable
        channel.invokeMethod("cableAttached", cable)
    }

    /** The cable not yet opened, for the activity's saved state; null if none. */
    fun saveState(): Bundle? {
        val cable = pendingCable ?: return null
        return Bundle().apply {
            putInt("vendorId", cable["vendorId"] as Int)
            putInt("productId", cable["productId"] as Int)
            putString("productName", cable["productName"] as String?)
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    private fun cableFromSaved(saved: Bundle?): Map<String, Any?>? {
        if (saved == null || !saved.containsKey("vendorId")) return null
        return mapOf(
            "attachId" to nextAttachId++,
            "vendorId" to saved.getInt("vendorId"),
            "productId" to saved.getInt("productId"),
            "productName" to saved.getString("productName"),
        )
    }

    private fun cableFrom(intent: Intent?): Map<String, Any?>? {
        if (intent?.action != UsbManager.ACTION_USB_DEVICE_ATTACHED) return null
        // Reopened from Recents, the activity gets the intent that first
        // started it again: that cable was handled back then. (A restored
        // activity gets no launch intent at all; see MainActivity.)
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) {
            return null
        }
        val device: UsbDevice? =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
            }
        device ?: return null
        return mapOf(
            "attachId" to nextAttachId++,
            "vendorId" to device.vendorId,
            "productId" to device.productId,
            "productName" to device.productName,
        )
    }
}
