class_name UnderstudyMath
extends RefCounted
## Math that gives the same bits on every machine, for strict-mode games (see the README, "Strict mode").
##
## Why: Godot's sin, cos, atan2, pow and exp call the C library, whose last bits differ between Windows, Linux,
## macOS and CPU types. Engine vector methods that multiply and add in one step (dot, length, normalized, cross,
## lerp, distance_to, rotations) may be compiled into a fused multiply-add on some CPUs (common on ARM) and not on
## others, which also changes the last bits. One differing bit in one tick grows into a different match.
##
## These functions use only + - * / on 64-bit floats (GDScript evaluates them one operation at a time, so nothing is
## fused) and floor, which is exact. sqrt is correctly rounded on every IEEE machine, so Godot's own sqrt is safe.
## Accuracy: within about 1e-15 of the built-ins (tests/unit_tests.gd measures it).
## Tested identical on Windows and Linux (x86-64). ARM is untested: run the replay tool there before relying on it.

const PI_D := 3.141592653589793
const HALF_PI := 1.5707963267948966
const TWO_PI := 6.283185307179586
const QUARTER_PI := 0.7853981633974483


## sin(x), the same bits everywhere.
static func dsin(x: float) -> float:
	var r := _reduce(x)
	return _sin_oct(r[0], r[1])


## cos(x), the same bits everywhere.
static func dcos(x: float) -> float:
	var r := _reduce(x)
	return _sin_oct(r[0], r[1] + 1)


## atan2(y, x), the same bits everywhere; in -PI..PI like the built-in.
static func datan2(y: float, x: float) -> float:
	if x == 0.0 and y == 0.0:
		return 0.0
	var ax := absf(x)
	var ay := absf(y)
	var swap := ay > ax
	var t := (ax / ay) if swap else (ay / ax)  # 0..1
	var a := _atan01(t)
	if swap:
		a = HALF_PI - a
	if x < 0.0:
		a = PI_D - a
	return -a if y < 0.0 else a


## Godot's sqrt is correctly rounded on every IEEE machine; here so strict code can use one namespace.
static func dsqrt(x: float) -> float:
	return sqrt(x)


## Length of (x, y) with the same bits everywhere (unlike Vector2.length(), which may fuse x*x + y*y on some CPUs).
static func dlength(x: float, y: float) -> float:
	var xx := x * x
	var yy := y * y
	return sqrt(xx + yy)


# x = k * (PI/2) + r with r in [-PI/4, PI/4]; returns [r, k mod 4].
static func _reduce(x: float) -> Array:
	var k := floorf(x / HALF_PI + 0.5)
	# PI/2 split in two parts so k * PI/2 is subtracted with little rounding (Cody-Waite).
	var r := (x - k * 1.5707963267341256) - k * 6.077100506506192e-11
	var q := int(posmod(int(k), 4))
	return [r, q]


static func _sin_oct(r: float, q: int) -> float:
	match q % 4:
		0:
			return _sin_poly(r)
		1:
			return _cos_poly(r)
		2:
			return -_sin_poly(r)
		_:
			return -_cos_poly(r)


# Taylor series to degree 17 / 18 on [-PI/4, PI/4], Horner form.
static func _sin_poly(r: float) -> float:
	var z := r * r
	return r * (1.0 + z * (-1.0 / 6.0 + z * (1.0 / 120.0 + z * (-1.0 / 5040.0 + z * (1.0 / 362880.0
		+ z * (-1.0 / 39916800.0 + z * (1.0 / 6227020800.0 + z * (-1.0 / 1307674368000.0
		+ z * (1.0 / 355687428096000.0)))))))))


static func _cos_poly(r: float) -> float:
	var z := r * r
	return 1.0 + z * (-0.5 + z * (1.0 / 24.0 + z * (-1.0 / 720.0 + z * (1.0 / 40320.0 + z * (-1.0 / 3628800.0
		+ z * (1.0 / 479001600.0 + z * (-1.0 / 87178291200.0 + z * (1.0 / 20922789888000.0))))))))


# atan(t) for t in [0, 1]: halve the angle twice (atan(t) = 2 atan(t / (1 + sqrt(1 + t^2)))), then a series.
static func _atan01(t: float) -> float:
	var u := t / (1.0 + sqrt(1.0 + t * t))
	u = u / (1.0 + sqrt(1.0 + u * u))  # u <= tan(PI/16) ~ 0.199
	var z := u * u
	var s := u * (1.0 + z * (-1.0 / 3.0 + z * (1.0 / 5.0 + z * (-1.0 / 7.0 + z * (1.0 / 9.0 + z * (-1.0 / 11.0
		+ z * (1.0 / 13.0 + z * (-1.0 / 15.0 + z * (1.0 / 17.0 + z * (-1.0 / 19.0 + z * (1.0 / 21.0)))))))))))
	return 4.0 * s
