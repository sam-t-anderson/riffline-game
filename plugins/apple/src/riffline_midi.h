// USB and Bluetooth MIDI input for Riffline on iPhone and iPad (Godot has no MIDI
// input there). Registered as the engine singleton "RifflineMidi":
//
//   signal note_on(midi: int, velocity: int)
//   signal note_off(midi: int)
//   signal devices_changed
//   func get_devices() -> PackedStringArray
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>

#include <cstdint>

namespace godot {

class RifflineMidi : public Object {
	GDCLASS(RifflineMidi, Object)

public:
	RifflineMidi() = default;
	~RifflineMidi();

	// Opens a CoreMIDI client and listens to every source, including ones plugged in later.
	void start();
	PackedStringArray get_devices() const;

protected:
	static void _bind_methods();

private:
	void connect_sources();

	std::uint32_t client = 0; // MIDIClientRef
	std::uint32_t port = 0; // MIDIPortRef
	bool started = false;
};

} // namespace godot
