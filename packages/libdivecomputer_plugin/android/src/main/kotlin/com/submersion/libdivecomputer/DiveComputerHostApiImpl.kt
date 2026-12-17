package com.submersion.libdivecomputer

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.content.Context
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import com.hoho.android.usbserial.driver.UsbSerialDriver
import io.flutter.plugin.common.BinaryMessenger
import java.util.concurrent.Executors

// Transport bitmask values matching libdc_wrapper.h.
private const val LIBDC_TRANSPORT_SERIAL = 1 shl 0
private const val LIBDC_TRANSPORT_USB = 1 shl 1
@Suppress("unused") // kept so the bitmask table matches libdc_wrapper.h
private const val LIBDC_TRANSPORT_USBHID = 1 shl 2
private const val LIBDC_TRANSPORT_IRDA = 1 shl 3
private const val LIBDC_TRANSPORT_BLE = 1 shl 5

private const val LIBDC_STATUS_CANCELLED = -10
private const val GATT_INSUFFICIENT_AUTHENTICATION = 5

// Settle time between a stale-bond repair (GATT close + removeBond) and the
// reconnect attempt. An immediate reconnect races the Bluetooth stack's
// teardown and the peripheral's advertising recovery and fails to establish
// (status 147).
private const val BOND_REPAIR_SETTLE_MS = 2500L

private const val TAG = "DiveComputerHost"

// Bluetooth permissions are requested at the Dart layer before BLE methods are called.
@SuppressLint("MissingPermission")
class DiveComputerHostApiImpl(
    private val context: Context,
    private val messenger: BinaryMessenger
) : DiveComputerHostApi {

    private val flutterApi = DiveComputerFlutterApi(messenger).also {
        NativeLogger.setFlutterApi(it)
    }
    private val executor = Executors.newSingleThreadExecutor()

    // Re-parsing archived raw bytes runs here rather than on [executor], which
    // is the download worker: a re-parse must not queue behind an in-flight
    // BLE download. Never shut down, matching [executor] -- this instance lives
    // for the process lifetime.
    private val parseExecutor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var bleScanner: BleScanner? = null
    private var downloadSessionPtr: Long = 0
    private var activeBleStream: BleIoStream? = null
    private var activeSerialStream: UsbSerialIoStream? = null

    // Serial/USB downloads run in the :dc process via this client so a native
    // libdivecomputer crash can't kill the app (issue #318). BLE stays in-process.
    private val serialDownloadClient = SerialDownloadClient(context, flutterApi)
    @Volatile private var serialDownloadActive = false

    // Dive buffering for the multi-port USB-serial probe (see macOS parity).
    // While buffering, onDive accumulates instead of dispatching so dives from a
    // wrong port are not leaked to Flutter; flushed on success, discarded on
    // failure. Guarded because onDive fires on libdivecomputer's download thread.
    private val diveBufferLock = Any()
    private var isBufferingDives = false
    private val bufferedDives = mutableListOf<ParsedDive>()

    init {
        // Points the crash-survivable serial tracer at submersion.log so its
        // synchronous breadcrumbs survive a native download crash (issue #318).
        NativeTrace.init(context)
    }

    // MARK: - Device Descriptors

    override fun getDeviceDescriptors(callback: (Result<List<DeviceDescriptor>>) -> Unit) {
        executor.execute {
            // If the native library failed to load, return an empty list rather
            // than crashing on the native call below (issue #318). The download
            // path surfaces the user-facing error.
            if (LibdcWrapper.loadError != null) {
                NativeLogger.e(
                    TAG, "LDC",
                    "getDeviceDescriptors: native library unavailable: " +
                        "${LibdcWrapper.loadError?.javaClass?.simpleName}"
                )
                callback(Result.success(emptyList()))
                return@execute
            }
            val descriptors = mutableListOf<DeviceDescriptor>()
            val iterPtr = LibdcWrapper.nativeDescriptorIteratorNew()
            if (iterPtr == 0L) {
                callback(Result.success(emptyList()))
                return@execute
            }

            val info = DescriptorInfo()
            while (LibdcWrapper.nativeDescriptorIteratorNext(iterPtr, info) == 0) {
                descriptors.add(
                    DeviceDescriptor(
                        vendor = info.vendor,
                        product = info.product,
                        model = info.model.toLong(),
                        transports = mapTransports(info.transports),
                        deliversOldestFirst = info.deliversOldestFirst
                    )
                )
            }

            LibdcWrapper.nativeDescriptorIteratorFree(iterPtr)
            callback(Result.success(descriptors))
        }
    }

    private fun mapTransports(bitmask: Int): List<TransportType> {
        val transports = mutableListOf<TransportType>()
        if (bitmask and LIBDC_TRANSPORT_BLE != 0) transports.add(TransportType.BLE)
        // USBHID is deliberately NOT surfaced as USB: Android has no USB HID
        // I/O stream (macOS, Windows and Linux gained one in #1271), so
        // advertising it sent HID-only devices (Suunto EON Steel family)
        // into the serial path's "No USB serial ports found" dead end
        // (#143). BLE is the working path for those devices here.
        if (bitmask and LIBDC_TRANSPORT_USB != 0) {
            transports.add(TransportType.USB)
        }
        if (bitmask and LIBDC_TRANSPORT_SERIAL != 0) transports.add(TransportType.SERIAL)
        if (bitmask and LIBDC_TRANSPORT_IRDA != 0) transports.add(TransportType.INFRARED)
        return transports
    }

    // MARK: - Discovery

    override fun startDiscovery(
        transport: TransportType,
        callback: (Result<Unit>) -> Unit
    ) {
        try {
            when (transport) {
                TransportType.BLE -> startBleDiscovery()
                else -> reportError("unsupported_transport",
                    "Transport $transport not yet supported on Android")
            }
            callback(Result.success(Unit))
        } catch (e: SecurityException) {
            callback(Result.failure(
                FlutterError("permission_denied",
                    "Bluetooth permission not granted. Please allow Bluetooth access in Settings.",
                    e.message)))
        } catch (e: Exception) {
            callback(Result.failure(
                FlutterError("discovery_error",
                    "Failed to start discovery: ${e.message}",
                    e.message)))
        }
    }

    override fun stopDiscovery() {
        stopBleScanner()
    }

    // Detached first: only a scan that ends on its own reports completion.
    // Dart marks a scan it stopped as finished itself, and a report from one
    // arrives after the next scan began, where it reads as that scan ending.
    private fun stopBleScanner() {
        val scanner = bleScanner ?: return
        bleScanner = null
        scanner.onComplete = null
        scanner.stop()
    }

    private fun startBleDiscovery() {
        // A new scan replaces a running one, which nothing could stop once
        // the reference to it is gone.
        stopBleScanner()

        // BleScanner identifies devices via LibdcWrapper.nativeDescriptorMatch on
        // the (async) scan-result thread. Bail with a clear error if the native
        // library never loaded, rather than crashing there (issue #318).
        // Signal completion on the way out so the scan UI stops spinning
        // instead of waiting for results that can never arrive (issue #123).
        if (!nativeLibraryReady()) {
            mainHandler.post { flutterApi.onDiscoveryComplete { } }
            return
        }

        val scanner = BleScanner(context)
        scanner.onDeviceDiscovered = { device ->
            mainHandler.post { flutterApi.onDeviceDiscovered(device) { } }
        }
        scanner.onComplete = {
            mainHandler.post { flutterApi.onDiscoveryComplete { } }
        }
        bleScanner = scanner
        scanner.start()
    }

    // MARK: - Download

    override fun startDownload(
        device: DiscoveredDevice,
        fingerprint: String?,
        syncClock: Boolean,
        cutoffSeconds: Long?,
        callback: (Result<Unit>) -> Unit
    ) {
        callback(Result.success(Unit))

        if (device.transport == TransportType.SERIAL || device.transport == TransportType.USB) {
            // Serial-over-USB runs in the :dc process so a native libdivecomputer
            // crash takes down only that process, not the app (issue #318). No
            // in-process fallback.
            serialDownloadActive = true
            serialDownloadClient.start(
                SerialDownloadRequest(
                    vendor = device.vendor,
                    product = device.product,
                    model = device.model,
                    name = device.name,
                    fingerprint = decodeFingerprint(fingerprint),
                    syncClock = syncClock,
                    cutoffSeconds = cutoffSeconds,
                )
            )
            return
        }

        serialDownloadActive = false
        executor.execute {
            // Backstop: convert any native-level failure into a reported error
            // instead of an uncaught Throwable that kills the executor thread
            // and the app (issue #318).
            try {
                performDownload(device, fingerprint, syncClock, cutoffSeconds)
            } catch (t: Throwable) {
                NativeLogger.e(
                    TAG, "LDC",
                    "download crashed: ${t.javaClass.simpleName}: ${t.message}"
                )
                // Do not leave a GATT client registered behind the crash: its
                // notification subscription would survive into the next
                // attempt and double every packet (issue #285).
                activeBleStream?.close()
                activeBleStream = null
                reportError(
                    "download_error",
                    "Download failed unexpectedly (${t.javaClass.simpleName})."
                )
            }
        }
    }

    override fun cancelDownload() {
        if (serialDownloadActive) {
            serialDownloadClient.cancel()
            return
        }
        if (downloadSessionPtr != 0L) {
            LibdcWrapper.nativeDownloadCancel(downloadSessionPtr)
        }
    }

    override fun submitPinCode(pinCode: String) {
        activeBleStream?.submitPinCode(pinCode)
    }

    private fun performDownload(
        device: DiscoveredDevice,
        fingerprint: String? = null,
        syncClock: Boolean = false,
        cutoffSeconds: Long? = null,
        isRetry: Boolean = false
    ) {
        // Fail clearly if the native library never loaded, rather than crashing
        // on the first native call below (issue #318).
        if (!nativeLibraryReady()) return

        // Create download session.
        val sessionPtr = LibdcWrapper.nativeDownloadSessionNew()
        if (sessionPtr == 0L) {
            reportError("session_failed", "Failed to create download session")
            return
        }
        downloadSessionPtr = sessionPtr
        // A newest-first download ends at the first dive on or before the
        // cutoff (issue #5820).
        cutoffSeconds?.let { LibdcWrapper.nativeDownloadSessionSetCutoff(sessionPtr, it) }

        // Dispatch by transport. Exhaustive (no `else`) on purpose so a future
        // transport must be handled explicitly rather than silently mis-routed.
        // Each branch owns its own session cleanup.
        when (device.transport) {
            TransportType.BLE ->
                performBleDownload(device, sessionPtr, fingerprint, syncClock, cutoffSeconds, isRetry)
            TransportType.SERIAL, TransportType.USB -> {
                // Unreachable: serial/USB downloads are intercepted in
                // startDownload and run in the :dc process (issue #318). Guard
                // defensively so they can never silently run in-process again.
                reportError("download_error",
                    "Serial downloads must run in the download process.")
                LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
                downloadSessionPtr = 0
            }
            TransportType.INFRARED -> {
                reportError("unsupported_transport", "Infrared transport is not supported on Android")
                LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
                downloadSessionPtr = 0
            }
        }
    }

    // Progress/dive callbacks shared by the BLE and serial paths. onDive buffers
    // instead of dispatching while a multi-port serial probe is in progress.
    private fun makeDownloadCallback(): DownloadCallback = object : DownloadCallback {
        override fun onProgress(current: Int, maximum: Int) {
            val progress = DownloadProgress(
                current = current.toLong(),
                total = maximum.toLong(),
                status = "downloading"
            )
            mainHandler.post { flutterApi.onDownloadProgress(progress) { } }
        }

        override fun onDive(divePtr: Long) {
            val parsedDive = convertParsedDive(divePtr)
            val buffering = synchronized(diveBufferLock) {
                if (isBufferingDives) {
                    bufferedDives.add(parsedDive)
                    true
                } else {
                    false
                }
            }
            if (!buffering) {
                mainHandler.post { flutterApi.onDiveDownloaded(parsedDive) { } }
            }
        }
    }

    // Decode hex fingerprint to ByteArray for libdivecomputer (incremental download).
    private fun decodeFingerprint(fingerprint: String?): ByteArray? =
        fingerprint?.takeIf { it.isNotEmpty() }?.let { hex ->
            hex.chunked(2).map { it.toInt(16).toByte() }.toByteArray()
        }

    private fun performBleDownload(
        device: DiscoveredDevice,
        sessionPtr: Long,
        fingerprint: String?,
        syncClock: Boolean,
        cutoffSeconds: Long?,
        isRetry: Boolean
    ) {
        // Connect BLE.
        val bluetoothManager =
            context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        val adapter = bluetoothManager?.adapter
        val btDevice = adapter?.getRemoteDevice(device.address)
        if (btDevice == null) {
            reportError("not_found", "Device not found")
            LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
            downloadSessionPtr = 0
            return
        }

        val bleStream = BleIoStream(context, btDevice)
        activeBleStream = bleStream

        bleStream.onPinRequired = { address ->
            flutterApi.onPinCodeRequired(address) {}
        }

        if (!bleStream.connectAndDiscover()) {
            // Capture the failure status BEFORE tearing the stream down: the
            // close() below disconnects, and that may report a fresh (benign)
            // status over the one that explains the failure.
            val disconnectStatus = bleStream.lastDisconnectStatus

            // Tear down the GATT client connectAndDiscover created even when
            // giving up: a leaked client/callback can interfere with later
            // connection attempts.
            bleStream.close()

            // A stale bond makes connection establishment itself fail:
            // Android auto-starts encryption on connect when a bond exists,
            // and rejected keys disconnect with GATT status 5 before any
            // service discovery runs. Remove the bond and retry once,
            // mirroring the same repair on the download-failure path below
            // (issue #621). If the bond cannot be removed there is nothing
            // to repair, so fall through and report the failure.
            if (!isRetry && disconnectStatus == GATT_INSUFFICIENT_AUTHENTICATION) {
                NativeLogger.w(
                    TAG, "BLE",
                    "Auth failure during connect (GATT status 5), removing stale bond and retrying"
                )
                if (bleStream.removeBond()) {
                    activeBleStream = null
                    LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
                    downloadSessionPtr = 0
                    // Reconnecting immediately after tearing down the
                    // encrypted link and removing the bond races the
                    // Bluetooth stack and the device's advertising recovery;
                    // the fresh connectGatt then never establishes
                    // (status 147). Give both sides a moment to settle
                    // before the retry.
                    Thread.sleep(BOND_REPAIR_SETTLE_MS)
                    performDownload(device, fingerprint, syncClock, cutoffSeconds, isRetry = true)
                    return
                }
                NativeLogger.e(
                    TAG, "BLE",
                    "Stale-bond repair failed: bond could not be removed"
                )
            }
            reportError("connect_failed", "Failed to connect to device")
            LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
            downloadSessionPtr = 0
            activeBleStream = null
            return
        }

        // Bond the device before starting the download. Devices using
        // encrypted BLE services (e.g. Aqualung i300C on the Pelagic
        // service) have to pair sooner or later, and doing it here puts
        // the system pairing dialog in front of the user before the
        // transfer starts rather than part-way through it. createBond()
        // works here because we have an active GATT connection.
        // Shearwater devices are exempt: their protocol needs no bond,
        // and holding one blocks Shearwater Cloud until the user unpairs
        // (issue #910). So is the Pelagic i330R family (Apeks DSX), whose
        // own access-code exchange the system pairing dialog pre-empts
        // (issue #3546), and Cressi, whose adapter did not complete a
        // pairing in issue #422. BondPolicy holds every exemption.
        //
        // A bond that does not complete is not fatal. By this point the
        // link is connected and its services are discovered, and no other
        // backend bonds at all, so giving up here would throw away a
        // working connection over an optimisation -- which is what left a
        // tester unable to download at all (issue #1029). A computer that
        // really does require encryption still gets it: the Android stack
        // pairs transparently during the first encrypted GATT operation,
        // and if that fails the download reports the protocol error that
        // actually describes the problem.
        if (BondPolicy.requiresProactiveBond(device)) {
            if (!bleStream.ensureBonded()) {
                val reason = bleStream.lastBondFailure ?: "reason unavailable"
                if (BondPolicy.bondFailureAbortsDownload(device.vendor)) {
                    reportError("bond_failed", "Failed to pair with device: $reason")
                    bleStream.close()
                    LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
                    downloadSessionPtr = 0
                    activeBleStream = null
                    return
                }
                NativeLogger.w(
                    TAG, "BLE",
                    "Proactive bond with ${device.vendor} ${device.product} " +
                        "did not complete ($reason); continuing unbonded"
                )
            }
        } else {
            NativeLogger.d(
                TAG, "BLE",
                "Skipping proactive bond for ${device.vendor} ${device.product} (BondPolicy)"
            )
        }

        val downloadCallback = makeDownloadCallback()
        val fingerprintBytes = decodeFingerprint(fingerprint)

        // Run the download.
        val errorBuf = ByteArray(256)
        val infoOut = IntArray(3)
        NativeLogger.d(TAG, "LDC", "nativeDownloadRun: vendor=${device.vendor} product=${device.product} model=${device.model} name=${device.name} syncClock=$syncClock")
        val result = try {
            LibdcWrapper.nativeDownloadRun(
                sessionPtr,
                device.vendor, device.product,
                device.model.toInt(), LIBDC_TRANSPORT_BLE,
                bleStream, device.name,
                fingerprintBytes, syncClock,
                downloadCallback, errorBuf, infoOut
            )
        } catch (e: Throwable) {
            NativeLogger.e(TAG, "LDC", "nativeDownloadRun threw: ${e.message}")
            -999
        }
        NativeLogger.d(TAG, "LDC", "nativeDownloadRun returned: $result")

        // Capture the status that explains the failure BEFORE tearing the
        // stream down, as the connect path above does: close() disconnects,
        // and the resulting callback can overwrite it with a fresh (benign)
        // status, which would silently skip the stale-bond repair below.
        val downloadDisconnectStatus = bleStream.lastDisconnectStatus

        // The native side closes the iostream, and with it this GATT client,
        // on every path libdivecomputer returns through; this call is then a
        // no-op. It is here for the path that never reaches that close: the
        // JNI call throwing. A client left registered after a failed attempt
        // keeps its notification subscription in the Bluetooth stack, so the
        // next attempt against the same computer sees every packet delivered
        // twice (issue #285, Android trace). close() is idempotent.
        bleStream.close()

        // Report completion or error.
        if (result == 0) {
            // Serial and firmware were never reported from Android before
            // this; they ride the same out-array as the clock sync outcome.
            val serial = libdcUnsignedOrNull(infoOut[0])
            val firmware = libdcUnsignedOrNull(infoOut[1])
            val clockSync = libdcClockSyncStatusName(infoOut[2])
                .takeIf { it != "not_requested" }
            // The model the device named about itself (issue #422), read
            // before the session is freed.
            val reported = reportedDeviceOrNull(
                LibdcWrapper.nativeDownloadSessionReportedDevice(sessionPtr)
            )
            NativeLogger.i(TAG, "LDC", "Device info: serial=$serial firmware=$firmware clockSync=${clockSync ?: "not_requested"} reported=${reported?.product ?: "none"}")
            mainHandler.post {
                flutterApi.onDownloadComplete(
                    0, serial, firmware, clockSync,
                    reported?.product, reported?.model
                ) { }
            }
        } else if (result != LIBDC_STATUS_CANCELLED) {
            // If the download failed because the remote device rejected our
            // encryption keys (GATT status 5), the bond is stale. Remove
            // it so that a fresh pairing can be negotiated on retry.
            if (!isRetry &&
                downloadDisconnectStatus == GATT_INSUFFICIENT_AUTHENTICATION
            ) {
                NativeLogger.w(TAG, "BLE", "Auth failure (GATT status 5), removing stale bond and retrying")
                if (bleStream.removeBond()) {
                    activeBleStream = null
                    LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
                    downloadSessionPtr = 0
                    // Same settle wait as the connect-path repair: an
                    // immediate reconnect after removeBond fails to
                    // establish (status 147).
                    Thread.sleep(BOND_REPAIR_SETTLE_MS)
                    performDownload(device, fingerprint, syncClock, cutoffSeconds, isRetry = true)
                    return
                }
                // Bond removal failed; fall through and surface the
                // original download error.
                NativeLogger.e(
                    TAG, "BLE",
                    "Stale-bond repair failed: bond could not be removed"
                )
            }

            val errorMsg = String(errorBuf).trim('\u0000')
            NativeLogger.e(TAG, "LDC", "download error: $errorMsg")
            reportError("download_error", errorMsg)
        }

        // Cleanup.
        LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
        downloadSessionPtr = 0
        activeBleStream = null
    }

    // Serial-over-USB download with auto-probe, mirroring the macOS/Linux/Windows
    // backends. Connected USB-to-serial adapters are enumerated via the vendored
    // usb-serial-for-android prober; each is tried with a full download. With
    // more than one candidate, dives are buffered so a wrong adapter cannot leak
    // phantom dives (flushed on success, discarded on failure).
    private fun performUsbSerialDownload(
        device: DiscoveredDevice,
        sessionPtr: Long,
        fingerprint: String?,
        syncClock: Boolean = false
    ) {
        val usbManager = context.getSystemService(Context.USB_SERVICE) as? UsbManager
        val drivers: List<UsbSerialDriver> = usbManager?.let {
            // Not getDefaultProber(): its table lists only stock bridge-chip
            // identifiers, so a dive cable with a reprogrammed product ID is
            // invisible (issue #732).
            DiveCableIds.prober().findAllDrivers(it)
        } ?: emptyList()

        if (drivers.isEmpty()) {
            reportError(
                "no_serial_ports",
                "No USB serial ports found. Is the dive computer connected and powered on?"
            )
            LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
            downloadSessionPtr = 0
            return
        }

        val downloadCallback = makeDownloadCallback()
        val fingerprintBytes = decodeFingerprint(fingerprint)
        val buffering = drivers.size > 1
        synchronized(diveBufferLock) {
            isBufferingDives = buffering
            bufferedDives.clear()
        }

        val probeLog = StringBuilder()
        var anyOpened = false
        var lastResult = -1
        var lastErrorMsg = ""

        for (driver in drivers) {
            synchronized(diveBufferLock) { bufferedDives.clear() }

            val stream = UsbSerialIoStream(context, driver)
            val probeDev = driver.device
            // Records the driver class + USB VID/PID so the debug log identifies
            // the cable's chipset (FTDI 0x0403 vs CP210x 0x10c4 etc.) (issue #318).
            NativeTrace.d(
                "probe ${driver.javaClass.simpleName} " +
                    "vid=0x${Integer.toHexString(probeDev.vendorId)} " +
                    "pid=0x${Integer.toHexString(probeDev.productId)} " +
                    "name=${probeDev.deviceName}"
            )
            if (!stream.open()) {
                NativeTrace.w("stream.open() failed for ${probeDev.deviceName}")
                probeLog.append("  ${driver.device.deviceName}: failed to open\n")
                continue
            }
            anyOpened = true
            activeSerialStream = stream
            NativeLogger.d(TAG, "SER", "nativeDownloadRun (serial): ${driver.device.deviceName}")

            val errorBuf = ByteArray(256)
            val infoOut = IntArray(3)
            var thrownMsg: String? = null
            NativeTrace.d(
                "nativeDownloadRun begin vendor=${device.vendor} " +
                    "product=${device.product} model=${device.model}"
            )
            val result = try {
                LibdcWrapper.nativeDownloadRun(
                    sessionPtr,
                    device.vendor, device.product,
                    device.model.toInt(), LIBDC_TRANSPORT_SERIAL,
                    stream, device.name,
                    fingerprintBytes, syncClock,
                    downloadCallback, errorBuf, infoOut
                )
            } catch (e: Throwable) {
                NativeTrace.e("nativeDownloadRun threw: ${e.message}")
                NativeLogger.e(TAG, "LDC", "nativeDownloadRun threw: ${e.message}")
                thrownMsg = e.message
                -999
            }
            // If the native download crashes the process, this line never lands;
            // the last UsbSerialIoStream breadcrumb then identifies the operation.
            NativeTrace.d("nativeDownloadRun returned rc=$result")
            stream.close()
            activeSerialStream = null
            lastResult = result
            // Prefer libdivecomputer's error text; fall back to the thrown
            // exception message (errorBuf is empty when the JNI call throws) or a
            // generic code, so download_error is never blank.
            lastErrorMsg = String(errorBuf).takeWhile { it.code != 0 }.ifEmpty {
                thrownMsg ?: "Download failed (rc=$result)"
            }

            if (result == 0 || result == LIBDC_STATUS_CANCELLED) break
            probeLog.append("  ${driver.device.deviceName}: download failed (rc=$result)\n")
            NativeLogger.w(TAG, "SER", "Probe failed on ${driver.device.deviceName} rc=$result")
        }

        // Flush buffered dives on success OR cancellation (a cancel still posts
        // onDownloadComplete so the Dart side can import dives downloaded before
        // the cancel); discard only on real failure. Safe because a wrong port
        // fails to handshake and emits no dives, and the buffer is cleared per
        // attempt, so it only ever holds the actively-downloading port's dives.
        val divesToFlush: List<ParsedDive> = synchronized(diveBufferLock) {
            val succeeded = lastResult == 0 || lastResult == LIBDC_STATUS_CANCELLED
            val list = if (succeeded) ArrayList(bufferedDives) else emptyList()
            bufferedDives.clear()
            isBufferingDives = false
            list
        }
        for (dive in divesToFlush) {
            mainHandler.post { flutterApi.onDiveDownloaded(dive) { } }
        }

        when {
            !anyOpened ->
                reportError("connect_failed", "No dive computer found. Ports tried:\n$probeLog")
            lastResult == 0 || lastResult == LIBDC_STATUS_CANCELLED ->
                mainHandler.post { flutterApi.onDownloadComplete(0, null, null, null, null, null) { } }
            drivers.size > 1 ->
                reportError("connect_failed", "No dive computer found. Ports tried:\n$probeLog")
            else ->
                reportError("download_error", lastErrorMsg)
        }

        LibdcWrapper.nativeDownloadSessionFree(sessionPtr)
        downloadSessionPtr = 0
        activeSerialStream = null
    }

    // MARK: - Dive Conversion

    private fun convertParsedDive(divePtr: Long): ParsedDive {
        val fingerprint = LibdcWrapper.nativeGetDiveFingerprint(divePtr)

        // Pass raw datetime components through to Dart.
        // Map DC_TIMEZONE_NONE (INT_MIN) to null.
        val timezone = LibdcWrapper.nativeGetDiveTimezone(divePtr)
        val timezoneOffset: Long? = if (timezone == Int.MIN_VALUE) null else timezone.toLong()

        // Convert samples.
        val sampleCount = LibdcWrapper.nativeGetDiveSampleCount(divePtr)
        val samples = (0 until sampleCount).mapNotNull { i ->
            val s = LibdcWrapper.nativeGetDiveSample(divePtr, i) ?: return@mapNotNull null
            decodeProfileSample(s)
        }

        // Convert gas mixes.
        val gasmixCount = LibdcWrapper.nativeGetDiveGasmixCount(divePtr)
        val gasMixes = (0 until gasmixCount).mapNotNull { i ->
            val gm = LibdcWrapper.nativeGetDiveGasmix(divePtr, i) ?: return@mapNotNull null
            GasMix(
                index = i.toLong(),
                o2Percent = gm[0] * 100.0,
                hePercent = gm[1] * 100.0,
                usage = gm.getOrNull(2)?.toLong()?.takeIf { it != 0L }
            )
        }

        // Convert tanks.
        val tankCount = LibdcWrapper.nativeGetDiveTankCount(divePtr)
        val tanks = (0 until tankCount).mapNotNull { i ->
            val tk = LibdcWrapper.nativeGetDiveTank(divePtr, i) ?: return@mapNotNull null
            TankInfo(
                index = i.toLong(),
                gasMixIndex = tk[0].toLong(),
                volumeLiters = if (tk[1] > 0) tk[1] else null,
                startPressureBar = if (tk[3] > 0) tk[3] else null,
                endPressureBar = if (tk[4] > 0) tk[4] else null,
                usage = if (tk[5].toLong() == 0L) null else tk[5].toLong(),
                transmitterSerial = tk.getOrNull(6)?.toLong()?.takeIf { it != 0L },
            )
        }

        // Map dive mode.
        val diveMode = when (LibdcWrapper.nativeGetDiveMode(divePtr)) {
            0 -> "freedive"
            1 -> "gauge"
            2 -> "open_circuit"
            3 -> "ccr"
            4 -> "scr"
            else -> null
        }

        val maxDepth = LibdcWrapper.nativeGetDiveMaxDepth(divePtr)
        val avgDepth = LibdcWrapper.nativeGetDiveAvgDepth(divePtr)
        val minTemp = LibdcWrapper.nativeGetDiveMinTemp(divePtr)
        val maxTemp = LibdcWrapper.nativeGetDiveMaxTemp(divePtr)
        val entryLat = LibdcWrapper.nativeGetDiveEntryLatitude(divePtr)
        val entryLon = LibdcWrapper.nativeGetDiveEntryLongitude(divePtr)
        val exitLat = LibdcWrapper.nativeGetDiveExitLatitude(divePtr)
        val exitLon = LibdcWrapper.nativeGetDiveExitLongitude(divePtr)
        val surfacePressure = LibdcWrapper.nativeGetDiveSurfacePressure(divePtr)

        // Convert events.
        val eventCount = LibdcWrapper.nativeGetDiveEventCount(divePtr)
        val events = (0 until eventCount).mapNotNull { i ->
            val e = LibdcWrapper.nativeGetDiveEvent(divePtr, i) ?: return@mapNotNull null
            if (e[1] == 0L) return@mapNotNull null  // skip EVENT_NONE
            DiveEvent(
                timeSeconds = e[0] / 1000,
                type = libdcEventTypeName(e[1].toInt()),
                data = mapOf("flags" to e[2].toString(), "value" to e[3].toString())
            )
        }

        // Convert deco model.
        val decoInfo = LibdcWrapper.nativeGetDiveDecoModel(divePtr)
        val decoAlgorithm = decoInfo?.let {
            when (it[0]) {
                1 -> "buhlmann"
                2 -> "vpm"
                3 -> "rgbm"
                4 -> "dciem"
                else -> null
            }
        }
        val gfLow = decoInfo?.let { if (it[2] == 0) null else it[2].toLong() }
        val gfHigh = decoInfo?.let { if (it[3] == 0) null else it[3].toLong() }
        val decoConservatism = decoInfo?.let { if (it[1] == 0) null else it[1].toLong() }

        // Copy raw dive data bytes if available.
        val rawData = LibdcWrapper.nativeGetDiveRawData(divePtr)
        val rawFingerprint = LibdcWrapper.nativeGetDiveRawFingerprint(divePtr)

        return ParsedDive(
            fingerprint = fingerprint,
            dateTimeYear = LibdcWrapper.nativeGetDiveYear(divePtr).toLong(),
            dateTimeMonth = LibdcWrapper.nativeGetDiveMonth(divePtr).toLong(),
            dateTimeDay = LibdcWrapper.nativeGetDiveDay(divePtr).toLong(),
            dateTimeHour = LibdcWrapper.nativeGetDiveHour(divePtr).toLong(),
            dateTimeMinute = LibdcWrapper.nativeGetDiveMinute(divePtr).toLong(),
            dateTimeSecond = LibdcWrapper.nativeGetDiveSecond(divePtr).toLong(),
            dateTimeTimezoneOffset = timezoneOffset,
            maxDepthMeters = maxDepth,
            avgDepthMeters = avgDepth,
            durationSeconds = LibdcWrapper.nativeGetDiveDuration(divePtr).toLong(),
            minTemperatureCelsius = if (minTemp.isNaN()) null else minTemp,
            maxTemperatureCelsius = if (maxTemp.isNaN()) null else maxTemp,
            entryLatitude = if (entryLat.isNaN()) null else entryLat,
            entryLongitude = if (entryLon.isNaN()) null else entryLon,
            exitLatitude = if (exitLat.isNaN()) null else exitLat,
            exitLongitude = if (exitLon.isNaN()) null else exitLon,
            surfacePressureBar = if (surfacePressure.isNaN()) null else surfacePressure,
            samples = samples,
            tanks = tanks,
            gasMixes = gasMixes,
            events = events,
            diveMode = diveMode,
            decoAlgorithm = decoAlgorithm,
            gfLow = gfLow,
            gfHigh = gfHigh,
            decoConservatism = decoConservatism,
            rawData = rawData,
            rawFingerprint = rawFingerprint
        )
    }

    // MARK: - Parse Raw Dive Data

    override fun parseRawDiveData(
        vendor: String,
        product: String,
        model: Long,
        data: ByteArray,
        callback: (Result<ParsedDive>) -> Unit
    ) {
        // Guard before touching any external fun: on a 16 KB-page device the
        // native library never loaded (issue #318) and the JNI call would throw
        // UnsatisfiedLinkError on the executor thread, killing the process.
        val loadError = LibdcWrapper.loadError
        if (loadError != null) {
            callback(Result.failure(FlutterError(
                "native_library_unavailable",
                "Dive computer support could not be loaded on this device " +
                    "(${loadError.javaClass.simpleName}). Please update Submersion " +
                    "to the latest version.",
                null)))
            return
        }

        // model crosses Pigeon as an int64 but libdivecomputer expects an
        // unsigned int descriptor id. Reject out-of-range values up front so a
        // corrupt model yields a clear error instead of a silently wrapped cast
        // and a misleading "no descriptor" failure downstream.
        if (model < 0 || model > 0xFFFFFFFFL) {
            callback(Result.failure(FlutterError(
                "PARSE_ERROR",
                "Invalid dive computer model number: $model",
                null)))
            return
        }

        parseExecutor.execute {
            val errorBuf = ByteArray(256)
            val divePtr = LibdcWrapper.nativeParseRawDive(
                vendor, product, model.toInt(), data, errorBuf
            )

            if (divePtr == 0L) {
                val errorMsg = String(errorBuf).trim('\u0000')
                mainHandler.post {
                    callback(Result.failure(FlutterError(
                        "PARSE_ERROR",
                        "Failed to parse raw dive data: $errorMsg",
                        null)))
                }
                return@execute
            }

            val parsedDive = try {
                convertParsedDive(divePtr)
            } finally {
                LibdcWrapper.nativeParsedDiveFree(divePtr)
            }

            mainHandler.post { callback(Result.success(parsedDive)) }
        }
    }

    // MARK: - Version

    override fun getLibdivecomputerVersion(): String {
        if (LibdcWrapper.loadError != null) return "unavailable"
        return try {
            LibdcWrapper.nativeGetVersion()
        } catch (t: Throwable) {
            "unavailable"
        }
    }

    // MARK: - Helpers

    private fun reportError(code: String, message: String) {
        mainHandler.post {
            flutterApi.onError(DiveComputerError(code = code, message = message)) { }
        }
    }

    // Reports a clear, actionable error (instead of crashing) when the native
    // libdivecomputer JNI library failed to load. The usual cause is an
    // UnsatisfiedLinkError from a 4 KB-aligned liblibdc_jni.so on a 16 KB-page
    // Android 15+ device (issue #318); without this guard the failure surfaced
    // as a silent process death the moment a download started. Returns true
    // when the native library is usable.
    private fun nativeLibraryReady(): Boolean {
        val err = LibdcWrapper.loadError ?: return true
        NativeLogger.e(
            TAG, "LDC",
            "Native library unavailable: ${err.javaClass.simpleName}: ${err.message}"
        )
        reportError(
            "native_library_unavailable",
            "Dive computer support could not be loaded on this device " +
                "(${err.javaClass.simpleName}). Please update Submersion to the " +
                "latest version."
        )
        return false
    }
}
