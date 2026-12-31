class_name Rules
extends RefCounted
## Shared constants and unit conversions for the Hardwar rules. The rulebook measures in
## inches; the hex map is in meters, so one hex is INCHES_PER_HEX inches. The rulebook's scale is
## 1 inch = about 6.4 m, so a 7.5 m hex is close enough to 1 inch (the move rules and units.json
## also treat 1 hex as 1 inch). Change this one constant to rescale ranges and foliage depth.

const INCHES_PER_HEX := 1.0
const METERS_PER_INCH := 7.5 / INCHES_PER_HEX
const ACTION_TOKENS := 2
const FOLIAGE_HEIGHT_M := 4.0 # meters above a forest hex's top that its foliage reaches
const FOLIAGE_BLOCK_INCHES := 6 # this much foliage along a line of sight blocks it completely
const CHARGE_BONUS_INCHES := 4 # +1 Class per full 4" moved in a Charge
const WATER_EXPLODE_AT := 11

enum Mode { CAUTIOUS, PATROL, RAPID }

const MODE_NAMES := ["Cautious", "Patrol", "Rapid"]


## Movement allowance multiplier of a mode: Cautious M, Patrol 2xM, Rapid 3xM.
static func mode_multiplier(mode: int) -> int:
	return mode + 1


## Whole hexes that `inches` of movement buys.
static func inches_to_hexes(inches: int) -> int:
	return maxi(int(floor(inches / INCHES_PER_HEX + 0.0001)), 0)


## Range between two bases, in whole inches (rounded up). Adjacent hexes are in base contact.
static func range_inches(hex_distance: int) -> int:
	return int(ceil(maxi(hex_distance - 1, 0) * INCHES_PER_HEX - 0.0001))


static func meters_to_inches(meters: float) -> int:
	return int(ceil(maxf(meters, 0.0) / METERS_PER_INCH - 0.0001))


## True when `to` lies inside a frontal arc of `arc_degrees` centred on `forward` (flat XZ test).
static func in_arc(forward: Vector3, from: Vector3, to: Vector3, arc_degrees: float) -> bool:
	if arc_degrees >= 360.0:
		return true
	var f := Vector2(forward.x, forward.z)
	var direction := Vector2(to.x - from.x, to.z - from.z)
	if f.length() < 0.001 or direction.length() < 0.001:
		return true
	return rad_to_deg(f.angle_to(direction)) <= arc_degrees * 0.5 + 0.01 and rad_to_deg(f.angle_to(direction)) >= -arc_degrees * 0.5 - 0.01
