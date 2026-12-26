// A make-believe MIDI keyboard and Launchpad for a simulated iPad (scripts/try_ios.sh): plays middle C, D and E over
// and over, and says which lights it was sent. Never part of the game.
#import <CoreMIDI/CoreMIDI.h>
#import <Foundation/Foundation.h>

static void say_lights(const MIDIPacketList *list, void *a, void *b) {
	const MIDIPacket *packet = &list->packet[0];
	for (UInt32 i = 0; i < list->numPackets; i++) {
		NSMutableString *said = [NSMutableString string];
		for (int k = 0; k < MIN(packet->length, 12); k++) {
			[said appendFormat:@"%02x ", packet->data[k]];
		}
		printf("lights: %s(%d bytes)\n", said.UTF8String, packet->length);
		packet = MIDIPacketNext(packet);
	}
	fflush(stdout);
}

int main(void) {
	@autoreleasepool {
		MIDIClientRef client = 0;
		MIDIEndpointRef piano = 0, presses = 0, pads = 0;
		// (the MIDI service of a simulated iPad that has only just started can take a while)
		OSStatus made = MIDIClientCreate(CFSTR("Make-believe"), NULL, NULL, &client);
		for (int i = 0; made && i < 60; i++) {
			[NSThread sleepForTimeInterval:1.0];
			made = MIDIClientCreate(CFSTR("Make-believe"), NULL, NULL, &client);
		}
		OSStatus source = MIDISourceCreate(client, CFSTR("Fake Piano"), &piano);
		// (a Launchpad sends its presses as well: that's how the game knows it's there)
		source = source ?: MIDISourceCreate(client, CFSTR("Launchpad Mini MK3 LPMiniMK3 MIDI"), &presses);
		OSStatus destination = MIDIDestinationCreate(client, CFSTR("Launchpad Mini MK3 LPMiniMK3 MIDI"), say_lights, NULL, &pads);
		printf("client %d, piano %d, pads %d\n", (int)made, (int)source, (int)destination);
		fflush(stdout);
		if (made || source || destination) {
			return 1;
		}
		const Byte notes[] = { 60, 62, 64 };
		for (int step = 0;; step++) {
			const Byte message[] = { step % 2 ? 0x80 : 0x90, notes[(step / 2) % 3], step % 2 ? 0 : 100 };
			MIDIPacketList list;
			MIDIPacketListAdd(&list, sizeof(list), MIDIPacketListInit(&list), 0, sizeof(message), message);
			MIDIReceived(piano, &list);
			[NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]];
		}
	}
}
