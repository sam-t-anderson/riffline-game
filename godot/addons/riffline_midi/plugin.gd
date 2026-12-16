## Adds Riffline's native MIDI plugins to phone exports.
##   Android: android/riffline-midi-{debug,release}.aar  (build: plugins/android, `gradle installToGodot`)
##   iOS:     apple/ GDExtension, plus the CoreMIDI framework (build: plugins/apple/build.sh on a Mac)
## Without them the game still exports and runs; it just has no USB MIDI on phones.
@tool
extends EditorPlugin

var _export: MidiExportPlugin


func _enter_tree() -> void:
	_export = MidiExportPlugin.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null


class MidiExportPlugin extends EditorExportPlugin:
	const ADDON := "res://addons/riffline_midi/"

	func _get_name() -> String:
		return "RifflineMidi"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform.get_os_name() in ["Android", "iOS"]

	func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		var aar := "riffline-midi-%s.aar" % ("debug" if debug else "release")
		if not FileAccess.file_exists(ADDON + "android/" + aar):
			push_warning("Riffline MIDI: %s isn't built, so this Android build has no USB MIDI. See docs/MOBILE.md." % aar)
			return PackedStringArray()
		return PackedStringArray(["riffline_midi/android/" + aar])  # relative to res://addons/

	func _export_begin(features: PackedStringArray, _is_debug: bool, _path: String, _flags: int) -> void:
		if not "ios" in features:
			return
		if FileAccess.file_exists(ADDON + "apple/riffline_midi.gdextension"):
			add_apple_embedded_platform_framework("CoreMIDI.framework")
		else:
			push_warning("Riffline MIDI: the iOS plugin isn't built, so this build has no USB MIDI. Run plugins/apple/build.sh on a Mac.")
