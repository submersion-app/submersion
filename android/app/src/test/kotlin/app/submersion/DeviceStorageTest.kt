package app.submersion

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
        assertTrue(isDeviceStorage("media", null))
        assertTrue(isDeviceStorage("com.android.providers.media.documents", "image:42"))
        assertTrue(isDeviceStorage("com.android.providers.downloads.documents", "msf:7"))
        assertTrue(
            isDeviceStorage("com.android.externalstorage.documents", "primary:DCIM/a.jpg"),
        )
    }

    @Test
    fun aMemoryCardIsNot() {
        assertFalse(
            isDeviceStorage("com.android.externalstorage.documents", "1A2B-3C4D:DCIM/a.jpg"),
        )
        assertFalse(isDeviceStorage("com.android.externalstorage.documents", null))
    }

    @Test
    fun anyOtherProviderIsNot() {
        assertFalse(isDeviceStorage("com.google.android.apps.docs.storage", "doc=1"))
        assertFalse(isDeviceStorage(null, null))
    }
}
