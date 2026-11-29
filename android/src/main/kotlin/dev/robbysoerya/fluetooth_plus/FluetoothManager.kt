package dev.robbysoerya.fluetooth_plus

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothSocket
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.Handler
import android.os.Looper
import java.io.IOException
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

internal class FluetoothManager(
    private val context: Context,
    private val adapter: BluetoothAdapter?,
    private val onEvent: (Map<String, Any?>) -> Unit
) {
    companion object {
        // Standard Bluetooth Classic Serial Port Profile (SPP) UUID
        private val SPP_UUID: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")
    }

    private data class SocketSession(
        val deviceInfo: Map<String, String>,
        val socket: BluetoothSocket
    )

    private val mainHandler = Handler(Looper.getMainLooper())
    private val sessions = ConcurrentHashMap<String, SocketSession>()
    private val disposed = AtomicBoolean(false)

    private val ioExecutor: ExecutorService = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "fluetooth-rfcomm-io").apply { isDaemon = true }
    }

    private val timeoutScheduler: ScheduledExecutorService =
        Executors.newSingleThreadScheduledExecutor { runnable ->
            Thread(runnable, "fluetooth-rfcomm-timeout").apply { isDaemon = true }
        }

    private val bluetoothReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent == null || disposed.get()) return
            when (intent.action) {
                BluetoothDevice.ACTION_ACL_DISCONNECTED -> {
                    val device: BluetoothDevice? = extractBluetoothDevice(intent)
                    val address: String = device?.address ?: return
                    val removed = sessions.remove(address) ?: return
                    ioExecutor.execute {
                        closeSocketQuietly(removed.socket)
                    }
                    emitConnectionEvent(
                        deviceMap = removed.deviceInfo,
                        state = "disconnected",
                        error = null
                    )
                }

                BluetoothAdapter.ACTION_STATE_CHANGED -> {
                    val state = intent.getIntExtra(
                        BluetoothAdapter.EXTRA_STATE,
                        BluetoothAdapter.ERROR
                    )
                    val mappedState = when (state) {
                        BluetoothAdapter.STATE_OFF -> "off"
                        BluetoothAdapter.STATE_TURNING_ON -> "turningOn"
                        BluetoothAdapter.STATE_ON -> "on"
                        BluetoothAdapter.STATE_TURNING_OFF -> "turningOff"
                        else -> "unknown"
                    }
                    emitAdapterEvent(mappedState)

                    if (state == BluetoothAdapter.STATE_OFF ||
                        state == BluetoothAdapter.STATE_TURNING_OFF
                    ) {
                        disconnectAllInternal(reason = "Bluetooth adapter turned off")
                    }
                }
            }
        }
    }

    init {
        registerReceiverSafe()
    }

    val isAvailable: Boolean
        get() = try {
            adapter?.isEnabled == true
        } catch (_: SecurityException) {
            false
        }

    fun isConnected(deviceAddress: String): Boolean {
        val session = sessions[deviceAddress] ?: return false
        if (!session.socket.isConnected) {
            sessions.remove(deviceAddress, session)
            closeSocketQuietly(session.socket)
            return false
        }
        return true
    }

    fun getConnectedDevices(): List<Map<String, String>> {
        val activeDevices = mutableListOf<Map<String, String>>()
        for ((address, session) in sessions.entries) {
            if (session.socket.isConnected) {
                activeDevices.add(session.deviceInfo)
            } else {
                if (sessions.remove(address, session)) {
                    closeSocketQuietly(session.socket)
                }
            }
        }
        return activeDevices
    }

    @SuppressLint("MissingPermission")
    fun getAvailableDevices(result: MainThreadResult) {
        val btAdapter = adapter
        if (btAdapter == null || !isAvailable) {
            result.success(emptyList<Map<String, String>>())
            return
        }
        try {
            val bonded: Set<BluetoothDevice> = btAdapter.bondedDevices ?: emptySet()
            val mapped = bonded.map { it.toDeviceMap() }
            result.success(mapped)
        } catch (se: SecurityException) {
            result.error(
                FluetoothErrorCodes.PERMISSION_DENIED,
                "Missing BLUETOOTH_CONNECT permission to read paired devices.",
                se
            )
        } catch (t: Throwable) {
            result.error(
                FluetoothErrorCodes.UNKNOWN,
                t.message ?: "Failed to query paired Bluetooth devices.",
                t
            )
        }
    }

    @SuppressLint("MissingPermission")
    fun connect(deviceAddress: String, timeoutMs: Long, result: MainThreadResult) {
        if (disposed.get()) {
            result.error(FluetoothErrorCodes.UNAVAILABLE, "Plugin has been disposed.")
            return
        }
        val btAdapter = adapter
        if (btAdapter == null || !isAvailable) {
            result.error(FluetoothErrorCodes.UNAVAILABLE, "Bluetooth is not available or disabled.")
            return
        }

        runOnIo(result) {
            val existing = sessions[deviceAddress]
            if (existing != null) {
                if (existing.socket.isConnected) {
                    result.success(existing.deviceInfo)
                    return@runOnIo
                }
                sessions.remove(deviceAddress, existing)
                closeSocketQuietly(existing.socket)
            }

            val targetDevice: BluetoothDevice? = try {
                btAdapter.bondedDevices?.firstOrNull {
                    it.address.equals(deviceAddress, ignoreCase = true)
                } ?: if (BluetoothAdapter.checkBluetoothAddress(deviceAddress.uppercase())) {
                    btAdapter.getRemoteDevice(deviceAddress.uppercase())
                } else {
                    null
                }
            } catch (se: SecurityException) {
                result.error(
                    FluetoothErrorCodes.PERMISSION_DENIED,
                    "Missing BLUETOOTH_CONNECT permission.",
                    se
                )
                return@runOnIo
            }

            if (targetDevice == null) {
                result.error(
                    FluetoothErrorCodes.DEVICE_NOT_FOUND,
                    "Bluetooth device not found: $deviceAddress"
                )
                return@runOnIo
            }

            val canonicalAddress = targetDevice.address
            val deviceMap = targetDevice.toDeviceMap()
            emitConnectionEvent(deviceMap, state = "connecting", error = null)

            cancelDiscoveryQuietly(btAdapter)

            var rawSocket: BluetoothSocket? = null
            val timedOut = AtomicBoolean(false)
            try {
                val socket = targetDevice.createRfcommSocketToServiceRecord(SPP_UUID)
                rawSocket = socket

                val timeoutFuture = timeoutScheduler.schedule({
                    if (timedOut.compareAndSet(false, true)) {
                        closeSocketQuietly(socket)
                    }
                }, timeoutMs.coerceAtLeast(1000L), TimeUnit.MILLISECONDS)

                try {
                    socket.connect()
                } finally {
                    timeoutFuture.cancel(false)
                }

                if (timedOut.get() || disposed.get()) {
                    closeSocketQuietly(socket)
                    emitConnectionEvent(
                        deviceMap,
                        state = "disconnected",
                        error = "Connection timed out"
                    )
                    result.error(
                        FluetoothErrorCodes.TIMEOUT,
                        "Timed out connecting to $canonicalAddress after ${timeoutMs}ms."
                    )
                    return@runOnIo
                }

                val previous = sessions.put(canonicalAddress, SocketSession(deviceMap, socket))
                if (previous != null && previous.socket !== socket) {
                    closeSocketQuietly(previous.socket)
                }

                emitConnectionEvent(deviceMap, state = "connected", error = null)
                result.success(deviceMap)
            } catch (se: SecurityException) {
                rawSocket?.let(::closeSocketQuietly)
                emitConnectionEvent(deviceMap, state = "disconnected", error = se.message)
                result.error(
                    FluetoothErrorCodes.PERMISSION_DENIED,
                    "Bluetooth connect permission denied for $canonicalAddress.",
                    se
                )
            } catch (t: Throwable) {
                rawSocket?.let(::closeSocketQuietly)
                if (timedOut.get()) {
                    emitConnectionEvent(
                        deviceMap,
                        state = "disconnected",
                        error = "Connection timed out"
                    )
                    result.error(
                        FluetoothErrorCodes.TIMEOUT,
                        "Timed out connecting to $canonicalAddress after ${timeoutMs}ms.",
                        t
                    )
                } else {
                    emitConnectionEvent(deviceMap, state = "disconnected", error = t.message)
                    result.error(
                        FluetoothErrorCodes.CONNECT_ERROR,
                        "Failed to connect to $canonicalAddress: ${t.message}",
                        t
                    )
                }
            }
        }
    }

    fun sendBytes(
        bytes: ByteArray,
        deviceAddress: String,
        chunkSize: Int?,
        chunkDelayMs: Long,
        result: MainThreadResult
    ) {
        if (!isAvailable) {
            result.error(FluetoothErrorCodes.UNAVAILABLE, "Bluetooth is not available or disabled.")
            return
        }

        runOnIo(result) {
            val session = sessions[deviceAddress]
                ?: sessions.entries.firstOrNull {
                    it.key.equals(deviceAddress, ignoreCase = true)
                }?.value

            if (session == null || !session.socket.isConnected) {
                if (session != null) {
                    sessions.remove(session.deviceInfo["id"] ?: deviceAddress, session)
                    closeSocketQuietly(session.socket)
                }
                result.error(
                    FluetoothErrorCodes.NOT_CONNECTED,
                    "Device $deviceAddress is not connected."
                )
                return@runOnIo
            }

            try {
                val outputStream = session.socket.outputStream
                if (chunkSize == null || chunkSize >= bytes.size) {
                    outputStream.write(bytes)
                    outputStream.flush()
                } else {
                    var offset = 0
                    while (offset < bytes.size) {
                        val length = minOf(chunkSize, bytes.size - offset)
                        outputStream.write(bytes, offset, length)
                        outputStream.flush()
                        offset += length
                        if (offset < bytes.size && chunkDelayMs > 0L) {
                            Thread.sleep(chunkDelayMs)
                        }
                    }
                }
                result.success(true)
            } catch (t: Throwable) {
                val canonicalId = session.deviceInfo["id"] ?: deviceAddress
                if (sessions.remove(canonicalId, session)) {
                    closeSocketQuietly(session.socket)
                    emitConnectionEvent(
                        session.deviceInfo,
                        state = "disconnected",
                        error = t.message
                    )
                }
                result.error(
                    FluetoothErrorCodes.WRITE_ERROR,
                    "Failed writing bytes to $canonicalId: ${t.message}",
                    t
                )
            }
        }
    }

    fun disconnectDevice(deviceAddress: String, result: MainThreadResult) {
        runOnIo(result) {
            val matchedEntry = sessions.entries.firstOrNull {
                it.key.equals(deviceAddress, ignoreCase = true)
            }
            if (matchedEntry != null && sessions.remove(matchedEntry.key, matchedEntry.value)) {
                closeSocketQuietly(matchedEntry.value.socket)
                emitConnectionEvent(
                    matchedEntry.value.deviceInfo,
                    state = "disconnected",
                    error = null
                )
            }
            result.success(true)
        }
    }

    fun disconnectAll(result: MainThreadResult) {
        runOnIo(result) {
            disconnectAllInternal(reason = null)
            result.success(true)
        }
    }

    fun dispose() {
        if (!disposed.compareAndSet(false, true)) return
        unregisterReceiverSafe()
        val remaining = sessions.values.toList()
        sessions.clear()
        timeoutScheduler.shutdownNow()
        ioExecutor.execute {
            for (session in remaining) {
                closeSocketQuietly(session.socket)
            }
        }
        ioExecutor.shutdown()
    }

    private fun disconnectAllInternal(reason: String?) {
        val snapshot = sessions.entries.toList()
        for ((key, session) in snapshot) {
            if (sessions.remove(key, session)) {
                closeSocketQuietly(session.socket)
                emitConnectionEvent(session.deviceInfo, state = "disconnected", error = reason)
            }
        }
    }

    private fun runOnIo(result: MainThreadResult, task: () -> Unit) {
        if (disposed.get()) {
            result.error(FluetoothErrorCodes.UNAVAILABLE, "Plugin has been disposed.")
            return
        }
        try {
            ioExecutor.execute(task)
        } catch (t: Throwable) {
            result.error(
                FluetoothErrorCodes.UNAVAILABLE,
                "Bluetooth executor is shutting down.",
                t
            )
        }
    }

    private fun closeSocketQuietly(socket: BluetoothSocket) {
        try {
            socket.outputStream.close()
        } catch (_: IOException) {
            // Ignore stream close errors; always proceed to close the underlying RFCOMM socket.
        } catch (_: Throwable) {
        }
        try {
            socket.close()
        } catch (_: IOException) {
        } catch (_: Throwable) {
        }
    }

    @SuppressLint("MissingPermission")
    private fun cancelDiscoveryQuietly(btAdapter: BluetoothAdapter) {
        try {
            if (btAdapter.isDiscovering) {
                btAdapter.cancelDiscovery()
            }
        } catch (_: SecurityException) {
            // Host app may not hold BLUETOOTH_SCAN; safe to proceed directly to connect().
        } catch (_: Throwable) {
        }
    }

    @SuppressLint("MissingPermission")
    private fun BluetoothDevice.toDeviceMap(): Map<String, String> {
        val safeName = try {
            this.name ?: ""
        } catch (_: SecurityException) {
            ""
        }
        return mapOf(
            "id" to this.address,
            "name" to safeName
        )
    }

    private fun extractBluetoothDevice(intent: Intent): BluetoothDevice? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
        } else {
            @Suppress("DEPRECATION")
            intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
        }
    }

    private fun registerReceiverSafe() {
        val filter = IntentFilter().apply {
            addAction(BluetoothDevice.ACTION_ACL_DISCONNECTED)
            addAction(BluetoothAdapter.ACTION_STATE_CHANGED)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                context.registerReceiver(bluetoothReceiver, filter, Context.RECEIVER_EXPORTED)
            } else {
                context.registerReceiver(bluetoothReceiver, filter)
            }
        } catch (_: Throwable) {
        }
    }

    private fun unregisterReceiverSafe() {
        try {
            context.unregisterReceiver(bluetoothReceiver)
        } catch (_: IllegalArgumentException) {
        } catch (_: Throwable) {
        }
    }

    private fun emitConnectionEvent(
        deviceMap: Map<String, String>,
        state: String,
        error: String?
    ) {
        val payload = mapOf<String, Any?>(
            "type" to "connectionState",
            "device" to deviceMap,
            "state" to state,
            "error" to error
        )
        mainHandler.post {
            if (!disposed.get()) {
                onEvent(payload)
            }
        }
    }

    private fun emitAdapterEvent(state: String) {
        val payload = mapOf<String, Any?>(
            "type" to "adapterState",
            "state" to state
        )
        mainHandler.post {
            if (!disposed.get()) {
                onEvent(payload)
            }
        }
    }
}
