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
@export var max_lane_offset: float = 5.8

@export var route_path_node: NodePath = NodePath("../RoutePath")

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
var _avoid_tick_counter: int = 0
var _cached_traffic_nodes: Array[Node] = []
var _cached_rival_nodes: Array[Node] = []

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

	var target_speed: float = _compute_target_speed()
	var accel: float = 9.5 if target_speed > current_speed else 4.5
	if has_finished:
		accel = 5.0
	current_speed = move_toward(current_speed, target_speed, accel * delta)

	current_distance += current_speed * delta
	if current_distance >= _baked_len and not has_finished:
		has_finished = true

	var frame := _sample_frame(current_distance)
	var fwd: Vector3 = frame.fwd
	var right: Vector3 = frame.right

	_avoid_tick_counter = (_avoid_tick_counter + 1) % 4
	if _avoid_tick_counter == 0:
		if _cached_traffic_nodes.is_empty():
			_cached_traffic_nodes = get_tree().get_nodes_in_group("traffic")
		if _cached_rival_nodes.is_empty():
			_cached_rival_nodes = get_tree().get_nodes_in_group("rivals")
		_target_lane = _compute_avoidance_lane(frame.pos, fwd, right)
	var prev_lane: float = current_lane
	current_lane = move_toward(current_lane, _target_lane, 3.2 * delta)
	current_lane = clampf(current_lane, -max_lane_offset, max_lane_offset)
	var lane_vel: float = (current_lane - prev_lane) / maxf(0.001, delta)

	# Compute corner curvature lean + lane-shift lean
	var ahead_frame := _sample_frame(minf(_baked_len, current_distance + 10.0))
	var ahead_fwd: Vector3 = ahead_frame.fwd
	var turn_cross_y: float = fwd.cross(ahead_fwd).y
	var curve_lean_deg: float = clampf(turn_cross_y * 78.0, -20.0, 20.0)
	var lane_lean_deg: float = clampf(-lane_vel * 3.5, -12.0, 12.0)
	var target_lean: float = clampf(curve_lean_deg + lane_lean_deg, -22.0, 22.0)
	_lean_angle_deg = move_toward(_lean_angle_deg, target_lean, 95.0 * delta)

	_place_on_track(delta, lane_vel, frame)


func _compute_target_speed() -> float:
	if has_finished:
		return 6.0 if current_distance < _finish_runoff_target else 0.0

	var progress: float = clampf(current_distance / maxf(1.0, _baked_len), 0.0, 1.0)

	match archetype:
		Archetype.AGGRESSIVE:
			# Surges hard first 600 m (~17.4), holds steady mid-race (~15.6), fades final 450 m (~14.2)
			if progress <= (1.0 / 3.0):
				return 17.4
			if progress <= 0.75:
				var settle_t: float = clampf((progress - (1.0 / 3.0)) / 0.12, 0.0, 1.0)
				return lerpf(17.4, 15.6, settle_t)
			var fade_t: float = clampf((progress - 0.75) / 0.25, 0.0, 1.0)
			return lerpf(15.6, 14.2, fade_t)

		Archetype.ENDURANCE:
			# Strong, consistent tempo across all 1,800 m
			return 15.8

		Archetype.TACTICAL:
			# Tucked near front pack through 1,200 m (~15.4), pushes cleanly in final third (~16.8)
			var base_spd: float = 15.4
			if progress > (2.0 / 3.0):
				var push_t: float = clampf((progress - (2.0 / 3.0)) / 0.08, 0.0, 1.0)
				base_spd = lerpf(15.4, 16.8, push_t)
			var lead_spd: float = _find_nearby_lead_speed()
			if lead_spd > base_spd:
				var max_match: float = 17.2 if progress > (2.0 / 3.0) else 16.6
				return minf(max_match, lerpf(base_spd, lead_spd, 0.75))
			return base_spd

		Archetype.SPRINTER:
			# Conserves energy for first 1,350 m (~14.8), decisive final kick last 450 m (~19.4)
			if progress <= 0.75:
				return 14.8
			var kick_t: float = clampf((progress - 0.75) / 0.25, 0.0, 1.0)
			return lerpf(15.2, 19.4, minf(1.0, kick_t * 2.5))

	return 15.8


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


func _compute_avoidance_lane(my_pos: Vector3, fwd: Vector3, right: Vector3) -> float:
	var desired: float = clampf(base_lane_offset, -max_lane_offset, max_lane_offset)
	var blocked_traffic_lat: float = 0.0
	var traffic_blocking: bool = false
	var closest_traffic_ahead: float = 40.0

	# Look ahead for Lagos traffic vehicles & roadwork hazards ("traffic" / "hazard" groups)
	for node in _cached_traffic_nodes:
		if not is_instance_valid(node) or not (node is Node3D):
			continue
		var t_node := node as Node3D
		var is_hazard: bool = t_node.is_in_group("hazard")
		var max_ahead: float = 38.0 if is_hazard else 28.0
		var half_clear: float = 3.1 if is_hazard else 2.5
		var v_pos: Vector3 = t_node.global_position
		var rel: Vector3 = v_pos - my_pos
		rel.y = 0.0
		var ahead: float = rel.dot(fwd)
		if ahead < -3.0 or ahead > max_ahead:
			continue
		var lat_rel: float = rel.dot(right)
		if absf(lat_rel) < half_clear and ahead < closest_traffic_ahead:
			closest_traffic_ahead = ahead
			traffic_blocking = true
			blocked_traffic_lat = lat_rel

	if traffic_blocking:
		# Shift into the open lane on the opposite side of the blocking vehicle/hazard
		var avoid_dir: float = 1.0 if blocked_traffic_lat <= 0.0 else -1.0
		desired = clampf(current_lane + avoid_dir * 4.4, -max_lane_offset, max_lane_offset)
		if absf(desired - current_lane) < 1.2:
			desired = clampf(-avoid_dir * 3.4, -max_lane_offset, max_lane_offset)
	else:
		# Avoid overlapping another rival directly ahead
		for node in _cached_rival_nodes:
			if not is_instance_valid(node) or node == self or not (node is Node3D):
				continue
			var r_pos: Vector3 = (node as Node3D).global_position
			var rel: Vector3 = r_pos - my_pos
			rel.y = 0.0
			var ahead: float = rel.dot(fwd)
			if ahead > -1.0 and ahead < 7.5:
				var lat_rel: float = rel.dot(right)
				if absf(lat_rel) < 1.4:
					var side: float = -1.0 if lat_rel >= 0.0 else 1.0
					desired = clampf(current_lane + side * 1.8, -max_lane_offset, max_lane_offset)
					break

	return clampf(desired, -max_lane_offset, max_lane_offset)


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
