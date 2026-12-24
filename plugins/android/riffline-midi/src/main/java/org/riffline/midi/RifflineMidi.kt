package org.riffline.midi

import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.media.midi.MidiDevice
import android.media.midi.MidiDeviceInfo
import android.media.midi.MidiInputPort
import android.media.midi.MidiManager
import android.media.midi.MidiOutputPort
import android.media.midi.MidiReceiver
import android.os.Handler
import android.os.Looper
import android.view.View
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot
import java.util.concurrent.ConcurrentHashMap

/**
 * USB and Bluetooth MIDI input for Riffline on Android, where Godot has no MIDI
 * input of its own. Appears in GDScript as the engine singleton "RifflineMidi":
 *
 *   signal note_on(midi: int, velocity: int, channel: int, device: String)
 *   signal note_off(midi: int, channel: int, device: String)
 *   signal devices_changed
 *   func get_devices() -> PackedStringArray
 *   func send_to(match: String, data: PackedByteArray) -> bool   (Launchpad lights)
 *
 * Every connected device is opened as it appears (keyboards like the Roland
 * GO:KEYS, e-kits like the Alesis Nitro Max, pad grids like the Launchpad), and
 * closed when it's unplugged.
 */
class RifflineMidi(godot: Godot) : GodotPlugin(godot) {

    private class OpenDevice(val device: MidiDevice, val ports: List<MidiOutputPort>, val name: String,
                             val input: MidiInputPort?)  // where to send: the "MIDI" port, not "DAW"

    private class Receiver(private val parser: MidiParser) : MidiReceiver() {
        override fun onSend(msg: ByteArray, offset: Int, count: Int, timestamp: Long) {
            parser.feed(msg, offset, count)
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val open = ConcurrentHashMap<Int, OpenDevice>()
    private var manager: MidiManager? = null

    private val deviceCallback = object : MidiManager.DeviceCallback() {
        override fun onDeviceAdded(info: MidiDeviceInfo) = openDevice(info)
        override fun onDeviceRemoved(info: MidiDeviceInfo) = closeDevice(info.id)
    }

    override fun getPluginName() = "RifflineMidi"

    override fun getPluginSignals(): Set<SignalInfo> = setOf(
        SignalInfo("note_on", Int::class.javaObjectType, Int::class.javaObjectType, Int::class.javaObjectType, String::class.java),
        SignalInfo("note_off", Int::class.javaObjectType, Int::class.javaObjectType, String::class.java),
        SignalInfo("devices_changed"),
    )

    override fun onMainCreate(activity: Activity?): View? {
        val context = activity ?: return null
        if (!context.packageManager.hasSystemFeature(PackageManager.FEATURE_MIDI)) return null
        val midi = context.getSystemService(Context.MIDI_SERVICE) as? MidiManager ?: return null
        manager = midi
        @Suppress("DEPRECATION") // the Executor overloads need API 33; this works from API 23
        midi.registerDeviceCallback(deviceCallback, handler)
        @Suppress("DEPRECATION")
        midi.devices.forEach(::openDevice)
        return null
    }

    override fun onMainDestroy() {
        manager?.unregisterDeviceCallback(deviceCallback)
        open.keys.toList().forEach(::closeDevice)
        manager = null
    }

    /** Names of the connected MIDI devices. */
    @Suppress("FunctionName") // called from GDScript as get_devices()
    @UsedByGodot
    fun get_devices(): Array<String> = open.values.map { it.name }.toTypedArray()

    /**
     * Sends MIDI bytes (whole messages, SysEx included) to the first device whose name
     * contains one of the |-separated words in [match], case ignored. False if none can take it.
     */
    @Suppress("FunctionName") // called from GDScript as send_to()
    @UsedByGodot
    fun send_to(match: String, data: ByteArray): Boolean {
        val words = match.split("|").map { it.trim().lowercase() }.filter { it.isNotEmpty() }
        val device = open.values.firstOrNull { d -> d.input != null && words.any { d.name.lowercase().contains(it) } }
            ?: return false
        return runCatching { device.input!!.send(data, 0, data.size) }.isSuccess
    }

    private fun openDevice(info: MidiDeviceInfo) {
        if (info.outputPortCount == 0 || open.containsKey(info.id)) return
        manager?.openDevice(info, { device ->
            if (device == null) return@openDevice
            val name = nameOf(info)
            val play = { on: Boolean, note: Int, velocity: Int, channel: Int -> onNote(on, note, velocity, channel, name) }
            // One parser per port: running status belongs to a single byte stream.
            val ports = (0 until info.outputPortCount).mapNotNull { index ->
                device.openOutputPort(index)?.also { it.connect(Receiver(MidiParser(play))) }
            }
            // The device's own input port, for sending to it (lights on a Launchpad). Launchpads
            // have a "DAW" and a "MIDI" port; their lights in Programmer mode belong on "MIDI".
            val inputs = info.ports.filter { it.type == MidiDeviceInfo.PortInfo.TYPE_INPUT }
            val pick = inputs.firstOrNull { !it.name.contains("daw", ignoreCase = true) && it.name.contains("midi", ignoreCase = true) }
                ?: inputs.lastOrNull { !it.name.contains("daw", ignoreCase = true) }
                ?: inputs.firstOrNull()
            val input = pick?.let { device.openInputPort(it.portNumber) }
            open[info.id] = OpenDevice(device, ports, name, input)
            emitOnGodotThread("devices_changed")
        }, handler)
    }

    private fun closeDevice(id: Int) {
        val device = open.remove(id) ?: return
        device.ports.forEach { runCatching { it.close() } }
        device.input?.let { runCatching { it.close() } }
        runCatching { device.device.close() }
        emitOnGodotThread("devices_changed")
    }

    private fun onNote(on: Boolean, note: Int, velocity: Int, channel: Int, device: String) {
        if (on) emitOnGodotThread("note_on", note, velocity, channel, device) else emitOnGodotThread("note_off", note, channel, device)
    }

    private fun emitOnGodotThread(signal: String, vararg args: Any) {
        // MIDI arrives on Android's MIDI thread; signals must be emitted on Godot's.
        runOnRenderThread { emitSignal(signal, *args) }
    }

    private fun nameOf(info: MidiDeviceInfo): String {
        val props = info.properties
        return props.getString(MidiDeviceInfo.PROPERTY_NAME)
            ?: props.getString(MidiDeviceInfo.PROPERTY_PRODUCT)
            ?: "MIDI device"
    }
}
