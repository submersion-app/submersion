package app.submersion

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.storage.StorageManager
import android.provider.DocumentsContract
import androidx.documentfile.provider.DocumentFile
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import java.io.FileNotFoundException

/**
 * Handles persistable URI permission management for the Media Source
 * Extension feature.
 *
 * Methods (channel: com.submersion.app/local_media):
 *   - takePersistableUri(uri: String): String
 *       Calls ContentResolver.takePersistableUriPermission with read flag
 *       and returns the URI string itself (which Dart-side stores as
 *       MediaItem.bookmarkRef).
 *   - resolveBookmark(bookmarkRef: String): String?
 *       Returns the URI as a string if the resource still exists, null if
 *       the underlying file is gone.
 *   - releaseBookmark(bookmarkRef: String): Unit
 *       Calls ContentResolver.releasePersistableUriPermission.
 *   - listPersistedUris(): List<String>
 *       Returns all persisted URI permissions for the Settings UI's URI
 *       budget display (Android caps at 128 per app).
 *   - readUriBytes(uri: String): ByteArray
 *       Reads a content URI. Fails with PERMISSION_DENIED when the read
 *       grant is gone, NOT_FOUND when the provider has no such file (its
 *       details' deviceStorage says whether to believe that), and
 *       READ_FAILED for anything else.
 *   - checkUri(uri: String): Unit
 *       Opens and closes a content URI without reading it. Fails as
 *       readUriBytes does.
 */
class LocalMediaHandler(
    private val context: Context,
    private val channel: MethodChannel,
) : MethodCallHandler {

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "takePersistableUri" -> takePersistableUri(call, result)
            "resolveBookmark" -> resolveBookmark(call, result)
            "releaseBookmark" -> releaseBookmark(call, result)
            "listPersistedUris" -> listPersistedUris(result)
            "readUriBytes" -> readUriBytes(call, result)
            "checkUri" -> checkUri(call, result)
            else -> result.notImplemented()
        }
    }

    private fun takePersistableUri(call: MethodCall, result: MethodChannel.Result) {
        val uriStr = call.argument<String>("uri")
            ?: return result.error("INVALID_ARGS", "uri required", null)
        val uri = Uri.parse(uriStr)
        try {
            val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION
            context.contentResolver.takePersistableUriPermission(uri, flags)
            result.success(uriStr)
        } catch (e: SecurityException) {
            result.error("PERMISSION_DENIED", e.localizedMessage, null)
        }
    }

    private fun resolveBookmark(call: MethodCall, result: MethodChannel.Result) {
        val ref = call.argument<String>("bookmarkRef")
            ?: return result.error("INVALID_ARGS", "bookmarkRef required", null)
        val uri = Uri.parse(ref)
        // DocumentFile.fromSingleUri / .exists() can throw SecurityException
        // (permission revoked) or IllegalArgumentException (malformed URI);
        // both mean "file is gone from this device's perspective", which the
        // Dart side already handles via the `null` result.
        val exists = try {
            val df = DocumentFile.fromSingleUri(context, uri)
            df != null && df.exists()
        } catch (_: SecurityException) {
            false
        } catch (_: IllegalArgumentException) {
            false
        }
        result.success(if (exists) uri.toString() else null)
    }

    private fun releaseBookmark(call: MethodCall, result: MethodChannel.Result) {
        val ref = call.argument<String>("bookmarkRef")
            ?: return result.error("INVALID_ARGS", "bookmarkRef required", null)
        val uri = Uri.parse(ref)
        try {
            val flags = Intent.FLAG_GRANT_READ_URI_PERMISSION
            context.contentResolver.releasePersistableUriPermission(uri, flags)
        } catch (_: SecurityException) {
            // Already released -- harmless.
        }
        result.success(null)
    }

    private fun listPersistedUris(result: MethodChannel.Result) {
        val uris = context.contentResolver.persistedUriPermissions
            .map { it.uri.toString() }
        result.success(uris)
    }

    private fun readUriBytes(call: MethodCall, result: MethodChannel.Result) {
        val uriStr = call.argument<String>("uri")
            ?: return result.error("INVALID_ARGS", "uri required", null)
        try {
            val uri = Uri.parse(uriStr)
            val stream = context.contentResolver.openInputStream(uri)
                ?: return result.error("READ_FAILED", "openInputStream returned null", null)
            val bytes = stream.use { it.readBytes() }
            result.success(bytes)
        } catch (e: Exception) {
            reportFailure(Uri.parse(uriStr), e, result)
        }
    }

    /**
     * Whether a content URI is there and may be read, without reading it
     * (issue #5589). A provider that may not be local is not asked: opening a
     * cloud document downloads it.
     */
    private fun checkUri(call: MethodCall, result: MethodChannel.Result) {
        val uriStr = call.argument<String>("uri")
            ?: return result.error("INVALID_ARGS", "uri required", null)
        val uri = Uri.parse(uriStr)
        if (!isLocalProvider(uri.authority)) {
            return result.error("READ_FAILED", "Only a read can check this provider", null)
        }
        try {
            val file = context.contentResolver.openFileDescriptor(uri, "r")
                ?: return result.error("READ_FAILED", "openFileDescriptor returned null", null)
            file.close()
            result.success(null)
        } catch (e: Exception) {
            reportFailure(uri, e, result)
        }
    }

    private fun reportFailure(uri: Uri, e: Exception, result: MethodChannel.Result) {
        when {
            e is SecurityException ->
                result.error("PERMISSION_DENIED", e.localizedMessage, null)
            isNoSuchFile(e) ->
                result.error(
                    "NOT_FOUND",
                    e.localizedMessage,
                    mapOf("deviceStorage" to isOnDevice(uri)),
                )
            else -> result.error("READ_FAILED", e.localizedMessage, null)
        }
    }

    private fun isOnDevice(uri: Uri): Boolean {
        val documentId = if (DocumentsContract.isDocumentUri(context, uri)) {
            DocumentsContract.getDocumentId(uri)
        } else {
            null
        }
        return isDeviceStorage(uri.authority, documentId, isCardOut())
    }

    /** Whether a memory card or USB drive may be out: see [mayCardBeOut]. */
    private fun isCardOut(): Boolean {
        val storage = context.getSystemService(StorageManager::class.java)
        val volumes =
            if (storage != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                storage.recentStorageVolumes
            } else {
                emptyList()
            }
        return mayCardBeOut(
            Build.VERSION.SDK_INT,
            volumes.filter { it.isRemovable }.map { it.state },
        )
    }

    companion object {
        const val CHANNEL = "com.submersion.app/local_media"
    }
}

private const val STORAGE_PROVIDER = "com.android.externalstorage.documents"

/** The media library and the providers that serve its files. */
private val MEDIA_PROVIDERS = setOf(
    "media",
    "com.android.providers.media.documents",
    "com.android.providers.downloads.documents",
)

/**
 * Whether a memory card or USB drive may be out of the device, given the
 * [cardStates] of those it has now or had lately. Android remembers one for
 * about a week. Before Android 11 it does not list one that was taken out at
 * all, so there it always may be.
 */
internal fun mayCardBeOut(sdk: Int, cardStates: List<String>): Boolean =
    sdk < Build.VERSION_CODES.R ||
        cardStates.any {
            it != Environment.MEDIA_MOUNTED && it != Environment.MEDIA_MOUNTED_READ_ONLY
        }

/** Whether a provider reads files on this device, so that opening one is cheap. */
internal fun isLocalProvider(authority: String?): Boolean =
    authority == STORAGE_PROVIDER || authority in MEDIA_PROVIDERS

/**
 * Whether a provider's "no such file" means the file is gone: one that serves
 * the device's own storage. A cloud provider that is offline and a memory card
 * that has been taken out say the same of files that still exist.
 *
 * The media library hides the files of a card that is out, and its links do
 * not say which volume they are on, so it is not believed while [cardIsOut].
 * The storage provider's do: "primary:", or "home:" for the Documents folder
 * on it.
 */
internal fun isDeviceStorage(
    authority: String?,
    documentId: String?,
    cardIsOut: Boolean,
): Boolean =
    when (authority) {
        in MEDIA_PROVIDERS -> !cardIsOut
        STORAGE_PROVIDER ->
            documentId?.startsWith("primary:") == true ||
                documentId?.startsWith("home:") == true
        else -> false
    }

/**
 * Whether opening a content URI failed because there is no such file.
 *
 * A refused or failed open is a FileNotFoundException too, and only its
 * message tells them apart ("open failed: EACCES (Permission denied)"): the
 * provider runs in another process, and the error code it wrapped does not
 * cross over. So is a provider that is not running, which says nothing about
 * the file ("Failed opening content provider: ...").
 */
internal fun isNoSuchFile(error: Exception): Boolean {
    if (error !is FileNotFoundException) return false
    val message = error.message ?: ""
    if (message.contains("content provider", ignoreCase = true)) return false
    val code = Regex("""failed: (E[A-Z0-9]+)""").find(message)
    return code == null || code.groupValues[1] == "ENOENT"
}
