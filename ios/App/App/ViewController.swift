import UIKit
import Capacitor

/// Bridge view controller for Vialera. Registers the app-local
/// VialeraBridge plugin (the iOS counterpart of the Android shell's
/// AndroidBridge) before the page loads.
class ViewController: CAPBridgeViewController {
    override func capacitorDidLoad() {
        bridge?.registerPluginInstance(VialeraBridgePlugin())
    }
}
