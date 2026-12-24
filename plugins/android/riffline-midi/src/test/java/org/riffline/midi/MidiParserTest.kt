package org.riffline.midi

import org.junit.Assert.assertEquals
import org.junit.Test

class MidiParserTest {
    private val events = mutableListOf<Triple<Boolean, Int, Int>>()
    private val channels = mutableListOf<Int>()
    private val parser = MidiParser { on, note, velocity, channel ->
        events.add(Triple(on, note, velocity))
        channels.add(channel)
    }

    private fun feed(vararg bytes: Int) = parser.feed(ByteArray(bytes.size) { bytes[it].toByte() })

    @Test
    fun noteOnAndOff() {
        feed(0x90, 60, 100, 0x80, 60, 0)
        assertEquals(listOf(Triple(true, 60, 100), Triple(false, 60, 0)), events)
    }

    @Test
    fun anyChannelPlays() {
        feed(0x99, 36, 127) // channel 10, where e-kits usually send
        assertEquals(listOf(Triple(true, 36, 127)), events)
        feed(0x80, 60, 0)
        assertEquals(listOf(10, 1), channels) // which band mode goes by
    }

    @Test
    fun velocityZeroIsNoteOff() {
        feed(0x90, 64, 0)
        assertEquals(listOf(Triple(false, 64, 0)), events)
    }

    @Test
    fun runningStatus() {
        feed(0x90, 60, 90, 64, 80, 67, 70, 60, 0)
        assertEquals(
            listOf(Triple(true, 60, 90), Triple(true, 64, 80), Triple(true, 67, 70), Triple(false, 60, 0)),
            events,
        )
    }

    @Test
    fun realTimeBytesAnywhere() {
        feed(0x90, 0xF8, 60, 0xFE, 100)
        assertEquals(listOf(Triple(true, 60, 100)), events)
    }

    @Test
    fun splitAcrossReads() {
        feed(0x90)
        feed(48)
        feed(99)
        assertEquals(listOf(Triple(true, 48, 99)), events)
    }

    @Test
    fun sysexIsSkipped() {
        feed(0xF0, 0x7E, 0x00, 0x06, 0x01, 0xF7, 0x90, 50, 60)
        assertEquals(listOf(Triple(true, 50, 60)), events)
    }

    @Test
    fun otherMessagesKeepTheStreamInSync() {
        // Program change (1 data byte), control change, pitch bend, then a note.
        feed(0xC0, 5, 0xB0, 64, 127, 0xE0, 0, 64, 0x90, 72, 33)
        assertEquals(listOf(Triple(true, 72, 33)), events)
    }

    @Test
    fun strayDataBytesBeforeAnyStatusAreIgnored() {
        feed(60, 100, 0x90, 61, 101)
        assertEquals(listOf(Triple(true, 61, 101)), events)
    }

    @Test
    fun systemCommonCancelsRunningStatus() {
        feed(0x90, 60, 100, 0xF2, 0, 0, 62, 100) // song position, then stray data
        assertEquals(listOf(Triple(true, 60, 100)), events)
    }
}
