// Note events from CoreMIDI's Universal MIDI Packets (UMP).
// Portable C++17 with no Apple headers, so it can be unit tested anywhere.
#pragma once

#include <cstddef>
#include <cstdint>

namespace riffline {

// Words in one UMP message, by message type (the top 4 bits of its first word).
inline std::size_t ump_words(std::uint32_t first) {
	static const std::uint8_t sizes[16] = { 1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4 };
	return sizes[first >> 28];
}

// Calls on_note(bool on, int note, int velocity, int channel) for every note message in
// `words`. Any channel or group plays. MIDI 1.0 note-on with velocity 0 is a
// note-off; MIDI 2.0 velocities are scaled to 1..127; channels are 1..16.
template <typename OnNote>
void parse_ump(const std::uint32_t *words, std::size_t count, OnNote on_note) {
	std::size_t i = 0;
	while (i < count) {
		const std::uint32_t w = words[i];
		const std::size_t size = ump_words(w);
		if (i + size > count) {
			break; // truncated message
		}
		const std::uint32_t type = w >> 28;
		const std::uint32_t status = (w >> 16) & 0xF0;
		const int note = static_cast<int>((w >> 8) & 0x7F);
		const int channel = static_cast<int>((w >> 16) & 0x0F) + 1;
		if (type == 0x2) { // MIDI 1.0 channel voice
			const int velocity = static_cast<int>(w & 0x7F);
			if (status == 0x90) {
				on_note(velocity > 0, note, velocity, channel);
			} else if (status == 0x80) {
				on_note(false, note, velocity, channel);
			}
		} else if (type == 0x4) { // MIDI 2.0 channel voice
			const int velocity16 = static_cast<int>(words[i + 1] >> 16);
			if (status == 0x90) {
				const int velocity = velocity16 >> 9;
				on_note(true, note, velocity > 0 ? velocity : 1, channel);
			} else if (status == 0x80) {
				on_note(false, note, 0, channel);
			}
		}
		i += size;
	}
}

} // namespace riffline
