package com.submersion.libdivecomputer

import io.flutter.embedding.engine.plugins.FlutterPlugin

class LibdivecomputerPlugin : FlutterPlugin {
    // This engine's own log link: a background task registers the plugin on a
    // second engine in the same process (issue #5294).
    private var logApi: DiveComputerFlutterApi? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        val messenger = binding.binaryMessenger
        logApi = DiveComputerFlutterApi(messenger).also(NativeLogger::attach)
        val api = DiveComputerHostApiImpl(context, messenger)
        DiveComputerHostApi.setUp(messenger, api)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        DiveComputerHostApi.setUp(binding.binaryMessenger, null)
        logApi?.let(NativeLogger::detach)
        logApi = null
    }
}
