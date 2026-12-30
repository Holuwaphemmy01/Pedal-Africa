class_name RivalBike
extends AnimatableBody3D
## AI rival cyclist following RoutePath with archetype pacing, corner leaning,
## animated pedaling legs, and traffic/rival overtaking inside ±5.8 m bounds.

enum Archetype {
	AGGRESSIVE,
	ENDURANCE,
	TACTICAL,
	SPRINTER,
}

@export var racer_name: String = "Rival"
@export var archetype: Archetype = Archetype.ENDURANCE
@export var jersey_color: Color = Color(0.85, 0.18, 0.18, 1.0)
@export var accent_color: Color = Color(0.95, 0.95, 0.95, 1.0)
@export var helmet_color: Color = Color(0.14, 0.15, 0.17, 1.0)
@export var base_lane_offset: float = -2.2
@export var start_distance: float = 6.0
@export var max_lane_offset: float = 5.5
@export var difficulty_scale: float = 1.0

@export var route_path_node: NodePath = NodePath("../RoutePath")

const LOOKAHEAD_METERS: float = 45.0
const LATERAL_SHIFT_SPEED: float = 4.5
const EMERGENCY_SHOVE_SPEED: float = 9.0

var current_distance: float = 0.0
var current_lane: float = 0.0
var current_speed: float = 0.0
var has_finished: bool = false
var finish_time: float = 0.0
var race_locked: bool = false

var _curve: Curve3D = null
var _baked_len: float = 1800.0
var _target_lane: float = 0.0
var _lean_angle_deg: float = 0.0
var _pedal_phase: float = 0.0
var _finish_runoff_target: float = 18.0
var _cached_rival_nodes: Array[Node] = []
var _traffic_manager: AdjacentTraffic = null

@onready var bike_visuals: Node3D = $BikeVisuals
@onready var torso_pivot: Node3D = $BikeVisuals/RiderBody/TorsoPivot
@onready var head_pivot: Node3D = $BikeVisuals/RiderBody/TorsoPivot/HeadPivot
@onready var lumbar_mesh: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/Lumbar
@onready var chest_mesh: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/ChestShoulders
@onready var collar_mesh: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/CollarTrim
@onready var stripe_mesh: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/RacingStripe
@onready var pocket_l: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/PocketLeft
@onready var pocket_c: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/PocketCenter
@onready var pocket_r: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/PocketRight
@onready var shoulder_l: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/ShoulderL
@onready var shoulder_r: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/ShoulderR
@onready var left_arm_mesh: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/UpperArmL
@onready var right_arm_mesh: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/UpperArmR
@onready var cuff_l: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/SleeveCuffL
@onready var cuff_r: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/SleeveCuffR
@onready var helmet_mesh: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/HeadPivot/HelmetDome
@onready var helmet_stripe: MeshInstance3D = $BikeVisuals/RiderBody/TorsoPivot/HeadPivot/HelmetStripe
@onready var left_leg_pivot: Node3D = $BikeVisuals/RiderBody/LeftLegPivot
@onready var left_knee_pivot: Node3D = $BikeVisuals/RiderBody/LeftLegPivot/LeftKneePivot
@onready var bib_band_l: MeshInstance3D = $BikeVisuals/RiderBody/LeftLegPivot/BibBand
@onready var sock_l: MeshInstance3D = $BikeVisuals/RiderBody/LeftLegPivot/LeftKneePivot/Sock
@onready var cleat_l: MeshInstance3D = $BikeVisuals/RiderBody/LeftLegPivot/LeftKneePivot/Cleat
@onready var right_leg_pivot: Node3D = $BikeVisuals/RiderBody/RightLegPivot
@onready var right_knee_pivot: Node3D = $BikeVisuals/RiderBody/RightLegPivot/RightKneePivot
@onready var bib_band_r: MeshInstance3D = $BikeVisuals/RiderBody/RightLegPivot/BibBand
@onready var sock_r: MeshInstance3D = $BikeVisuals/RiderBody/RightLegPivot/RightKneePivot/Sock
@onready var cleat_r: MeshInstance3D = $BikeVisuals/RiderBody/RightLegPivot/RightKneePivot/Cleat

var _head_base_pitch: float = 0.21


func _ready() -> void:
	sync_to_physics = true
	add_to_group("rivals")
	if head_pivot:
		_head_base_pitch = head_pivot.rotation.x
	_apply_kit_colors()
	_resolve_route_path()
	_finish_runoff_target = _baked_len + 14.0 + absf(base_lane_offset) * 2.5
	reset_rival()


func _apply_kit_colors() -> void:
	var jersey_mat := StandardMaterial3D.new()
	jersey_mat.albedo_color = jersey_color
	jersey_mat.roughness = 0.80

	var accent_mat := StandardMaterial3D.new()
	accent_mat.albedo_color = accent_color
	accent_mat.roughness = 0.78

	var helmet_mat := StandardMaterial3D.new()
	helmet_mat.albedo_color = helmet_color
	helmet_mat.roughness = 0.34
	helmet_mat.metallic = 0.12

	for m: MeshInstance3D in [lumbar_mesh, chest_mesh, shoulder_l, shoulder_r, left_arm_mesh, right_arm_mesh]:
		if m:
			m.material_override = jersey_mat
	for m: MeshInstance3D in [collar_mesh, stripe_mesh, pocket_l, pocket_c, pocket_r, cuff_l, cuff_r, bib_band_l, bib_band_r, helmet_stripe, sock_l, sock_r, cleat_l, cleat_r]:
		if m:
			m.material_override = accent_mat
	if helmet_mesh:
		helmet_mesh.material_override = helmet_mat


func _resolve_route_path() -> void:
	var path_node := get_node_or_null(route_path_node) as Path3D
	if path_node and path_node.curve:
		_curve = path_node.curve
		_baked_len = maxf(10.0, _curve.get_baked_length())


func set_route_path(path: Path3D) -> void:
	if path and path.curve:
		_curve = path.curve
		_baked_len = maxf(10.0, _curve.get_baked_length())
		_finish_runoff_target = _baked_len + 14.0 + absf(base_lane_offset) * 2.5


func set_traffic_manager(tm: AdjacentTraffic) -> void:
	_traffic_manager = tm


func set_race_locked(locked: bool) -> void:
	race_locked = locked
	if locked:
		current_speed = 0.0


func reset_rival() -> void:
	current_distance = start_distance
	current_lane = clampf(base_lane_offset, -max_lane_offset, max_lane_offset)
	_target_lane = current_lane
	current_speed = 0.0
	has_finished = false
	finish_time = 0.0
	race_locked = false
	_lean_angle_deg = 0.0
	_pedal_phase = start_distance * 0.7
	if bike_visuals:
		bike_visuals.rotation = Vector3.ZERO
	if torso_pivot:
		torso_pivot.rotation.x = 0.0
	if head_pivot:
		head_pivot.rotation.x = _head_base_pitch
	_place_on_track(0.0, 0.0)


func _physics_process(delta: float) -> void:
	if get_tree().paused or not _curve or race_locked:
		return

	if _cached_rival_nodes.is_empty():
		_cached_rival_nodes = get_tree().get_nodes_in_group("rivals")
	if not _traffic_manager:
		_traffic_manager = get_node_or_null("../../Track/AdjacentTraffic") as AdjacentTraffic

	var frame := _sample_frame(current_distance)
	var fwd: Vector3 = frame.fwd
	var right: Vector3 = frame.right

	# Look ahead for corner curvature so rivals dip speed slightly on tight bends
	var ahead_frame := _sample_frame(minf(_baked_len, current_distance + 12.0))
	var ahead_fwd: Vector3 = ahead_frame.fwd
	var turn_cross_y: float = fwd.cross(ahead_fwd).y
	var corner_dip: float = 1.0 - clampf(absf(turn_cross_y) * 0.45, 0.0, 0.11)

	var target_speed: float = _compute_target_speed() * corner_dip

	# 3-Layer Anti-Clip Obstacle Avoidance (45m lookahead, bumper braking, emergency anti-overlap)
	var avoid_info: Dictionary = _evaluate_traffic_and_rival_avoidance(frame.pos, fwd, right, target_speed)
	_target_lane = float(avoid_info.target_lane)
	target_speed = float(avoid_info.capped_speed)
	var hard_braking: bool = bool(avoid_info.hard_braking)
	var emergency_shove: bool = bool(avoid_info.emergency_shove)
	var max_safe_dist: float = float(avoid_info.max_safe_dist)

	var accel: float = 8.5 if target_speed > current_speed else (18.0 if hard_braking else 5.5)
	if has_finished:
		accel = 5.0
	current_speed = move_toward(current_speed, target_speed, accel * delta)
	if emergency_shove:
		current_speed = minf(current_speed, target_speed)

	current_distance += current_speed * delta
	if max_safe_dist >= 0.0 and current_distance > max_safe_dist:
		current_distance = max_safe_dist
	if current_distance >= _baked_len and not has_finished:
		has_finished = true

	var prev_lane: float = current_lane
	var lat_spd: float = EMERGENCY_SHOVE_SPEED if emergency_shove else LATERAL_SHIFT_SPEED
	current_lane = move_toward(current_lane, _target_lane, lat_spd * delta)
	current_lane = clampf(current_lane, -max_lane_offset, max_lane_offset)
	var lane_vel: float = (current_lane - prev_lane) / maxf(0.001, delta)

	# Compute corner curvature lean + lane-shift lean
	var curve_lean_deg: float = clampf(turn_cross_y * 78.0, -20.0, 20.0)
	var lane_lean_deg: float = clampf(-lane_vel * 3.2, -12.0, 12.0)
	var target_lean: float = clampf(curve_lean_deg + lane_lean_deg, -22.0, 22.0)
	_lean_angle_deg = move_toward(_lean_angle_deg, target_lean, 95.0 * delta)

	# Re-sample updated distance cleanly
	var final_frame := _sample_frame(current_distance)
	_place_on_track(delta, lane_vel, final_frame)


func _compute_target_speed() -> float:
	if has_finished:
		return 6.0 if current_distance < _finish_runoff_target else 0.0

	var base_spd: float = 13.6
	var dist_m: float = clampf(current_distance, 0.0, _baked_len)
	var scale_ratio: float = _baked_len / 1800.0

	match archetype:
		Archetype.AGGRESSIVE:
			# 14.8 m/s (0-500m) -> 13.2 m/s (500-1350m) -> 11.8 m/s (final 450m)
			var d1: float = 500.0 * scale_ratio
			var d2: float = 1350.0 * scale_ratio
			if dist_m <= d1:
				base_spd = 14.8
			elif dist_m <= d2:
				var settle_t: float = clampf((dist_m - d1) / maxf(1.0, 120.0 * scale_ratio), 0.0, 1.0)
				base_spd = lerpf(14.8, 13.2, settle_t)
			else:
				var fade_t: float = clampf((dist_m - d2) / maxf(1.0, _baked_len - d2), 0.0, 1.0)
				base_spd = lerpf(13.2, 11.8, fade_t)

		Archetype.ENDURANCE:
			# 13.6 m/s steady across all 1,800 m
			base_spd = 13.6

		Archetype.TACTICAL:
			# 13.1 m/s (0-1200m) -> 14.3 m/s (final 600m)
			var d_kick: float = 1200.0 * scale_ratio
			if dist_m <= d_kick:
				base_spd = 13.1
			else:
				var push_t: float = clampf((dist_m - d_kick) / maxf(1.0, 100.0 * scale_ratio), 0.0, 1.0)
				base_spd = lerpf(13.1, 14.3, push_t)
			var lead_spd: float = _find_nearby_lead_speed()
			if lead_spd > base_spd:
				base_spd = minf(base_spd + 0.45, lerpf(base_spd, lead_spd, 0.5))

		Archetype.SPRINTER:
			# 12.6 m/s (0-1350m) -> 15.8 m/s (final 450m)
			var d_sprint: float = 1350.0 * scale_ratio
			if dist_m <= d_sprint:
				base_spd = 12.6
			else:
				var kick_t: float = clampf((dist_m - d_sprint) / maxf(1.0, 140.0 * scale_ratio), 0.0, 1.0)
				base_spd = lerpf(12.6, 15.8, kick_t)

	return base_spd * clampf(difficulty_scale, 0.6, 1.5)


func _find_nearby_lead_speed() -> float:
	var best_spd: float = 0.0
	var list: Array[Node] = _cached_rival_nodes if not _cached_rival_nodes.is_empty() else get_tree().get_nodes_in_group("rivals")
	for node in list:
		if not is_instance_valid(node) or node == self or not (node is RivalBike):
			continue
		var other := node as RivalBike
		var gap: float = other.current_distance - current_distance
		if gap > 3.0 and gap < 25.0:
			best_spd = maxf(best_spd, other.current_speed)
	return best_spd


func _evaluate_traffic_and_rival_avoidance(
	my_pos: Vector3,
	fwd: Vector3,
	right: Vector3,
	desired_speed: float
) -> Dictionary:
	var desired_lane: float = clampf(base_lane_offset, -max_lane_offset, max_lane_offset)
	var capped_speed: float = desired_speed
	var hard_braking: bool = false
	var emergency_shove: bool = false
	var max_safe_dist: float = -1.0

	var obstacles: Array[Dictionary] = _traffic_manager.get_obstacle_bounds() if _traffic_manager else []
	var closest_blocking: Dictionary = {}
	var closest_rear_gap: float = LOOKAHEAD_METERS + 1.0

	for ob in obstacles:
		var ob_off: float = float(ob.offset)
		var ob_lane: float = float(ob.lane)
		var ob_spd: float = float(ob.speed)
		var ob_hl: float = float(ob.half_length)
		var ob_hw: float = float(ob.half_width)
		var veh_rear: float = ob_off - ob_hl
		var veh_front: float = ob_off + ob_hl
		var rear_gap: float = veh_rear - current_distance
		var lane_diff: float = absf(current_lane - ob_lane)

		# Layer 3: Emergency Anti-Overlap Safety (never enter or disappear inside a bus mesh)
		if current_distance >= veh_rear - 0.6 and current_distance <= veh_front + 0.6 and lane_diff < ob_hw + 0.70:
			emergency_shove = true
			hard_braking = true
			capped_speed = minf(capped_speed, ob_spd)
			desired_lane = _pick_clearest_lane(ob_lane, ob_hw, veh_rear, veh_front, obstacles)
			if current_distance < veh_rear + 0.5:
				var safe_d: float = maxf(0.0, veh_rear - 0.65)
				max_safe_dist = safe_d if max_safe_dist < 0.0 else minf(max_safe_dist, safe_d)
			continue

		# Layer 2: Hard Anti-Clip Bumper Braking (within 2.5m behind rear bumper while overlapping laterally)
		if current_distance + 0.8 >= veh_rear - 2.5 and current_distance <= veh_front + 0.8 and lane_diff < ob_hw + 0.85:
			hard_braking = true
			capped_speed = minf(capped_speed, maxf(1.5, ob_spd - 0.8))
			if rear_gap < closest_rear_gap:
				closest_rear_gap = rear_gap
				closest_blocking = ob
			continue

		# Layer 1: Early Lookahead (45m ahead)
		if rear_gap >= -ob_hl * 2.0 and rear_gap <= LOOKAHEAD_METERS and lane_diff < ob_hw + 1.0:
			if rear_gap < closest_rear_gap:
				closest_rear_gap = rear_gap
				closest_blocking = ob

	if not emergency_shove and not closest_blocking.is_empty():
		var b_off: float = float(closest_blocking.offset)
		var b_lane: float = float(closest_blocking.lane)
		var b_hl: float = float(closest_blocking.half_length)
		var b_hw: float = float(closest_blocking.half_width)
		desired_lane = _pick_clearest_lane(b_lane, b_hw, b_off - b_hl, b_off + b_hl, obstacles)
	elif not emergency_shove:
		# Keep clean spacing from neighboring rivals directly ahead
		for node in _cached_rival_nodes:
			if not is_instance_valid(node) or node == self or not (node is Node3D):
				continue
			var r_pos: Vector3 = (node as Node3D).global_position
			var rel: Vector3 = r_pos - my_pos
			rel.y = 0.0
			var ahead: float = rel.dot(fwd)
			if ahead > -1.0 and ahead < 7.5:
				var lat_rel: float = rel.dot(right)
				if absf(lat_rel) < 1.35:
					var side: float = -1.0 if lat_rel >= 0.0 else 1.0
					desired_lane = clampf(current_lane + side * 1.8, -5.4, 5.4)
					break

	return {
		"target_lane": clampf(desired_lane, -5.4, 5.4),
		"capped_speed": capped_speed,
		"hard_braking": hard_braking,
		"emergency_shove": emergency_shove,
		"max_safe_dist": max_safe_dist,
	}


func _pick_clearest_lane(
	block_lane: float,
	block_hw: float,
	block_rear: float,
	block_front: float,
	obstacles: Array[Dictionary]
) -> float:
	var left_clear: float = clampf(block_lane - (block_hw + 1.55), -5.4, 5.4)
	var right_clear: float = clampf(block_lane + (block_hw + 1.55), -5.4, 5.4)
	var candidates: Array[float] = [left_clear, right_clear, -4.4, 0.0, 4.4]

	var best_lane: float = -3.6 if block_lane >= 0.0 else 3.6
	var best_score: float = -1e9
	for cand in candidates:
		# Verify candidate doesn't still clip the primary blocker
		if absf(cand - block_lane) < block_hw + 1.15:
			continue
		# Check if any second vehicle occupies this candidate lane at the same offset window
		var secondary_blocked: bool = false
		for ob in obstacles:
			var o_rear: float = float(ob.offset) - float(ob.half_length)
			var o_front: float = float(ob.offset) + float(ob.half_length)
			if o_front >= block_rear - 10.0 and o_rear <= block_front + 14.0:
				if absf(cand - float(ob.lane)) < float(ob.half_width) + 1.05:
					secondary_blocked = true
					break
		if secondary_blocked:
			continue
		# Prefer the clear lane closest to current_lane & away from extreme edges
		var score: float = -absf(cand - current_lane) - absf(cand) * 0.15
		if score > best_score:
			best_score = score
			best_lane = cand

	return clampf(best_lane, -5.4, 5.4)


func _place_on_track(delta: float, _lane_vel: float, cached_frame: Dictionary = {}) -> void:
	if not _curve:
		return

	var frame: Dictionary = cached_frame if not cached_frame.is_empty() else _sample_frame(current_distance)
	var pos: Vector3 = frame.pos + frame.right * current_lane
	pos.y = 0.0
	var yaw: float = atan2(-frame.fwd.x, -frame.fwd.z)
	global_transform = Transform3D(Basis(Vector3.UP, yaw), pos)

	if bike_visuals:
		bike_visuals.rotation.z = deg_to_rad(_lean_angle_deg)

	# Dynamic ~6 deg aero tuck at high race speed
	var target_tuck: float = deg_to_rad(-6.0) if current_speed > 14.8 else 0.0
	if torso_pivot:
		torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, target_tuck, 5.0 * maxf(0.016, delta))
	if head_pivot:
		head_pivot.rotation.x = lerpf(head_pivot.rotation.x, _head_base_pitch - target_tuck * 0.85, 5.0 * maxf(0.016, delta))

	if delta > 0.0 and current_speed > 0.1:
		var cadence: float = lerpf(5.5, 11.5, clampf(current_speed / 20.0, 0.0, 1.0))
		_pedal_phase = wrapf(_pedal_phase + cadence * delta, 0.0, TAU)
		_solve_leg_ik(left_leg_pivot, left_knee_pivot, _pedal_phase)
		_solve_leg_ik(right_leg_pivot, right_knee_pivot, _pedal_phase + PI)


func _solve_leg_ik(hip_pivot: Node3D, knee_pivot: Node3D, phase: float) -> void:
	if not hip_pivot or not knee_pivot:
		return
	var thigh_len: float = 0.38
	var shin_len: float = 0.38
	var crank_r: float = 0.15
	var hip_yz := Vector2(0.22, 0.88)
	var bb_yz := Vector2(0.03, 0.34)

	var foot_z: float = bb_yz.x - crank_r * cos(phase)
	var foot_y: float = bb_yz.y + crank_r * sin(phase)
	var dx: float = hip_yz.x - foot_z
	var dy: float = hip_yz.y - foot_y
	var dist: float = clampf(sqrt(dx * dx + dy * dy), 0.08, thigh_len + shin_len - 0.015)

	var base_angle: float = atan2(dx, dy)
	var cos_a: float = clampf((thigh_len * thigh_len + dist * dist - shin_len * shin_len) / (2.0 * thigh_len * dist), -1.0, 1.0)
	var thigh_angle: float = base_angle + acos(cos_a)

	var cos_b: float = clampf((thigh_len * thigh_len + shin_len * shin_len - dist * dist) / (2.0 * thigh_len * shin_len), -1.0, 1.0)
	var knee_bend: float = PI - acos(cos_b)

	hip_pivot.rotation.x = thigh_angle
	knee_pivot.rotation.x = -knee_bend


func _sample_frame(dist: float) -> Dictionary:
	var clamped: float = clampf(dist, 0.0, _baked_len)
	var pos: Vector3 = _curve.sample_baked(clamped)
	var fwd: Vector3
	if clamped + 0.5 <= _baked_len:
		fwd = _curve.sample_baked(clamped + 0.5) - pos
	else:
		fwd = pos - _curve.sample_baked(maxf(0.0, clamped - 0.5))
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)

	if dist > _baked_len:
		pos += fwd * (dist - _baked_len)

	pos.y = 0.0
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	return {
		"pos": pos,
		"fwd": fwd,
		"right": right,
	}
