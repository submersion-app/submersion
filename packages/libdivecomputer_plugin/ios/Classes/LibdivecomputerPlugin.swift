import Flutter

public class LibdivecomputerPlugin: NSObject, FlutterPlugin {
    private let logApi: DiveComputerFlutterApi

    private init(logApi: DiveComputerFlutterApi) {
        self.logApi = logApi
    }

    public static func register(with registrar: FlutterPluginRegistrar) {
        let messenger = registrar.messenger()
        let api = DiveComputerHostApiImpl(messenger: messenger)
        DiveComputerHostApiSetup.setUp(binaryMessenger: messenger, api: api)
        let plugin = LibdivecomputerPlugin(
            logApi: DiveComputerFlutterApi(binaryMessenger: messenger))
        NativeLogger.attach(plugin.logApi)
        // Only a published plugin is told when its engine goes away.
        registrar.publish(plugin)
    }

    public func detachFromEngine(for registrar: FlutterPluginRegistrar) {
        NativeLogger.detach(logApi)
    }
}
