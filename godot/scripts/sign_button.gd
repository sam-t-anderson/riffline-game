## A button that shows a sign (II, ▶ / ❚❚, + ½): a screen reader says only its accessibility_name, where
## Godot would add the sign after it ("Pause: II"). Unspoken.sign() puts it on a button.
extends Button


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE and accessibility_name != "":
		var element := get_accessibility_element()
		if element.is_valid():
			AccessibilityServer.update_set_name(element, accessibility_name)
