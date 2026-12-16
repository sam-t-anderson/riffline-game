#include "riffline_midi.h"

#include <gdextension_interface.h>
#include <godot_cpp/classes/engine.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/core/memory.hpp>
#include <godot_cpp/godot.hpp>

#include <TargetConditionals.h>

using namespace godot;

static RifflineMidi *midi = nullptr;

static void initialize_riffline_midi(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE) {
		return;
	}
	GDREGISTER_CLASS(RifflineMidi);
	midi = memnew(RifflineMidi);
#if TARGET_OS_IPHONE
	midi->start(); // on macOS Godot's own MIDI input is used instead
#endif
	Engine::get_singleton()->register_singleton("RifflineMidi", midi);
}

static void uninitialize_riffline_midi(ModuleInitializationLevel level) {
	if (level != MODULE_INITIALIZATION_LEVEL_SCENE || !midi) {
		return;
	}
	Engine::get_singleton()->unregister_singleton("RifflineMidi");
	memdelete(midi);
	midi = nullptr;
}

extern "C" {
GDExtensionBool GDE_EXPORT riffline_midi_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
		const GDExtensionClassLibraryPtr library, GDExtensionInitialization *initialization) {
	GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
	init.register_initializer(initialize_riffline_midi);
	init.register_terminator(uninitialize_riffline_midi);
	init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
	return init.init();
}
}
