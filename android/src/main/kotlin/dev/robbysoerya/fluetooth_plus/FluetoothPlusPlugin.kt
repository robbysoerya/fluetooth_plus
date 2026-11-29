package dev.robbysoerya.fluetooth_plus

import android.Manifest
import android.app.Activity
import android.bluetooth.BluetoothManager
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import io.flutter.plugin.common.PluginRegistry

class FluetoothPlusPlugin :
    FlutterPlugin,
    MethodCallHandler,
    EventChannel.StreamHandler,
    ActivityAware,
    PluginRegistry.RequestPermissionsResultListener {

    companion object {
        private const val METHOD_CHANNEL_NAME = "dev.robbysoerya.fluetooth_plus/methods"
        private const val EVENT_CHANNEL_NAME = "dev.robbysoerya.fluetooth_plus/events"
        private const val REQUEST_CODE_BLUETOOTH_PERMISSIONS = 44210
    }

    private var applicationContext: Context? = null
    private var methodChannel: MethodChannel? = null
    private var eventChannel: EventChannel? = null
    private var eventSink: EventChannel.EventSink? = null
    private var manager: FluetoothManager? = null

    private var activityBinding: ActivityPluginBinding? = null
    private val pendingPermissionCallbacks = mutableListOf<(Boolean) -> Unit>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        applicationContext = context

        val bluetoothManager =
            context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        manager = FluetoothManager(
            context = context,
            adapter = bluetoothManager?.adapter,
            onEvent = { payload -> eventSink?.success(payload) }
        )

        methodChannel = MethodChannel(binding.binaryMessenger, METHOD_CHANNEL_NAME).also {
            it.setMethodCallHandler(this)
        }
        eventChannel = EventChannel(binding.binaryMessenger, EVENT_CHANNEL_NAME).also {
            it.setStreamHandler(this)
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        methodChannel?.setMethodCallHandler(null)
        methodChannel = null

        eventChannel?.setStreamHandler(null)
        eventChannel = null
        eventSink = null

        manager?.dispose()
        manager = null
        applicationContext = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivityForConfigChanges() {
        detachActivityBinding()
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addRequestPermissionsResultListener(this)
    }

    override fun onDetachedFromActivity() {
        detachActivityBinding()
        drainPermissionCallbacks(granted = false)
    }

    private fun detachActivityBinding() {
        activityBinding?.removeRequestPermissionsResultListener(this)
        activityBinding = null
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ): Boolean {
        if (requestCode != REQUEST_CODE_BLUETOOTH_PERMISSIONS) return false
        val allGranted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        drainPermissionCallbacks(granted = allGranted)
        return true
    }

    private fun drainPermissionCallbacks(granted: Boolean) {
        val callbacks: List<(Boolean) -> Unit>
        synchronized(pendingPermissionCallbacks) {
            callbacks = pendingPermissionCallbacks.toList()
            pendingPermissionCallbacks.clear()
        }
        callbacks.forEach { it(granted) }
    }

    private fun hasBluetoothConnectPermission(): Boolean {
        val ctx = applicationContext ?: return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }
        return ctx.checkSelfPermission(Manifest.permission.BLUETOOTH_CONNECT) ==
            PackageManager.PERMISSION_GRANTED
    }

    private fun ensureBluetoothConnectPermission(onResult: (Boolean) -> Unit) {
        if (hasBluetoothConnectPermission()) {
            onResult(true)
            return
        }
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            onResult(true)
            return
        }
        val activity: Activity? = activityBinding?.activity
        if (activity == null) {
            onResult(false)
            return
        }

        val shouldLaunchRequest: Boolean
        synchronized(pendingPermissionCallbacks) {
            shouldLaunchRequest = pendingPermissionCallbacks.isEmpty()
            pendingPermissionCallbacks.add(onResult)
        }
        if (shouldLaunchRequest) {
            activity.requestPermissions(
                arrayOf(Manifest.permission.BLUETOOTH_CONNECT),
                REQUEST_CODE_BLUETOOTH_PERMISSIONS
            )
        }
    }

    override fun onMethodCall(call: MethodCall, rawResult: Result) {
        val result = MainThreadResult(rawResult)
        val btManager = manager
        if (btManager == null) {
            result.error(FluetoothErrorCodes.UNAVAILABLE, "FluetoothManager is not initialized.")
            return
        }

        when (call.method) {
            "isAvailable" -> result.success(btManager.isAvailable)

            "hasPermissions" -> result.success(hasBluetoothConnectPermission())

            "requestPermissions" -> ensureBluetoothConnectPermission { granted ->
                result.success(granted)
            }

            "getAvailableDevices" -> ensureBluetoothConnectPermission { granted ->
                if (!granted) {
                    result.error(
                        FluetoothErrorCodes.PERMISSION_DENIED,
                        "BLUETOOTH_CONNECT permission is required on Android 12+."
                    )
                } else {
                    btManager.getAvailableDevices(result)
                }
            }

            "connect" -> {
                val deviceId = extractStringArg(call, "deviceId")
                if (deviceId.isNullOrBlank()) {
                    result.error(
                        FluetoothErrorCodes.INVALID_ARGUMENT,
                        "Method [connect] requires a non-empty 'deviceId' string."
                    )
                    return
                }
                val timeoutMs = extractLongArg(call, "timeoutMs") ?: 10_000L
                ensureBluetoothConnectPermission { granted ->
                    if (!granted) {
                        result.error(
                            FluetoothErrorCodes.PERMISSION_DENIED,
                            "BLUETOOTH_CONNECT permission is required to connect to $deviceId."
                        )
                    } else {
                        btManager.connect(deviceId, timeoutMs, result)
                    }
                }
            }

            "isConnected" -> {
                val deviceId = extractStringArg(call, "deviceId")
                if (deviceId.isNullOrBlank()) {
                    result.error(
                        FluetoothErrorCodes.INVALID_ARGUMENT,
                        "Method [isConnected] requires a non-empty 'deviceId' string."
                    )
                    return
                }
                result.success(btManager.isConnected(deviceId))
            }

            "getConnectedDevices" -> result.success(btManager.getConnectedDevices())

            "sendBytes" -> {
                val args = call.arguments as? Map<*, *>
                if (args == null) {
                    result.error(
                        FluetoothErrorCodes.INVALID_ARGUMENT,
                        "Method [sendBytes] expects a Map argument."
                    )
                    return
                }
                val bytes = args["bytes"] as? ByteArray
                val deviceId = (args["deviceId"] as? String) ?: (args["device"] as? String)
                if (bytes == null || deviceId.isNullOrBlank()) {
                    result.error(
                        FluetoothErrorCodes.INVALID_ARGUMENT,
                        "Method [sendBytes] requires 'bytes' (Uint8List) and non-empty 'deviceId'."
                    )
                    return
                }
                val chunkSize = (args["chunkSize"] as? Number)?.toInt()
                val chunkDelayMs = (args["chunkDelayMs"] as? Number)?.toLong() ?: 0L
                btManager.sendBytes(bytes, deviceId, chunkSize, chunkDelayMs, result)
            }

            "disconnectDevice" -> {
                val deviceId = extractStringArg(call, "deviceId")
                if (deviceId.isNullOrBlank()) {
                    result.error(
                        FluetoothErrorCodes.INVALID_ARGUMENT,
                        "Method [disconnectDevice] requires a non-empty 'deviceId' string."
                    )
                    return
                }
                btManager.disconnectDevice(deviceId, result)
            }

            "disconnect" -> btManager.disconnectAll(result)

            else -> result.notImplemented()
        }
    }

    private fun extractStringArg(call: MethodCall, key: String): String? {
        return when (val raw = call.arguments) {
            is String -> raw
            is Map<*, *> -> raw[key] as? String
            else -> null
        }
    }

    private fun extractLongArg(call: MethodCall, key: String): Long? {
        val map = call.arguments as? Map<*, *> ?: return null
        return (map[key] as? Number)?.toLong()
    }
}
