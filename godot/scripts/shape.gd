## Makes what comes out of a JSON file what the game expects. Files get damaged, are edited by hand, or come from
## somebody else; whatever has the wrong form is left out or replaced, and the rest is used.
##
## A model looks like the data: 0.0 stands for any number, "" for a text, true for yes or no, null for anything, [m] for
## a list of m, {"*": m} for m under any name. In {"a": m} the value is also what's filled in if "a" is missing; "a!" has
## to be there, or the whole thing is left out; "a?" may be missing.
extends RefCounted


static func fit(model: Variant, value: Variant) -> Variant:
	## `value`, put right in place, or null if it can't be.
	match typeof(model):
		TYPE_NIL:
			return value
		TYPE_INT, TYPE_FLOAT:
			return value if typeof(value) == TYPE_FLOAT or typeof(value) == TYPE_INT else null
		TYPE_ARRAY:
			return _list(model, value)
		TYPE_DICTIONARY:
			return _named(model, value)
	return value if typeof(value) == typeof(model) else null


static func _list(model: Array, value: Variant) -> Variant:
	if typeof(value) != TYPE_ARRAY:
		return null
	if model.is_empty() or model[0] == null:
		return value
	var inner: Variant = model[0]
	var kept := 0
	for v in value:
		var put_right: Variant = fit(inner, v)
		if put_right != null:
			value[kept] = put_right
			kept += 1
	value.resize(kept)
	return value


static func _named(model: Dictionary, value: Variant) -> Variant:
	if typeof(value) != TYPE_DICTIONARY:
		return null
	if model.has("*"):
		if model["*"] == null:
			return value
		for key in value.keys():
			var put_right: Variant = fit(model["*"], value[key])
			if put_right == null:
				value.erase(key)
			else:
				value[key] = put_right
		return value
	for name: String in model:
		var must := name.ends_with("!")
		var may := name.ends_with("?")
		var key := name.left(-1) if must or may else name
		var there: Variant = value.get(key)
		var put_right: Variant = fit(model[name], there) if there != null else null
		if put_right != null:
			value[key] = put_right
		elif must:
			return null
		elif may:
			value.erase(key)
		else:
			value[key] = _plain(model[name])
	return value


static func _plain(model: Variant) -> Variant:
	## What's filled in: a model without what's only there to describe it.
	if typeof(model) == TYPE_ARRAY:
		return []
	if typeof(model) == TYPE_DICTIONARY:
		var out := {}
		for name: String in model:
			if name != "*" and not name.ends_with("?") and not name.ends_with("!"):
				out[name] = _plain(model[name])
		return out
	return model


static func like(mine: Variant, theirs: Variant) -> Variant:
	## Saved `theirs` in place of `mine` (a default): the same kind of thing, or `mine`. Names that aren't in a default
	## with names are left out; a default without any takes all.
	if typeof(mine) == TYPE_DICTIONARY and typeof(theirs) == TYPE_DICTIONARY:
		if mine.is_empty():
			return theirs
		var out := {}
		for key in mine:
			out[key] = like(mine[key], theirs[key]) if theirs.has(key) else mine[key]
		return out
	if typeof(mine) == TYPE_ARRAY and typeof(theirs) == TYPE_ARRAY:
		return theirs if mine.is_empty() else theirs.filter(func(v): return _same(mine[0], v))
	return _whole(mine, theirs) if _same(mine, theirs) else mine


static func _same(a: Variant, b: Variant) -> bool:
	var numbers := [TYPE_INT, TYPE_FLOAT]
	return typeof(a) == typeof(b) or (typeof(a) in numbers and typeof(b) in numbers)


static func _whole(mine: Variant, theirs: Variant) -> Variant:
	return int(theirs) if typeof(mine) == TYPE_INT else theirs  # JSON has no whole numbers
