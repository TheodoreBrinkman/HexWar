class_name BattleEnv
extends RefCounted
## Optional Environmental Conditions (rulebook p.75-76) and Off-World Environments (p.77) for a battle. The active
## setup lives in static variables, set by Battle from the replicated rules (see SceneRouter.setup.environment), so every
## rules function sees the same environment on every machine.
##
## Config dictionary: {"conditions": Array[String] (up to MAX_CONDITIONS ids from CONDITIONS),
##                     "atmosphere": String ("" or an id from ATMOSPHERES), "gravity": String ("", "low_gravity"
##                     or "high_gravity")}.
##
## Implemented in the rules code: terrain grade changes (extreme temperatures, particle storm, gale, EMI for flyers),
## extra cover (EMI +2, particle storm +3), no Rapid moves in high gravity, flyers grounded in a near-vacuum, hazard
## tests (gale, corrosive atmosphere). The remaining effects are exposed here as queries for combat and the UI
## (firepower_multiplier, defence_modifier, weapon_modifier, ...).

const MAX_CONDITIONS := 3

const CONDITIONS := {
	"emi": {"label": "Electromagnetic interference", "text": "+2 Cover to all elements; airborne aircraft treat the air as Difficult; Ion Cannons attack the closest target; Strategic Assets unavailable."},
	"extreme_temperature": {"label": "Extreme temperatures", "text": "Ground elements treat all terrain as one mobility grade more difficult."},
	"gale": {"label": "Gale", "text": "Aircraft and Hovercraft crash after their first Move action; all others move as in Treacherous terrain; Firepower is halved (rounded up); only HQ and HR Assets."},
	"irradiated": {"label": "Irradiated environment", "text": "-1 D to all Defence rolls; all 12 EW frequencies are attacked by an Interference token every turn."},
	"particle_storm": {"label": "Particle storm", "text": "Elements move as in Rough terrain; +3 Cover from Shooting attacks; airborne aircraft move as in Hazardous terrain; only HQ and HR Assets."},
}
const CONDITION_IDS: Array[String] = ["emi", "extreme_temperature", "gale", "irradiated", "particle_storm"]

const ATMOSPHERES := {
	"thin_atmosphere": {"label": "Thin atmosphere", "text": "Aircraft without Orbital Entry make only one Move-related action per turn; pressurised buildings are Destroyed when Breached."},
	"near_vacuum": {"label": "Near-vacuum", "text": "Aircraft without Orbital Entry cannot be used; buildings at A0 are Breached and Exploding; no fires."},
	"thick_atmosphere": {"label": "Thick atmosphere", "text": "Laser, Ion Cannon, EMP and Spotter are -1 F; Sonic Cannon +1 F; fixed-wing aircraft take off and land at Patrol distance."},
	"corrosive": {"label": "Corrosive environment", "text": "Every turn each element makes a Dangerous terrain test (as if it moved 1 inch) before its first Action Token."},
}
const ATMOSPHERE_IDS: Array[String] = ["thin_atmosphere", "near_vacuum", "thick_atmosphere", "corrosive"]

const GRAVITIES := {
	"low_gravity": {"label": "Low gravity", "text": "All non-aircraft count as Rapid but must move the full distance; Crashing tests -1; aircraft stay airborne at M below C."},
	"high_gravity": {"label": "High gravity", "text": "No Rapid moves; Crashing tests +1; aircraft lose flight at M equal to C+1."},
}
const GRAVITY_IDS: Array[String] = ["low_gravity", "high_gravity"]

## Hover heights from this up are aircraft (omnidirectional VTOLs).
const FLYER_HEIGHT := 4.0

static var conditions: Array[String] = []
static var atmosphere := ""
static var gravity := ""


## Cleans up a config from the network or the UI.
static func sanitize(config: Dictionary) -> Dictionary:
	var list: Array[String] = []
	var raw: Variant = config.get("conditions", [])
	if typeof(raw) == TYPE_ARRAY:
		for id: Variant in raw:
			var key := str(id)
			if CONDITION_IDS.has(key) and not list.has(key) and list.size() < MAX_CONDITIONS:
				list.append(key)
	var atmo := str(config.get("atmosphere", ""))
	var grav := str(config.get("gravity", ""))
	return {
		"conditions": list,
		"atmosphere": atmo if ATMOSPHERE_IDS.has(atmo) else "",
		"gravity": grav if GRAVITY_IDS.has(grav) else "",
	}


## The config as one short string (\"emi,gale|thin_atmosphere|low_gravity\"; \"||\" = a normal Earth battlefield),
## the form that travels in the lobby rules and SceneRouter.setup.environment.
static func encode(config: Dictionary) -> String:
	var clean := sanitize(config)
	return "%s|%s|%s" % [",".join(clean["conditions"]), clean["atmosphere"], clean["gravity"]]


static func decode(text: String) -> Dictionary:
	var parts := text.split("|")
	var list: Array = []
	if parts.size() > 0:
		for id in parts[0].split(",", false):
			list.append(id)
	return sanitize({
		"conditions": list,
		"atmosphere": parts[1] if parts.size() > 1 else "",
		"gravity": parts[2] if parts.size() > 2 else "",
	})


static func configure(config: Dictionary) -> void:
	var clean := sanitize(config)
	conditions.assign(clean["conditions"])
	atmosphere = clean["atmosphere"]
	gravity = clean["gravity"]


static func to_dict() -> Dictionary:
	return {"conditions": conditions.duplicate(), "atmosphere": atmosphere, "gravity": gravity}


static func is_default() -> bool:
	return conditions.is_empty() and atmosphere == "" and gravity == ""


static func has(id: String) -> bool:
	return conditions.has(id) or atmosphere == id or gravity == id


## Short text for the battle UI, e.g. "Gale, Low gravity"; empty on a normal Earth battlefield.
static func summary() -> String:
	var parts: Array[String] = []
	for id in conditions:
		parts.append(CONDITIONS[id]["label"])
	if atmosphere != "":
		parts.append(ATMOSPHERES[atmosphere]["label"])
	if gravity != "":
		parts.append(GRAVITIES[gravity]["label"])
	return ", ".join(parts)


static func is_flyer(movement_profile: Dictionary) -> bool:
	return float(movement_profile.get("hover_height", 0.0)) >= FLYER_HEIGHT


## A terrain grade (0 impassable .. 3 Difficult) after the environment's effect on movement.
static func adjust_grade(grade: int, flyer: bool) -> int:
	if grade <= 0:
		return grade
	if flyer:
		if atmosphere == "near_vacuum":
			return 0 # aircraft cannot be used at all
		if conditions.has("emi") or conditions.has("particle_storm"):
			return 3 # the air is Difficult (EMI) / Hazardous (particle storm)
		return grade
	if conditions.has("particle_storm"):
		grade = maxi(grade, 2)
	if conditions.has("gale"):
		grade = maxi(grade, 2) # Treacherous movement; see hazard_for_move()
	if conditions.has("extreme_temperature"):
		grade = mini(grade + 1, 3)
	return grade


static func allows_rapid() -> bool:
	return gravity != "high_gravity"


## Extra Cover (range added to attacks) every element gets.
static func cover_bonus() -> int:
	return (2 if conditions.has("emi") else 0) + (3 if conditions.has("particle_storm") else 0)


## Multiplier on Firepower (Gale halves it, rounded up by the caller).
static func firepower_multiplier() -> float:
	return 0.5 if conditions.has("gale") else 1.0


## Modifier added to every Defence roll (irradiated: -1 D).
static func defence_modifier() -> int:
	return -1 if conditions.has("irradiated") else 0


## Strength modifier of a weapon type ("laser", "ion", "emp", "spotter", "sonic") in a thick atmosphere.
static func weapon_modifier(weapon: String) -> int:
	if atmosphere == "thick_atmosphere":
		if weapon in ["laser", "ion", "emp", "spotter"]:
			return -1
		if weapon == "sonic":
			return 1
	return 0


static func crash_modifier() -> int:
	return -1 if gravity == "low_gravity" else (1 if gravity == "high_gravity" else 0)


static func assets_restricted() -> bool:
	return conditions.has("emi") or conditions.has("gale") or conditions.has("particle_storm")
