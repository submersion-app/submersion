package app.submersion

import java.io.FileNotFoundException
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Which content providers are believed when they say a file is not there
 * (issue #5589). A cloud provider that is offline, and a memory card that has
 * been taken out, answer exactly as a deleted file does.
 */
class DeviceStorageTest {
    @Test
    fun theDevicesOwnStorageIsBelieved() {
        assertTrue(isDeviceStorage("media", null, cardIsOut = false))
        assertTrue(
            isDeviceStorage("com.android.providers.media.documents", "image:42", cardIsOut = false),
        )
        assertTrue(
            isDeviceStorage("com.android.providers.downloads.documents", "msf:7", cardIsOut = false),
        )
    }

    // The media provider hides the files of a card that is out, and its links
    // do not say which volume they are on.
    @Test
    fun theMediaProviderIsNotWhileACardIsOut() {
        assertFalse(isDeviceStorage("media", null, cardIsOut = true))
        assertFalse(
            isDeviceStorage("com.android.providers.media.documents", "image:42", cardIsOut = true),
        )
        assertFalse(
            isDeviceStorage("com.android.providers.downloads.documents", "msf:7", cardIsOut = true),
        )
    }

    @Test
    fun aCardThatIsNotMountedIsOut() {
        assertTrue(mayCardBeOut(sdk = 30, cardStates = listOf("mounted", "removed")))
        assertTrue(mayCardBeOut(sdk = 30, cardStates = listOf("unmounted")))
        assertFalse(mayCardBeOut(sdk = 30, cardStates = listOf("mounted", "mounted_ro")))
        assertFalse(mayCardBeOut(sdk = 30, cardStates = emptyList()))
    }

    // Before Android 11 a card that was taken out is not listed at all.
    @Test
    fun aCardMayAlwaysBeOutWhereARemovedOneIsNotListed() {
        assertTrue(mayCardBeOut(sdk = 29, cardStates = emptyList()))
        assertTrue(mayCardBeOut(sdk = 29, cardStates = listOf("mounted")))
    }

    // "home:" is the Documents folder, on primary storage.
    @Test
    fun primaryStorageIsBelievedWhetherOrNotACardIsOut() {
        for (id in listOf("primary:DCIM/a.jpg", "home:dives/a.jpg")) {
            for (out in listOf(true, false)) {
                assertTrue(isDeviceStorage("com.android.externalstorage.documents", id, out))
            }
        }
    }

    @Test
    fun aMemoryCardIsNot() {
        for (id in listOf("1A2B-3C4D:DCIM/a.jpg", null)) {
            assertFalse(
                isDeviceStorage("com.android.externalstorage.documents", id, cardIsOut = false),
            )
        }
    }

    @Test
    fun anyOtherProviderIsNot() {
        assertFalse(
            isDeviceStorage("com.google.android.apps.docs.storage", "doc=1", cardIsOut = false),
        )
        assertFalse(isDeviceStorage(null, null, cardIsOut = false))
    }

    // Opening a cloud document downloads it; one on a memory card does not.
    @Test
    fun onlyLocalProvidersAreOpenedForACheck() {
        assertTrue(isLocalProvider("media"))
        assertTrue(isLocalProvider("com.android.providers.media.documents"))
        assertTrue(isLocalProvider("com.android.providers.downloads.documents"))
        assertTrue(isLocalProvider("com.android.externalstorage.documents"))
        assertFalse(isLocalProvider("com.google.android.apps.docs.storage"))
        assertFalse(isLocalProvider(null))
    }

    // What ContentResolver says when the provider itself is not there.
    @Test
    fun aProviderThatIsNotThereIsNotAMissingFile() {
        for (message in listOf(
            "No content provider: content://media/external/7",
            "Failed opening content provider: content://media/external/7",
            "Dead content provider: content://media/external/7",
        )) {
            assertFalse(isNoSuchFile(FileNotFoundException(message)))
        }
    }

    // The media provider runs in another process: only the message of its
    // exception arrives here, never the error code it wrapped.
    @Test
    fun anErrorNamedInTheMessageIsNotAMissingFile() {
        assertFalse(isNoSuchFile(FileNotFoundException("open failed: EACCES (Permission denied)")))
        assertFalse(isNoSuchFile(FileNotFoundException("/a.jpg: open failed: EIO (I/O error)")))
    }

    @Test
    fun aMissingFileIs() {
        assertTrue(
            isNoSuchFile(FileNotFoundException("open failed: ENOENT (No such file or directory)")),
        )
        assertTrue(isNoSuchFile(FileNotFoundException("No item at content://media/external/7")))
        assertTrue(isNoSuchFile(FileNotFoundException()))
    }

    @Test
    fun anyOtherExceptionIsNotAMissingFile() {
        assertFalse(isNoSuchFile(IllegalStateException("ENOENT")))
    }
}
