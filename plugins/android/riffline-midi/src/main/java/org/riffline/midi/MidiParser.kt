package org.riffline.midi

/**
 * Turns a MIDI 1.0 byte stream into note events.
 *
 * Handles running status (repeated notes without repeated status bytes, which
 * many keyboards send), real-time bytes such as clock and active sensing that can
 * appear between any two bytes, system exclusive blocks, and messages split
 * across several reads. Note-on with velocity 0 means note-off. Any channel
 * plays; `channel` (1 to 16) says which it was.
 */
class MidiParser(private val onNote: (on: Boolean, note: Int, velocity: Int, channel: Int) -> Unit) {
    private var status = 0
    private val data = IntArray(2)
    private var count = 0
    private var inSysex = false

    fun feed(bytes: ByteArray, offset: Int = 0, length: Int = bytes.size) {
        for (i in offset until offset + length) {
            val b = bytes[i].toInt() and 0xFF
            when {
                b >= 0xF8 -> Unit // real-time: clock, start, stop, active sensing
                b == 0xF0 -> { inSysex = true; status = 0 }
                b == 0xF7 -> inSysex = false
                b >= 0xF0 -> { inSysex = false; status = 0; count = 0 } // system common cancels running status
                b >= 0x80 -> { inSysex = false; status = b; count = 0 }
                inSysex || status == 0 -> Unit
                else -> {
                    data[count++] = b
                    if (count == dataLength(status)) {
                        dispatch()
                        count = 0 // running status: the next data bytes reuse `status`
                    }
                }
            }
        }
    }

    private fun dataLength(status: Int) = when (status and 0xF0) {
        0xC0, 0xD0 -> 1 // program change, channel pressure
        else -> 2
    }

    private fun dispatch() {
        val channel = (status and 0x0F) + 1
        when (status and 0xF0) {
            0x90 -> onNote(data[1] > 0, data[0], data[1], channel)
            0x80 -> onNote(false, data[0], data[1], channel)
        }
    }
}
