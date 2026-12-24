## A part of a picture on a control of its own, in front of (or behind) what its parent draws. The parent says in its
## _draw() what goes on it: keep() for what's drawn again only when something it depends on changes, always() for what's
## different in every picture. Then done(), which hides the ones that weren't asked for.
extends Control

const Unspoken := preload("res://scripts/unspoken.gd")
const D := preload("res://scripts/draw.gd")
const Shapes := preload("res://scripts/shapes.gd")

var shapes := Shapes.new()
var _paint := Callable()
var _for := []
var _asked := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	material = Shapes.material()


func _notification(what: int) -> void:
	if what == NOTIFICATION_ACCESSIBILITY_UPDATE:
		Unspoken.hide(self)


func keep(depends_on: Array, paint: Callable) -> void:
	## `paint` gets this and its Shapes.
	depends_on.append_array([D.high_contrast, D.colour_blind, TranslationServer.get_locale()])
	if depends_on != _for or D.on_text.is_valid():  # (the layout test wants to see every word again)
		always(paint)
		_for = depends_on
	_asked = true


func always(paint: Callable) -> void:
	_paint = paint
	_for = []
	_asked = true
	queue_redraw()


func done() -> void:
	if visible != _asked:
		visible = _asked
	_asked = false


func _draw() -> void:
	if _paint.is_valid():
		shapes.begin(self)
		_paint.call(self, shapes)
		shapes.flush()
