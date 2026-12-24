## What a screen reader gets from the nodes Godot can't describe by itself.
##
## Sound players and other nodes that aren't on the screen: left out, with everything under them (Godot
## gives each a nameless group that a screen reader would read out). Pictures the game draws (charts, the
## tuner, the highway): shown as an image with their accessibility_name and _description (Godot leaves out a
## plain Control, name or not).
extends Node

const Ahead := preload("res://scripts/ahead.gd")


static func hide(node: Node) -> void:
	## Call from the node's own _notification for NOTIFICATION_ACCESSIBILITY_UPDATE.
	var element := node.get_accessibility_element()
	if element.is_valid():
		AccessibilityServer.update_set_flag(element, AccessibilityServer.FLAG_HIDDEN, true)


static func picture(node: Control, role := AccessibilityServer.ROLE_IMAGE) -> void:
	## The same, for a drawn picture: read out as an image (or `role`), by its name and description.
	var element := node.get_accessibility_element()
	if element.is_valid():
		AccessibilityServer.update_set_role(element, role)


static func sign(button: Button, name: String) -> Button:
	## A button showing a sign: a screen reader says `name` and nothing else.
	button.accessibility_name = name
	button.set_script(Ahead.script("res://scripts/sign_button.gd"))
	return button


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		hide(self)
