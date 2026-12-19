## Stands in for main.gd in tests of a single window: collects notifications.
extends Node

var notes: Array = []
var current: Control = null
var scores
var achievements
var setlists
var settings


func notify(text: String, _seconds := 4.0) -> void:
	notes.append(text)


func handheld() -> bool:
	return false
