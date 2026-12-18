## Stands in for GodotSteam's Steam singleton in tests: records what it's told.
extends RefCounted

var set_ids: Array = []
var stored := 0


func setAchievement(id: String) -> bool:
	set_ids.append(id)
	return true


func storeStats() -> bool:
	stored += 1
	return true
