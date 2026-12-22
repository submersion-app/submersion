package app.submersion

import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler

/**
 * Free space on a volume, for the offline copies keeper (issue #5443).
 *
 * Methods (channel: app.submersion/device_storage):
 *   - space({path}): {free: Long, total: Long} from StatFs
 *
 * excludeFromBackup is not handled: the kept copies directory is excluded in
 * data_extraction_rules.xml and backup_rules.xml, and Dart skips the call.
 */
class DeviceStorageHandler(
    private val channel: MethodChannel,
) : MethodCallHandler {

    companion object {
        const val CHANNEL = "app.submersion/device_storage"
    }

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "space" -> {
                val path = call.argument<String>("path")
                if (path == null) {
                    result.error("args", "path is required", null)
                    return
                }
                try {
                    val stat = StatFs(path)
                    result.success(
                        mapOf("free" to stat.availableBytes, "total" to stat.totalBytes)
                    )
                } catch (e: IllegalArgumentException) {
                    result.error("io", e.message, null)
                }
            }
            else -> result.notImplemented()
        }
    }
}
