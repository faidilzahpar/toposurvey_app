package com.toposurvey.topo_survey

import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothManager
import android.bluetooth.le.AdvertiseCallback
import android.bluetooth.le.AdvertiseData
import android.bluetooth.le.AdvertiseSettings
import android.bluetooth.le.BluetoothLeAdvertiser
import android.content.Context
import android.os.ParcelUuid
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.toposurvey/ble_advertiser"
        private const val TOPO_MANUFACTURER_ID = 0x5450 // 'TP'
    }

    private var advertiser: BluetoothLeAdvertiser? = null
    private var activeCallback: AdvertiseCallback? = null
    private var isCurrentlyAdvertising = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isAdvertisingSupported" -> {
                        val btManager =
                            getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
                        val adapter: BluetoothAdapter? = btManager?.adapter
                        val enabled = adapter?.isEnabled == true
                        val supported = adapter != null &&
                            adapter.isMultipleAdvertisementSupported &&
                            adapter.bluetoothLeAdvertiser != null

                        result.success(
                            mapOf(
                                "supported" to supported,
                                "bluetoothEnabled" to enabled,
                                "isAdvertising" to isCurrentlyAdvertising,
                                "platform" to "android"
                            )
                        )
                    }

                    "startAdvertising" -> {
                        val serviceUuidStr = call.argument<String>("serviceUuid")
                        val anchorRole = call.argument<Int>("anchorRole") ?: 1
                        val txPower = call.argument<Int>("txPower") ?: -59
                        val pressureEncoded = call.argument<Int>("pressureEncoded") ?: 0
                        val seq = call.argument<Int>("seq") ?: 0

                        if (serviceUuidStr.isNullOrEmpty()) {
                            result.error("INVALID_ARGS", "serviceUuid diperlukan", null)
                            return@setMethodCallHandler
                        }

                        startBleAdvertising(
                            serviceUuidStr = serviceUuidStr,
                            anchorRole = anchorRole,
                            txPower = txPower,
                            pressureEncoded = pressureEncoded,
                            seq = seq,
                            result = result
                        )
                    }

                    "stopAdvertising" -> {
                        stopBleAdvertising()
                        setScreenWakeLock(false)
                        result.success(true)
                    }

                    "setKeepScreenOn" -> {
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        setScreenWakeLock(enabled)
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun startBleAdvertising(
        serviceUuidStr: String,
        anchorRole: Int,
        txPower: Int,
        pressureEncoded: Int,
        seq: Int,
        result: MethodChannel.Result
    ) {
        try {
            val btManager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
            val adapter = btManager?.adapter
            if (adapter == null) {
                result.error("NO_BLUETOOTH", "Perangkat tidak memiliki modul Bluetooth.", null)
                return
            }
            if (!adapter.isEnabled) {
                result.error("BLUETOOTH_OFF", "Bluetooth mati. Silakan nyalakan Bluetooth terlebih dahulu.", null)
                return
            }

            val leAdvertiser = adapter.bluetoothLeAdvertiser
            if (leAdvertiser == null || !adapter.isMultipleAdvertisementSupported) {
                result.error(
                    "NOT_SUPPORTED",
                    "Chipset HP ini tidak mendukung pemancaran BLE Beacon (Peripheral). Gunakan HP ini sebagai ROVER saja.",
                    null
                )
                return
            }

            // Stop any existing advertising session cleanly
            stopBleAdvertising()

            val settings = AdvertiseSettings.Builder()
                .setAdvertiseMode(AdvertiseSettings.ADVERTISE_MODE_LOW_LATENCY)
                .setTxPowerLevel(AdvertiseSettings.ADVERTISE_TX_POWER_HIGH)
                .setConnectable(false)
                .setTimeout(0)
                .build()

            // Primary Advertisement Packet (21 bytes: 3B flags + 18B 128-bit UUID)
            // 100% compatible with both Android and iOS scanners!
            val serviceParcelUuid = ParcelUuid(UUID.fromString(serviceUuidStr))
            val advData = AdvertiseData.Builder()
                .setIncludeDeviceName(false)
                .setIncludeTxPowerLevel(false)
                .addServiceUuid(serviceParcelUuid)
                .build()

            // Scan Response Packet: carries compact telemetry (Role, TxPower, live Barometer hPa, seq)
            val clampedPress = pressureEncoded.coerceIn(0, 65535)
            val payload = byteArrayOf(
                (anchorRole and 0xFF).toByte(),
                txPower.coerceIn(-127, 0).toByte(),
                ((clampedPress shr 8) and 0xFF).toByte(),
                (clampedPress and 0xFF).toByte(),
                (seq and 0xFF).toByte()
            )

            val scanResponse = AdvertiseData.Builder()
                .setIncludeDeviceName(false)
                .addManufacturerData(TOPO_MANUFACTURER_ID, payload)
                .build()

            var replied = false
            val callback = object : AdvertiseCallback() {
                override fun onStartSuccess(settingsInEffect: AdvertiseSettings?) {
                    isCurrentlyAdvertising = true
                    setScreenWakeLock(true)
                    if (!replied) {
                        replied = true
                        runOnUiThread {
                            result.success(
                                mapOf(
                                    "started" to true,
                                    "serviceUuid" to serviceUuidStr
                                )
                            )
                        }
                    }
                }

                override fun onStartFailure(errorCode: Int) {
                    isCurrentlyAdvertising = false
                    val reason = when (errorCode) {
                        ADVERTISE_FAILED_DATA_TOO_LARGE -> "Paket data BLE terlalu besar (code 1)"
                        ADVERTISE_FAILED_TOO_MANY_ADVERTISERS -> "Slot BLE advertiser penuh (code 2)"
                        ADVERTISE_FAILED_ALREADY_STARTED -> "BLE advertiser sudah aktif (code 3)"
                        ADVERTISE_FAILED_INTERNAL_ERROR -> "Error internal Bluetooth Android (code 4)"
                        ADVERTISE_FAILED_FEATURE_UNSUPPORTED -> "Chipset tidak mendukung BLE Advertising (code 5)"
                        else -> "Gagal memulai BLE Advertising (code $errorCode)"
                    }
                    if (!replied) {
                        replied = true
                        runOnUiThread {
                            result.error("ADVERTISE_FAILED", reason, errorCode)
                        }
                    }
                }
            }

            advertiser = leAdvertiser
            activeCallback = callback
            leAdvertiser.startAdvertising(settings, advData, scanResponse, callback)
        } catch (se: SecurityException) {
            isCurrentlyAdvertising = false
            result.error(
                "PERMISSION_DENIED",
                "Izin BLUETOOTH_ADVERTISE belum diberikan. Izinkan akses Perangkat di Sekitar.",
                se.message
            )
        } catch (e: Exception) {
            isCurrentlyAdvertising = false
            result.error("ADVERTISE_ERROR", e.message ?: "Gagal memulai BLE Advertising", null)
        }
    }

    private fun stopBleAdvertising() {
        try {
            val cb = activeCallback
            if (cb != null) {
                advertiser?.stopAdvertising(cb)
            }
        } catch (_: Exception) {
        } finally {
            activeCallback = null
            isCurrentlyAdvertising = false
        }
    }

    private fun setScreenWakeLock(enabled: Boolean) {
        runOnUiThread {
            if (enabled) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    override fun onDestroy() {
        stopBleAdvertising()
        super.onDestroy()
    }
}
