// g++ -std=c++17 -Wall -Wextra -Werror -Iplugins/apple/src plugins/apple/tests/test_ump.cpp -o test_ump && ./test_ump
#include "ump.h"

#include <cstdio>
#include <vector>

struct Event {
	bool on;
	int note;
	int velocity;
	int channel = 1;
	bool operator==(const Event &o) const { return on == o.on && note == o.note && velocity == o.velocity && channel == o.channel; }
};

static int failures = 0;

static std::vector<Event> parse(const std::vector<std::uint32_t> &words) {
	std::vector<Event> events;
	riffline::parse_ump(words.data(), words.size(), [&](bool on, int note, int velocity, int channel) {
		events.push_back({ on, note, velocity, channel });
	});
	return events;
}

static void expect(const char *name, const std::vector<Event> &got, const std::vector<Event> &want) {
	if (got == want) {
		return;
	}
	failures++;
	std::printf("FAIL %s: got %zu events\n", name, got.size());
	for (const Event &e : got) {
		std::printf("  %s %d %d, channel %d\n", e.on ? "on" : "off", e.note, e.velocity, e.channel);
	}
}

// MIDI 1.0 channel voice message as a UMP word: type 2, group, status, data1, data2.
static std::uint32_t m1(int group, int status, int data1, int data2) {
	return (0x2u << 28) | (std::uint32_t(group) << 24) | (std::uint32_t(status) << 16) | (std::uint32_t(data1) << 8) |
			std::uint32_t(data2);
}

int main() {
	expect("note on/off", parse({ m1(0, 0x90, 60, 100), m1(0, 0x80, 60, 0) }), { { true, 60, 100 }, { false, 60, 0 } });
	expect("any channel and group", parse({ m1(3, 0x99, 36, 127) }), { { true, 36, 127, 10 } });
	expect("velocity 0 is off", parse({ m1(0, 0x90, 64, 0) }), { { false, 64, 0 } });
	// Utility (type 0), system real-time (type 1) and a 2-word SysEx7 (type 3) are skipped.
	expect("skips other messages",
			parse({ 0x00000000u, 0x10F80000u, 0x30000000u, 0x00000000u, m1(0, 0xB0, 64, 127), m1(0, 0x90, 50, 60) }),
			{ { true, 50, 60 } });
	// MIDI 2.0 note-on: second word holds a 16-bit velocity.
	expect("midi 2.0 velocities", parse({ 0x40904000u, 0xFFFF0000u, 0x40904000u, 0x00000000u, 0x40804000u, 0u }),
			{ { true, 64, 127 }, { true, 64, 1 }, { false, 64, 0 } });
	expect("truncated message", parse({ 0x40904000u }), {});
	if (failures == 0) {
		std::printf("all UMP parser tests passed\n");
	}
	return failures == 0 ? 0 : 1;
}
