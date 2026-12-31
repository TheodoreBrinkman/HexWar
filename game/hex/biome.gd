class_name Biome
extends RefCounted
## Biomes: how the map generator turns its noise fields into terrain. Elevation (hills, mountains, valleys,
## sea) comes from level(); the SURFACE of each hex (forest, sand, snow, ...) from surface(); rivers are carved
## into the elevation by river(). The generator samples, per hex, e = elevation noise, m = moisture, d = detail,
## r = river field (rivers run along r = 0), f = ford field and coast = 0..1 distance from the sea edge.
## Pure functions of those numbers (thresholds are exact binary fractions), so every machine generates the
## identical map from the seed.
## KEEP IN SYNC with game/hex_cs/BiomeCs.cs.

const Terrain = preload("res://game/hex/terrain.gd")

const DEFAULT := "temperate"
const RANDOM := "random"
## Every real biome (RANDOM picks one of these from the seed).
const REAL: Array[String] = ["temperate", "forested_hills", "desert", "badlands", "alpine", "coastal"]
const IDS: Array[String] = ["random", "temperate", "forested_hills", "desert", "badlands", "alpine", "coastal"]
const LABELS := {
	"random": "Random terrain",
	"temperate": "Temperate (plains, woods, rivers)",
	"forested_hills": "Forested hills",
	"desert": "Desert",
	"badlands": "Badlands",
	"alpine": "Snowy alpine",
	"coastal": "Coastal",
}

## Rivers (the river field r runs along 0): |r| below RIVER_EDGE is a creek, below RIVER_CORE a deeper river.
## A river field value with f above FORD_LEVEL is a ford: the whole width is a creek.
const RIVER_EDGE := 0.0625
const RIVER_CORE := 0.03125
const FORD_LEVEL := 0.25
const RIVER_MAX_LEVEL := 3 # rivers only cut through low ground
const RIVER_BIOMES: Array[String] = ["temperate", "forested_hills", "alpine", "coastal"]

## Coastal relief: within COAST_SHORE of the sea edge the ground climbs steeply (COAST_STEEP), beyond it gently
## (COAST_GENTLE); the elevation noise itself is flattened to COAST_NOISE.
const COAST_SHORE := 0.3
const COAST_STEEP := 1.6
const COAST_GENTLE := 0.35
const COAST_NOISE := 0.55

## Level arithmetic: WATER_LEVELS levels of water, LAND_LEVELS of land (levels 0..20). Ratios are snapped to
## 1/LEVEL_SNAP before rounding so every machine agrees on a level boundary.
const WATER_LEVELS := 5.0
const LAND_LEVELS := 21.0
const LEVEL_SNAP := 10000.0
const MESA_STEP := 3 # badlands levels are rounded down to a multiple of this

## Scattered features (see surface()): `rare` is a 0..1023 per-hex hash, so these are chances in 1024.
const CRATER_CHANCE_DRY := 16 # desert and badlands
const CRATER_CHANCE := 8
const CRATER_MAX_LEVEL := 14
const RUINS_DETAIL := 0.5 # detail noise above this on low open ground gives ruins
const RUINS_MAX_LEVEL := 6
const RUINS_BIOMES: Array[String] = ["temperate", "coastal", "desert", "badlands"]


## Per biome: [sea, deep, peak] in elevation-noise units. Noise below `sea` is water (5 levels deep at
## `deep` or lower); noise above `sea` rises to level 20 at `peak`.
const RELIEF := {
	"temperate": [-0.22, -0.62, 0.6],
	"forested_hills": [-0.4, -0.7, 0.6],
	"desert": [-0.58, -0.75, 0.55],
	"badlands": [-0.6, -0.75, 0.5],
	"alpine": [-0.45, -0.7, 0.5],
	"coastal": [-0.22, -0.62, 0.55],
}


## The elevation level (Terrain.MIN_LEVEL..MAX_LEVEL) of a hex.
static func level(biome: String, e: float, coast: float) -> int:
	if biome == "coastal":
		var base := (coast - COAST_SHORE) * COAST_STEEP if coast < COAST_SHORE else (coast - COAST_SHORE) * COAST_GENTLE
		e = e * COAST_NOISE + base
	var relief: Array = RELIEF.get(biome, RELIEF["temperate"])
	var sea: float = relief[0]
	var deep: float = relief[1]
	var peak: float = relief[2]
	# Values are snapped to 1/10000 before rounding down so GDScript (double) and C# (float) arithmetic
	# can never land on opposite sides of a level boundary.
	if e < sea:
		return -clampi(ceili(roundf((sea - e) / (sea - deep) * WATER_LEVELS * LEVEL_SNAP) / LEVEL_SNAP), 1, 5)
	var land := clampi(floori(roundf((e - sea) / (peak - sea) * LAND_LEVELS * LEVEL_SNAP) / LEVEL_SNAP), 0, 20)
	if biome == "badlands":
		land -= land % MESA_STEP # stepped mesas and terraces
	return land


## The level a river cuts into a hex (0 = no river here, -1 creek / ford, -2 river).
static func river(biome: String, land_level: int, r: float, f: float) -> int:
	if not RIVER_BIOMES.has(biome) or land_level < 0 or land_level > RIVER_MAX_LEVEL:
		return 0
	var a := absf(r)
	if a >= RIVER_EDGE:
		return 0
	if a < RIVER_CORE and f <= FORD_LEVEL:
		return -2
	return -1


static func is_valid(id: String) -> bool:
	return IDS.has(id)


## "random" (or anything unknown) becomes one of the real biomes, chosen by the seed.
static func resolve(id: String, seed_value: int) -> String:
	if REAL.has(id):
		return id
	return REAL[posmod(seed_value, REAL.size())]


## The ground type start areas are cleared to.
static func open_ground(biome: String) -> int:
	return Terrain.Type.SNOW if biome == "alpine" else Terrain.Type.PLAINS


## The surface terrain of a hex at `level` (water levels give shallows or deep water; rivers are set separately).
## m = moisture, d = detail, coast as in generate(), rare = 0..1023 per-hex hash for scattered craters.
static func surface(biome: String, level: int, m: float, d: float, coast: float, rare: int) -> int:
	var T := Terrain.Type
	if level < 0:
		return T.SHALLOWS if level == -1 else T.DEEP_WATER
	var t := _land(biome, level, m, d, coast)
	# Scattered features: craters anywhere, ruined settlements on low open ground.
	if rare < (CRATER_CHANCE_DRY if biome == "desert" or biome == "badlands" else CRATER_CHANCE) and level <= CRATER_MAX_LEVEL and t != T.CREVASSE:
		return T.CRATER
	if d > RUINS_DETAIL and level <= RUINS_MAX_LEVEL and (t == T.PLAINS or t == T.SCRUB or t == T.DESERT or t == T.BEACH):
		if RUINS_BIOMES.has(biome):
			return T.RUINS
	return t


static func _land(biome: String, level: int, m: float, d: float, coast: float) -> int:
	var T := Terrain.Type
	match biome:
		"forested_hills":
			if level >= 16:
				return T.RUBBLE
			if level <= 1 and m > 0.375:
				return T.SWAMP
			if m > -0.125:
				return T.FOREST
			if m > -0.375:
				return T.SCRUB
			return T.RUBBLE if level >= 10 else T.PLAINS
		"desert":
			if level >= 15:
				return T.RUBBLE
			if d > 0.375 and level <= 8:
				return T.SHIFTING_SAND
			if m > 0.25:
				return T.SCRUB
			if m > 0.0 and level <= 6:
				return T.PLAINS # hard-packed flats
			if level >= 10 and m < -0.25:
				return T.RUBBLE
			return T.DESERT
		"badlands":
			if level >= 14:
				return T.RUBBLE
			if level <= 2:
				return T.SCRUB if m > 0.25 else T.PLAINS # dry wash floors
			if d > 0.25:
				return T.RUBBLE
			return T.BADLANDS
		"alpine":
			if level >= 17:
				return T.RUBBLE if m < -0.125 else T.SNOW
			if level >= 6 and d > 0.375:
				return T.CREVASSE if d > 0.625 else T.ICE
			if level <= 4 and m > 0.25:
				return T.FOREST
			if level <= 6 and m > 0.0:
				return T.SCRUB
			return T.RUBBLE if level >= 12 and m < -0.25 else T.SNOW
		"coastal":
			if level <= 1 and coast < 0.4375:
				return T.BEACH
			if level >= 15:
				return T.RUBBLE
			if level <= 1 and m > 0.25:
				return T.SWAMP # marsh behind the beach
			if coast < 0.5625 and m > -0.125:
				return T.SCRUB # dune grass
			if m > 0.25:
				return T.FOREST
			return T.PLAINS
	# temperate
	if level >= 15:
		return T.RUBBLE
	if level <= 1 and m > 0.4375:
		return T.SWAMP
	if m > 0.25:
		return T.FOREST
	if m > 0.125:
		return T.SCRUB
	if level >= 9 and m < -0.25:
		return T.RUBBLE
	return T.PLAINS
