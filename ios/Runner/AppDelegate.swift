import CoreBluetooth
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var bleAdvertiserHandler: TopoBleAdvertiserHandler?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "TopoBleAdvertiser") {
      let channel = FlutterMethodChannel(
        name: "com.toposurvey/ble_advertiser",
        binaryMessenger: registrar.messenger()
      )
      let handler = TopoBleAdvertiserHandler()
      self.bleAdvertiserHandler = handler
      channel.setMethodCallHandler(handler.handle)
    }
  }
}

/// Native iOS BLE Peripheral Advertiser using CoreBluetooth.
/// Advertises TopoSurvey's structured 128-bit Service UUID + Local Name so both
/// Android and iOS Rover scanners can detect this iPhone as a Base Anchor.
final class TopoBleAdvertiserHandler: NSObject, CBPeripheralManagerDelegate {
  private var peripheralManager: CBPeripheralManager?
  private var pendingServiceUuid: String?
  private var pendingLocalName: String?
  private var pendingResult: FlutterResult?
  private var isCurrentlyAdvertising = false

  private func ensureManager() -> CBPeripheralManager {
    if let existing = peripheralManager {
      return existing
    }
    let mgr = CBPeripheralManager(delegate: self, queue: nil)
    peripheralManager = mgr
    return mgr
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "isAdvertisingSupported":
      let mgr = ensureManager()
      result([
        "supported": true,
        "bluetoothEnabled": mgr.state == .poweredOn,
        "isAdvertising": isCurrentlyAdvertising,
        "platform": "ios",
      ])

    case "startAdvertising":
      guard let args = call.arguments as? [String: Any],
            let serviceUuid = args["serviceUuid"] as? String,
            !serviceUuid.isEmpty else {
        result(FlutterError(code: "INVALID_ARGS", message: "serviceUuid diperlukan", details: nil))
        return
      }
      let localName = (args["localName"] as? String) ?? "TOPO_BASE"
      startAdvertising(serviceUuid: serviceUuid, localName: localName, result: result)

    case "stopAdvertising":
      stopAdvertising()
      setKeepScreenOn(false)
      result(true)

    case "setKeepScreenOn":
      let enabled = (call.arguments as? [String: Any])?["enabled"] as? Bool ?? false
      setKeepScreenOn(enabled)
      result(true)

    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func startAdvertising(
    serviceUuid: String,
    localName: String,
    result: @escaping FlutterResult
  ) {
    let mgr = ensureManager()

    switch mgr.state {
    case .poweredOn:
      beginAdvertisingNow(manager: mgr, serviceUuid: serviceUuid, localName: localName, result: result)

    case .unknown, .resetting:
      // CoreBluetooth is initializing; queue and start automatically once poweredOn
      pendingServiceUuid = serviceUuid
      pendingLocalName = localName
      pendingResult = result

    case .poweredOff:
      result(FlutterError(
        code: "BLUETOOTH_OFF",
        message: "Bluetooth iPhone mati. Silakan nyalakan Bluetooth di Pusat Kontrol / Pengaturan.",
        details: nil
      ))

    case .unauthorized:
      result(FlutterError(
        code: "PERMISSION_DENIED",
        message: "Izin Bluetooth ditolak. Aktifkan izin Bluetooth untuk TopoSurvey di Pengaturan iOS.",
        details: nil
      ))

    case .unsupported:
      result(FlutterError(
        code: "NOT_SUPPORTED",
        message: "Perangkat iOS ini tidak mendukung BLE Advertising.",
        details: nil
      ))

    @unknown default:
      result(FlutterError(code: "ADVERTISE_ERROR", message: "Status Bluetooth tidak dikenal.", details: nil))
    }
  }

  private func beginAdvertisingNow(
    manager: CBPeripheralManager,
    serviceUuid: String,
    localName: String,
    result: @escaping FlutterResult
  ) {
    if manager.isAdvertising {
      manager.stopAdvertising()
    }

    let uuid = CBUUID(string: serviceUuid)
    let advertisementData: [String: Any] = [
      CBAdvertisementDataServiceUUIDsKey: [uuid],
      CBAdvertisementDataLocalNameKey: localName,
    ]

    pendingResult = result
    pendingServiceUuid = serviceUuid
    manager.startAdvertising(advertisementData)
  }

  private func stopAdvertising() {
    peripheralManager?.stopAdvertising()
    isCurrentlyAdvertising = false
    pendingServiceUuid = nil
    pendingLocalName = nil
    pendingResult = nil
  }

  private func setKeepScreenOn(_ enabled: Bool) {
    DispatchQueue.main.async {
      UIApplication.shared.isIdleTimerDisabled = enabled
    }
  }

  // MARK: - CBPeripheralManagerDelegate

  func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
    guard let pendingRes = pendingResult,
          let uuid = pendingServiceUuid,
          let name = pendingLocalName else {
      if peripheral.state != .poweredOn {
        isCurrentlyAdvertising = false
      }
      return
    }

    switch peripheral.state {
    case .poweredOn:
      pendingLocalName = nil
      beginAdvertisingNow(manager: peripheral, serviceUuid: uuid, localName: name, result: pendingRes)

    case .poweredOff:
      pendingResult = nil
      pendingServiceUuid = nil
      pendingLocalName = nil
      pendingRes(FlutterError(
        code: "BLUETOOTH_OFF",
        message: "Bluetooth iPhone mati. Silakan nyalakan Bluetooth terlebih dahulu.",
        details: nil
      ))

    case .unauthorized:
      pendingResult = nil
      pendingServiceUuid = nil
      pendingLocalName = nil
      pendingRes(FlutterError(
        code: "PERMISSION_DENIED",
        message: "Izin Bluetooth belum diberikan di Pengaturan iOS.",
        details: nil
      ))

    default:
      break
    }
  }

  func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
    let cb = pendingResult
    let uuid = pendingServiceUuid ?? ""
    pendingResult = nil

    if let err = error {
      isCurrentlyAdvertising = false
      cb?(FlutterError(code: "ADVERTISE_FAILED", message: err.localizedDescription, details: nil))
    } else {
      isCurrentlyAdvertising = true
      setKeepScreenOn(true)
      cb?([
        "started": true,
        "serviceUuid": uuid,
      ])
    }
  }
}
