// USB and Bluetooth MIDI input for Riffline on iPhone and iPad (Godot has no MIDI
// input there). Registered as the engine singleton "RifflineMidi":
//
//   signal note_on(midi: int, velocity: int, channel: int, device: String)
//   signal note_off(midi: int, channel: int, device: String)
//   signal devices_changed
//   func get_devices() -> PackedStringArray
//   func send_to(match: String, data: PackedByteArray) -> bool   (Launchpad lights)
//   func get_output_delay() -> float, get_input_delay() -> float   (seconds, for sound_delay.gd)
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

#include <cstdint>

namespace godot {

class RifflineMidi : public Object {
	GDCLASS(RifflineMidi, Object)

public:
	RifflineMidi() = default;
	~RifflineMidi();

	// Opens a CoreMIDI client and listens to every source, including ones plugged in later. The system's MIDI service can
	// be slow to start: get_devices() then tries again, every few seconds at most.
	void start();
	PackedStringArray get_devices();
	// Sends whole MIDI messages to the first destination whose name contains one of the
	// |-separated words in `match` (case ignored). False if there's none.
	bool send_to(const String &match, const PackedByteArray &data);
	// Seconds from mixing a sound to hearing it, and from a sound at the microphone to the game
	// getting it (Godot tells neither on iOS). 0 on macOS, where Godot does.
	double get_output_delay() const;
	double get_input_delay() const;

protected:
	static void _bind_methods();

private:
	void connect_sources();
	// On Godot's main thread: a note from the source with this endpoint.
	void tell(bool on, int note, int velocity, int channel, std::int64_t source);

	HashMap<std::int64_t, String> names; // of the sources, by endpoint

	std::uint32_t client = 0; // MIDIClientRef
	std::uint32_t port = 0; // MIDIPortRef
	std::uint32_t out_port = 0; // MIDIPortRef for sending
	double tried = -1e9; // when it was last tried, in seconds
};

} // namespace godot
