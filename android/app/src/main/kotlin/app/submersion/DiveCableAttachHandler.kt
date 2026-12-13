package app.submersion

import android.content.Intent
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Build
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
 * A cable that launched the app waits here until Dart asks for it with
 * `takeLaunchCable`; one attached while the app runs arrives through
 * [onNewIntent] and is pushed as `cableAttached`.
 */
class DiveCableAttachHandler(
    private val channel: MethodChannel,
    launchIntent: Intent?,
) : MethodChannel.MethodCallHandler {

    companion object {
        const val CHANNEL = "app.submersion/dive_cable_attach"
    }

    private var launchCable: Map<String, Any?>? = cableFrom(launchIntent)

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "takeLaunchCable" -> {
                // Once: a later engine or a second listener must not open
                // the import screen again for the same attach.
                val cable = launchCable
                launchCable = null
                result.success(cable)
            }
            else -> result.notImplemented()
        }
    }

    /** An intent that reached the running activity (launchMode singleTask). */
    fun onNewIntent(intent: Intent) {
        val cable = cableFrom(intent) ?: return
        channel.invokeMethod("cableAttached", cable)
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
    }

    private fun cableFrom(intent: Intent?): Map<String, Any?>? {
        if (intent?.action != UsbManager.ACTION_USB_DEVICE_ATTACHED) return null
        // Reopened from Recents, the activity gets the intent that first
        // started it again: that cable was handled back then.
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
            "vendorId" to device.vendorId,
            "productId" to device.productId,
            "productName" to device.productName,
        )
    }
}
