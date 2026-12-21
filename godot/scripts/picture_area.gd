## A plain area the game draws on (through its `draw` signal), presented to a screen reader as a picture with its
## accessibility_name and _description. Godot leaves out a plain Control.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.picture(self)
