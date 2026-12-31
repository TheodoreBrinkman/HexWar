class_name Dice
extends RefCounted
## D12 mechanics from the Hardwar core rules.
##   - Augment Dice: every natural 12 (11 or 12 in water) adds another die to its pool.
##   - Opposed rolls: equal results in the attack and defence pools cancel each other out,
##     and a cancelled 12 never produces an Augment Die.
##   - Hit grouping: the remaining attack dice are split into groups whose sum meets the
##     threshold; each group is one hit, and a group holding a twin pair is a critical hit.

const SIDES := 12
const MAX_EXACT := 11 # largest pool searched exhaustively for the best grouping


static func roll(count: int, rng: RandomNumberGenerator) -> Array[int]:
	var out: Array[int] = []
	for i in maxi(count, 0):
		out.append(rng.randi_range(1, SIDES))
	return out


## Rolls `attack_count` and `defence_count` dice and resolves them against each other.
static func opposed(attack_count: int, defence_count: int, rng: RandomNumberGenerator, explode_at: int = SIDES) -> Dictionary:
	return resolve(roll(attack_count, rng), roll(defence_count, rng), rng, explode_at)


## Resolves two already-rolled pools: cancel equal results, roll Augment Dice for the 12s that
## survive, cancel again, and repeat until no uncancelled 12 is left without its Augment Die.
## Returns {attack_rolled, defence_rolled (every die rolled, Augment Dice included, in order),
## attack, defence (what is left after cancelling, highest first), cancelled (pairs removed)}.
static func resolve(attack_start: Array[int], defence_start: Array[int], rng: RandomNumberGenerator, explode_at: int = SIDES) -> Dictionary:
	var attack_rolled: Array[int] = attack_start.duplicate()
	var defence_rolled: Array[int] = defence_start.duplicate()
	# Live pools hold Vector2i(value, augmented): augmented is 1 once the die has produced its Augment Die.
	var a: Array[Vector2i] = []
	var d: Array[Vector2i] = []
	for v in attack_start:
		a.append(Vector2i(v, 0))
	for v in defence_start:
		d.append(Vector2i(v, 0))
	var cancelled := 0
	for _i in 100: # safety bound; a pool ends long before this
		cancelled += _cancel(a, d)
		var extra_a := _mark_exploding(a, explode_at)
		var extra_d := _mark_exploding(d, explode_at)
		if extra_a == 0 and extra_d == 0:
			break
		for _k in extra_a:
			var v := rng.randi_range(1, SIDES)
			a.append(Vector2i(v, 0))
			attack_rolled.append(v)
		for _k in extra_d:
			var v := rng.randi_range(1, SIDES)
			d.append(Vector2i(v, 0))
			defence_rolled.append(v)
	return {
		"attack_rolled": attack_rolled,
		"defence_rolled": defence_rolled,
		"attack": _values(a),
		"defence": _values(d),
		"cancelled": cancelled,
	}


## Splits `dice` into groups that each reach `threshold`; returns the split with the most hits,
## and among those the most criticals.
## {hits, crits, groups: [{dice, sum, crit}], unused: [dice left over]}
static func best_groups(dice: Array, threshold: int) -> Dictionary:
	threshold = maxi(threshold, 1)
	var vals: Array = []
	for v in dice:
		vals.append(int(v))
	vals.sort()
	vals.reverse()
	var dropped: Array = []
	if vals.size() > MAX_EXACT:
		dropped = vals.slice(MAX_EXACT) # the lowest dice rarely matter; keeps the search small
		vals = vals.slice(0, MAX_EXACT)
	var n := vals.size()
	var sums := PackedInt32Array()
	sums.resize(1 << n)
	var pairs := PackedByteArray()
	pairs.resize(1 << n)
	for mask in range(1, 1 << n):
		var low := _low_index(mask)
		var prev: int = mask & (mask - 1)
		sums[mask] = sums[prev] + int(vals[low])
		var pair := pairs[prev] == 1
		if not pair:
			for j in n:
				if (prev >> j) & 1 == 1 and vals[j] == vals[low]:
					pair = true
					break
		pairs[mask] = 1 if pair else 0
	var memo := {0: 0}
	var choice := {}
	var full := (1 << n) - 1
	_solve(full, vals, sums, pairs, threshold, memo, choice)

	var groups: Array = []
	var unused: Array = dropped.duplicate()
	var crits := 0
	var mask := full
	while mask != 0:
		var g: int = choice[mask]
		if g == 0:
			var low := _low_index(mask)
			unused.append(vals[low])
			mask &= ~(1 << low)
		else:
			var members: Array = []
			for j in n:
				if (g >> j) & 1 == 1:
					members.append(vals[j])
			var is_crit := pairs[g] == 1
			if is_crit:
				crits += 1
			groups.append({"dice": members, "sum": sums[g], "crit": is_crit})
			mask &= ~g
	unused.sort()
	unused.reverse()
	return {"hits": groups.size(), "crits": crits, "groups": groups, "unused": unused}


# --- internals -------------------------------------------------------------------------
static func _solve(mask: int, vals: Array, sums: PackedInt32Array, pairs: PackedByteArray, threshold: int, memo: Dictionary, choice: Dictionary) -> int:
	if memo.has(mask):
		return memo[mask]
	var low := _low_index(mask)
	var bit := 1 << low
	var rest := mask & ~bit
	var best := _solve(rest, vals, sums, pairs, threshold, memo, choice) # the lowest die stays unused
	var best_group := 0
	var s := rest
	while true:
		var group := s | bit
		if sums[group] >= threshold:
			var is_pair := pairs[group] == 1
			# Dice are sorted high to low, so the highest index is the group's smallest die.
			# A group with a spare die is only worth keeping when the spare completes a twin pair.
			var minimal: bool = sums[group] - int(vals[_high_index(group)]) < threshold
			if minimal or is_pair:
				var score := 1000 + (1 if is_pair else 0) + _solve(mask & ~group, vals, sums, pairs, threshold, memo, choice)
				if score > best:
					best = score
					best_group = group
		if s == 0:
			break
		s = (s - 1) & rest
	memo[mask] = best
	choice[mask] = best_group
	return best


static func _low_index(mask: int) -> int:
	var i := 0
	while (mask >> i) & 1 == 0:
		i += 1
	return i


static func _high_index(mask: int) -> int:
	var i := 0
	var m := mask
	while m > 1:
		m >>= 1
		i += 1
	return i


## Removes matching values from both pools (one die from each per match); returns the matches.
static func _cancel(a: Array[Vector2i], d: Array[Vector2i]) -> int:
	var removed := 0
	var i := 0
	while i < a.size():
		var match_at := -1
		for j in d.size():
			if d[j].x == a[i].x:
				match_at = j
				break
		if match_at >= 0:
			a.remove_at(i)
			d.remove_at(match_at)
			removed += 1
		else:
			i += 1
	return removed


## Flags every exploding die that has not produced its Augment Die yet; returns how many there were.
static func _mark_exploding(pool: Array[Vector2i], explode_at: int) -> int:
	var count := 0
	for i in pool.size():
		if pool[i].x >= explode_at and pool[i].y == 0:
			pool[i] = Vector2i(pool[i].x, 1)
			count += 1
	return count


static func _values(pool: Array[Vector2i]) -> Array[int]:
	var out: Array[int] = []
	for die in pool:
		out.append(die.x)
	out.sort()
	out.reverse()
	return out
