## A sound player that a screen reader leaves out. (Godot gives every node a nameless group that a screen
## reader would read out; this game's players make no sense to anybody listening for the screen.)
extends AudioStreamPlayer

const Unspoken := preload("res://scripts/unspoken.gd")


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.hide(self)
