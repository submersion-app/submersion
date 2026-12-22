package app.submersion

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity (not FlutterActivity): local_auth's biometric
// prompt requires a FragmentActivity host.
class MainActivity : FlutterFragmentActivity() {
    private var metadataHandler: MetadataWriteHandler? = null
    private var localMediaHandler: LocalMediaHandler? = null
    private var deviceNameHandler: DeviceNameHandler? = null
    private var systemProxyHandler: SystemProxyHandler? = null
    private var cardEmulationHandler: CardEmulationHandler? = null
    private var deviceStorageHandler: DeviceStorageHandler? = null
    private var diveCableAttachHandler: DiveCableAttachHandler? = null

    // Restored after process death or a configuration change: getIntent() is
    // still the intent that first started the task, so a cable that launched
    // the app then must not open the import screen again (issue #5689).
    private var restoringState = false

    // A cable the rebuilt activity had not opened yet: it still opens.
    private var savedDiveCable: Bundle? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        restoringState = savedInstanceState != null
        savedDiveCable = savedInstanceState?.getBundle(SAVED_DIVE_CABLE)
        super.onCreate(savedInstanceState)
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        diveCableAttachHandler?.saveState()?.let {
            outState.putBundle(SAVED_DIVE_CABLE, it)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Register platform channel handlers
        metadataHandler = MetadataWriteHandler(
            this,
            flutterEngine.dartExecutor.binaryMessenger
        )

        val localMediaChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            LocalMediaHandler.CHANNEL,
        )
        localMediaHandler = LocalMediaHandler(applicationContext, localMediaChannel)

        val deviceNameChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DeviceNameHandler.CHANNEL,
        )
        deviceNameHandler = DeviceNameHandler(applicationContext, deviceNameChannel)

        val systemProxyChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SystemProxyHandler.CHANNEL,
        )
        systemProxyHandler = SystemProxyHandler(applicationContext, systemProxyChannel)

        val cardEmulationChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CardEmulationHandler.CHANNEL,
        )
        cardEmulationHandler = CardEmulationHandler(this, cardEmulationChannel)

        val deviceStorageChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DeviceStorageHandler.CHANNEL,
        )
        deviceStorageHandler = DeviceStorageHandler(deviceStorageChannel)

        val diveCableAttachChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DiveCableAttachHandler.CHANNEL,
        )
        diveCableAttachHandler = DiveCableAttachHandler(
            diveCableAttachChannel,
            if (restoringState) null else intent,
            savedDiveCable,
        )
        savedDiveCable = null
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        diveCableAttachHandler?.dispose()
        diveCableAttachHandler = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // A download cable plugged in while the app runs (singleTask).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        diveCableAttachHandler?.onNewIntent(intent)
    }

    override fun onPause() {
        cardEmulationHandler?.onPause()
        super.onPause()
    }

    override fun onResume() {
        super.onResume()
        cardEmulationHandler?.onResume()
    }

    private companion object {
        const val SAVED_DIVE_CABLE = "app.submersion.savedDiveCable"
    }
}
