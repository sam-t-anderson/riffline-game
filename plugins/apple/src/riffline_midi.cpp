// Compiled as Objective-C++ (see SConstruct): CoreMIDI's callbacks are blocks.
#include "riffline_midi.h"
#include "ump.h"

#include <godot_cpp/core/class_db.hpp>

#import <CoreMIDI/CoreMIDI.h>

using namespace godot;

void RifflineMidi::_bind_methods() {
	ClassDB::bind_method(D_METHOD("get_devices"), &RifflineMidi::get_devices);
	ADD_SIGNAL(MethodInfo("note_on", PropertyInfo(Variant::INT, "midi"), PropertyInfo(Variant::INT, "velocity")));
	ADD_SIGNAL(MethodInfo("note_off", PropertyInfo(Variant::INT, "midi")));
	ADD_SIGNAL(MethodInfo("devices_changed"));
}

RifflineMidi::~RifflineMidi() {
	if (port) {
		MIDIPortDispose(port);
	}
	if (client) {
		MIDIClientDispose(client);
	}
}

void RifflineMidi::start() {
	if (started) {
		return;
	}
	started = true;
	RifflineMidi *self = this;

	// Devices plugged in or out: reconnect and tell the game.
	OSStatus status = MIDIClientCreateWithBlock(CFSTR("Riffline"), &client, ^(const MIDINotification *message) {
		if (message->messageID == kMIDIMsgSetupChanged) {
			self->connect_sources();
			self->call_deferred("emit_signal", "devices_changed");
		}
	});
	if (status != noErr) {
		return;
	}

	// MIDI 1.0 protocol: CoreMIDI hands us type-2 UMP words whatever the device speaks.
	status = MIDIInputPortCreateWithProtocol(client, CFSTR("Riffline input"), kMIDIProtocol_1_0, &port,
			^(const MIDIEventList *list, void *) {
				const MIDIEventPacket *packet = &list->packet[0];
				for (UInt32 i = 0; i < list->numPackets; i++) {
					riffline::parse_ump(packet->words, packet->wordCount, [self](bool on, int note, int velocity) {
						// CoreMIDI's thread -> Godot's main thread.
						if (on) {
							self->call_deferred("emit_signal", "note_on", note, velocity);
						} else {
							self->call_deferred("emit_signal", "note_off", note);
						}
					});
					packet = MIDIEventPacketNext(packet);
				}
			});
	if (status != noErr) {
		return;
	}
	connect_sources();
}

void RifflineMidi::connect_sources() {
	if (!port) {
		return;
	}
	const ItemCount count = MIDIGetNumberOfSources();
	for (ItemCount i = 0; i < count; i++) {
		MIDIEndpointRef source = MIDIGetSource(i);
		MIDIPortDisconnectSource(port, source); // no-op if not connected; avoids double delivery
		MIDIPortConnectSource(port, source, nullptr);
	}
}

PackedStringArray RifflineMidi::get_devices() const {
	PackedStringArray names;
	const ItemCount count = MIDIGetNumberOfSources();
	for (ItemCount i = 0; i < count; i++) {
		CFStringRef name = nullptr;
		if (MIDIObjectGetStringProperty(MIDIGetSource(i), kMIDIPropertyDisplayName, &name) != noErr || !name) {
			continue;
		}
		char buffer[256];
		if (CFStringGetCString(name, buffer, sizeof(buffer), kCFStringEncodingUTF8)) {
			names.push_back(String::utf8(buffer));
		}
		CFRelease(name);
	}
	return names;
}
