extends GdUnitTestSuite
## Moves a unit around a corner and back across the +/-PI seam and checks its heading.


func test_turning_across_the_pi_seam_never_spins_the_long_way() -> void:
	var holder: Node3D = auto_free(Node3D.new())
	add_child(holder)
	var unit := Node3D.new()
	unit.set_script(load("res://game/units/unit.gd"))
	holder.add_child(unit)
	unit.setup(UnitDB.ids()[0], 0, Vector2i.ZERO)
	unit.rotation.y = 3.0 # just under PI
	# Leg 1: toward -X (yaw -PI/2), leg 2: toward -Z (yaw PI). From 3.0 the short way to PI is +0.14 rad.
	var points: Array[Vector3] = [Vector3(-3, 0, 0), Vector3(-3, 0, -3)]
	var samples: Array[float] = []
	var timer := Timer.new()
	timer.wait_time = 0.03
	timer.timeout.connect(func() -> void: samples.append(unit.rotation.y))
	holder.add_child(timer)
	timer.start()
	await unit.move_along(points)
	timer.stop()
	var max_step := 0.0
	for i in range(1, samples.size()):
		max_step = maxf(max_step, absf(angle_difference(samples[i - 1], samples[i])))
	assert_float(absf(angle_difference(unit.rotation.y, PI))).override_failure_message("the unit ends facing its last leg").is_less(0.01)
	assert_float(unit.position.distance_to(Vector3(-3, 0, -3))).override_failure_message("the unit ends at the last point").is_less(0.05)
	assert_float(max_step).override_failure_message("never spins the long way (largest jump under 1.5 rad)").is_less(1.5)
	assert_int(samples.size()).override_failure_message("enough samples were taken to see the turn").is_greater_equal(5)
	assert_float(unit.forward().distance_to(Vector3(0, 0, -1))).override_failure_message("forward() points along the last leg").is_less(0.05)
