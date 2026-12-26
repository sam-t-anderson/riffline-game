// Compiled as Objective-C++ (see SConstruct): CoreMIDI's callbacks are blocks.
#include "riffline_midi.h"
#include "ump.h"

#include <godot_cpp/core/class_db.hpp>

#include <TargetConditionals.h>

#import <CoreMIDI/CoreMIDI.h>
#if TARGET_OS_IPHONE
#import <AVFAudio/AVFAudio.h>
#endif

using namespace godot;

void RifflineMidi::_bind_methods() {
	ClassDB::bind_method(D_METHOD("get_devices"), &RifflineMidi::get_devices);
	ClassDB::bind_method(D_METHOD("send_to", "match", "data"), &RifflineMidi::send_to);
	ClassDB::bind_method(D_METHOD("get_output_delay"), &RifflineMidi::get_output_delay);
	ClassDB::bind_method(D_METHOD("get_input_delay"), &RifflineMidi::get_input_delay);
	ADD_SIGNAL(MethodInfo("note_on", PropertyInfo(Variant::INT, "midi"), PropertyInfo(Variant::INT, "velocity")));
	ADD_SIGNAL(MethodInfo("note_off", PropertyInfo(Variant::INT, "midi")));
	ADD_SIGNAL(MethodInfo("devices_changed"));
}

RifflineMidi::~RifflineMidi() {
	if (port) {
		MIDIPortDispose(port);
	}
	if (out_port) {
		MIDIPortDispose(out_port);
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

static String display_name(MIDIObjectRef object) {
	CFStringRef name = nullptr;
	if (MIDIObjectGetStringProperty(object, kMIDIPropertyDisplayName, &name) != noErr || !name) {
		return String();
	}
	char buffer[256];
	String out = CFStringGetCString(name, buffer, sizeof(buffer), kCFStringEncodingUTF8) ? String::utf8(buffer) : String();
	CFRelease(name);
	return out;
}

bool RifflineMidi::send_to(const String &match, const PackedByteArray &data) {
	if (!client || data.is_empty() || data.size() > 1000) {
		return false;
	}
	if (!out_port && MIDIOutputPortCreate(client, CFSTR("Riffline output"), &out_port) != noErr) {
		return false;
	}
	const PackedStringArray words = match.to_lower().split("|", false);
	// Launchpads have a "DAW" and a "MIDI" destination; Programmer-mode lights belong on "MIDI".
	MIDIEndpointRef chosen = 0;
	bool chosen_daw = true;
	const ItemCount count = MIDIGetNumberOfDestinations();
	for (ItemCount i = 0; i < count; i++) {
		MIDIEndpointRef destination = MIDIGetDestination(i);
		const String name = display_name(destination).to_lower();
		bool matches = false;
		for (int w = 0; w < words.size(); w++) {
			matches = matches || name.contains(words[w].strip_edges());
		}
		const bool daw = name.contains("daw");
		if (matches && (!chosen || (chosen_daw && !daw))) {
			chosen = destination;
			chosen_daw = daw;
		}
	}
	if (!chosen) {
		return false;
	}
	// The classic packet list carries whole messages, SysEx included (up to the buffer).
	Byte buffer[1024 + sizeof(MIDIPacketList)];
	MIDIPacketList *list = reinterpret_cast<MIDIPacketList *>(buffer);
	MIDIPacket *packet = MIDIPacketListInit(list);
	packet = MIDIPacketListAdd(list, sizeof(buffer), packet, 0, data.size(), data.ptr());
	return packet != nullptr && MIDISend(out_port, chosen, list) == noErr;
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

double RifflineMidi::get_output_delay() const {
#if TARGET_OS_IPHONE
	AVAudioSession *session = [AVAudioSession sharedInstance];
	return session.outputLatency + session.IOBufferDuration; // a block is heard after the one being played
#else
	return 0.0;
#endif
}

double RifflineMidi::get_input_delay() const {
#if TARGET_OS_IPHONE
	AVAudioSession *session = [AVAudioSession sharedInstance];
	return session.inputLatency + session.IOBufferDuration; // a block arrives once it's full
#else
	return 0.0;
#endif
}
