class_name FieldLOS
extends RefCounted

## Line of sight over the height-map battlefield (FieldMap), in real 3D and continuous space, by the same rules as the hex
## map (LineOfSight): the line runs from the shooter's eye to the middle of the target.
##   - Ground is solid: the line is blocked wherever it dips below the (smooth) ground, so hills made of hill pieces block it.
##   - Foliage (a piece with los "foliage") is see-through: +1 to the effective range per inch of it along the line, and
##     Rules.FOLIAGE_BLOCK_INCHES of it blocks the line completely.
##   - A solid structure (los "solid") blocks the line below its roof.
##   - An open structure (los "structure", a ruined wall) is see-through and gives partial cover.

const STEP := 1.0 # meters between samples along the line


## {los: bool, cover: int (range added), foliage_inches: int, partial_cover: bool, blocked_by: String}
## `eye` and `aim` are world points (FieldMap.standing_position plus the unit's height).
static func check(map: FieldMap, eye: Vector3, aim: Vector3) -> Dictionary:
	var length := eye.distance_to(aim)
	var samples := maxi(int(ceil(length / STEP)), 1)
	var seg := length / samples
	var candidates: Array[Dictionary] = []
	for index in map.pieces_near(Vector2(eye.x, eye.z), Vector2(aim.x, aim.z)):
		var data: Dictionary = map.piece_data(index)
		if data["kind"] == "hill" or data["los"] == "open":
			continue
		var top: float = map.piece_top(index) if data["kind"] == "structure" else 0.0
		candidates.append({"index": index, "data": data, "top": top})
	var foliage_m := 0.0
	var partial := false
	var extra := 0
	for i in samples + 1:
		var p := eye.lerp(aim, float(i) / samples)
		var ground: float = map.ground_height(p.x, p.z)
		if p.y < ground - 0.05:
			return _result(false, 0.0, false, 0, "ground")
		var xz := Vector2(p.x, p.z)
		for candidate: Dictionary in candidates:
			if not map.piece_contains(int(candidate["index"]), xz):
				continue
			var data: Dictionary = candidate["data"]
			match str(data["los"]):
				"foliage":
					if p.y <= ground + float(data["height"]):
						foliage_m += seg
						extra = maxi(extra, int(data["cover"]))
				"solid":
					if p.y <= float(candidate["top"]):
						return _result(false, foliage_m, partial, extra, str(data["name"]))
				"structure":
					if p.y <= float(candidate["top"]):
						partial = true
						extra = maxi(extra, int(data["cover"]))
	return _result(true, foliage_m, partial, extra, "")


static func _result(visible: bool, foliage_m: float, partial: bool, extra: int, blocked_by: String) -> Dictionary:
	var inches := Rules.meters_to_inches(foliage_m)
	var cover := inches + (LineOfSight.PARTIAL_COVER_RANGE if partial else 0) + extra + BattleEnv.cover_bonus()
	return {
		"los": visible and inches < Rules.FOLIAGE_BLOCK_INCHES, "cover": cover, "foliage_inches": inches,
		"partial_cover": partial, "blocked_by": blocked_by if not visible else ("foliage" if inches >= Rules.FOLIAGE_BLOCK_INCHES else ""),
	}
