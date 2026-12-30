class_name PlayerBike
extends CharacterBody3D
## Player-controlled road bicycle for Pedal Africa.
## Features lean-driven bicycle steering, cadence momentum, smooth barrier wall sliding,
## animated cyclist/crankset/steering visuals, and dynamic third-person ChaseCamera.

@export_group("Speed & Cadence")
@export var max_pedal_speed: float = 16.0
@export var max_sprint_speed: float = 22.8
@export var exhausted_speed: float = 12.5
@export var pedal_acceleration: float = 11.0
@export var sprint_acceleration: float = 19.0
@export var rolling_drag: float = 1.4
@export var aero_drag_factor: float = 0.0055
@export var brake_deceleration: float = 21.0
@export var cadence_pulse_strength: float = 0.14

@export_group("Stamina & Drafting")
@export var max_stamina: float = 100.0
@export var pedal_stamina_drain: float = 2.4
@export var sprint_stamina_drain: float = 25.0
@export var stamina_recovery_rate: float = 16.0
@export_range(0.0, 1.0) var sprint_min_stamina_ratio: float = 0.20
@export var sprint_burst_duration: float = 0.85
@export var draft_speed_bonus: float = 1.8
@export_range(0.1, 1.0) var draft_stamina_multiplier: float = 0.25
@export_range(0.1, 1.0) var draft_aero_multiplier: float = 0.45

@export_group("Lean Steering")
@export var max_lean_angle_deg: float = 24.0
@export var lean_build_speed_deg: float = 115.0
@export var lean_return_speed_deg: float = 135.0
@export var low_speed_turn_rate: float = 1.65
@export var high_speed_turn_rate: float = 1.25
@export var max_handlebar_turn_deg: float = 16.0
@export var wheel_radius: float = 0.35

@export_group("Cyclist Animation")
@export var thigh_length: float = 0.38
@export var shin_length: float = 0.38
@export var crank_radius: float = 0.15
@export var hip_pos_yz: Vector2 = Vector2(0.22, 0.88)
@export var bb_pos_yz: Vector2 = Vector2(0.03, 0.34)

@export_group("Camera")
@export var camera_lean_deg: float = 3.5
@export var camera_base_fov: float = 72.0
@export var camera_cruise_fov: float = 75.0
@export var camera_sprint_fov: float = 82.0
@export var camera_yaw_follow: float = 8.5
@export var camera_follow_smooth: float = 10.0

@export_group("Physics")
@export var gravity: float = 24.0
@export var wall_deflect_strength: float = 9.0
@export var max_lateral_offset: float = 5.6
@export var route_path_node: NodePath = NodePath("../RoutePath")

var stamina: float = 100.0
var stamina_ratio: float:
	get:
		return clampf(stamina / maxf(1.0, max_stamina), 0.0, 1.0)
var current_speed: float = 0.0
var top_speed_mps: float = 0.0
var is_sprinting: bool = false
var controls_locked: bool = false
var finish_coasting: bool = false
var _is_drafting: bool = false

var _route_path: Path3D = null
var _route_curve: Curve3D = null
var _route_baked_len: float = 600.0

var _lean_angle_deg: float = 0.0
var _pedal_phase: float = 0.0
var _sprint_rock_phase: float = 0.0
var _bob_time: float = 0.0
var _camera_shake: float = 0.0
var _traffic_hit_cooldown: float = 0.0
var _wall_bump_cooldown: float = 0.0
var _debug_col_timer: float = 0.0
var _danfo_check_timer: float = 0.0
var _sprint_burst_timer: float = 0.0
var _cached_track_frame: Dictionary = {
	"offset": 0.0,
	"seg_pos": Vector3.ZERO,
	"fwd": Vector3(0.0, 0.0, -1.0),
	"right": Vector3(1.0, 0.0, 0.0),
	"longitudinal": 0.0,
	"lateral": 0.0,
	"distance": 0.0,
}
var _prev_sprint_held: bool = false
var _camera_world_yaw: float = 0.0
var _camera_base_offset: Vector3 = Vector3.ZERO
var _camera_base_pitch: float = -0.16

# Touch input state flags driven by RaceHUD signals
var _touch_steer_axis: float = 0.0
var _touch_left: bool = false
var _touch_right: bool = false
var _touch_pedal: bool = false
var _touch_brake: bool = false
var _touch_sprint: bool = false

@onready var bike_visuals: Node3D = $BikeVisuals
@onready var rider_body: Node3D = $BikeVisuals/RiderBody
@onready var torso_pivot: Node3D = $BikeVisuals/RiderBody/TorsoPivot
@onready var head_pivot: Node3D = $BikeVisuals/RiderBody/TorsoPivot/HeadPivot
@onready var left_leg_pivot: Node3D = $BikeVisuals/RiderBody/LeftLegPivot
@onready var left_knee_pivot: Node3D = $BikeVisuals/RiderBody/LeftLegPivot/LeftKneePivot
@onready var right_leg_pivot: Node3D = $BikeVisuals/RiderBody/RightLegPivot
@onready var right_knee_pivot: Node3D = $BikeVisuals/RiderBody/RightLegPivot/RightKneePivot
@onready var camera_pivot: Node3D = $CameraPivot
@onready var chase_camera: Camera3D = $CameraPivot/ChaseCamera

var _head_base_pitch: float = 0.21

var steering_assembly: Node3D = null
var front_wheel_pivot: Node3D = null
var rear_wheel_pivot: Node3D = null
var crank_pivot: Node3D = null


func _ready() -> void:
	stamina = max_stamina
	_camera_world_yaw = global_rotation.y
	steering_assembly = get_node_or_null("BikeVisuals/SteeringAssembly") as Node3D
	front_wheel_pivot = get_node_or_null("BikeVisuals/SteeringAssembly/FrontWheelPivot") as Node3D
	if not front_wheel_pivot:
		front_wheel_pivot = get_node_or_null("BikeVisuals/RoadBikeModel/FrontWheel") as Node3D
	rear_wheel_pivot = get_node_or_null("BikeVisuals/RearWheelPivot") as Node3D
	if not rear_wheel_pivot:
		rear_wheel_pivot = get_node_or_null("BikeVisuals/RoadBikeModel/RearWheel") as Node3D
	crank_pivot = get_node_or_null("BikeVisuals/CrankPivot") as Node3D
	if not _route_path:
		set_route_path(get_node_or_null(route_path_node) as Path3D)
	if head_pivot:
		_head_base_pitch = head_pivot.rotation.x
	if chase_camera:
		_camera_base_offset = chase_camera.position
		_camera_base_pitch = chase_camera.rotation.x
		chase_camera.fov = camera_base_fov
	apply_colorway(SaveManager.get_selected_colorway())


func _audio() -> Node:
	return get_node_or_null("/root/AudioManager")


func _physics_process(delta: float) -> void:
	if _traffic_hit_cooldown > 0.0:
		_traffic_hit_cooldown = maxf(0.0, _traffic_hit_cooldown - delta)
	if _wall_bump_cooldown > 0.0:
		_wall_bump_cooldown = maxf(0.0, _wall_bump_cooldown - delta)
	if _debug_col_timer > 0.0:
		_debug_col_timer = maxf(0.0, _debug_col_timer - delta)
	if _danfo_check_timer > 0.0:
		_danfo_check_timer = maxf(0.0, _danfo_check_timer - delta)

	var am: Node = _audio()
	if controls_locked:
		current_speed = 0.0
		velocity = Vector3.ZERO
		is_sprinting = false
		_sprint_burst_timer = 0.0
		_lean_angle_deg = move_toward(_lean_angle_deg, 0.0, lean_return_speed_deg * delta)
		_refresh_track_frame()
		_enforce_track_bounds(delta, false)
		_update_visuals_and_camera(delta, 0.0)
		if am:
			am.update_ride_audio(0.0, false, false)
		return

	var steer_input: float = 0.0
	var pedal_held: bool = false
	var brake_held: bool = false
	var sprint_held: bool = false
	var sprint_just_pressed: bool = false

	if finish_coasting:
		is_sprinting = false
		_sprint_burst_timer = 0.0
		_prev_sprint_held = false
		var coast_brake: float = rolling_drag * 1.85 + aero_drag_factor * current_speed * current_speed
		current_speed = move_toward(current_speed, 0.0, coast_brake * delta)
		_update_cadence(delta, false)
	else:
		steer_input = _get_steer_input()
		pedal_held = _is_pedal_held()
		brake_held = _is_brake_held()
		sprint_held = _is_sprint_held()
		sprint_just_pressed = sprint_held and not _prev_sprint_held
		_prev_sprint_held = sprint_held

		_update_cadence(delta, pedal_held)
		_update_sprint_and_speed(delta, pedal_held, brake_held, sprint_held, sprint_just_pressed)
		top_speed_mps = maxf(top_speed_mps, current_speed)
		if am:
			am.update_ride_audio(current_speed / maxf(1.0, max_pedal_speed), pedal_held, is_sprinting)
		_check_danfo_pass_horn()

	_update_lean_steering(delta, steer_input)
	_apply_movement_and_wall_slide(delta, pedal_held or is_sprinting)
	_update_visuals_and_camera(delta, steer_input)


func _update_cadence(delta: float, pedal_held: bool) -> void:
	var base_cadence: float = 0.0
	if is_sprinting:
		base_cadence = lerpf(8.5, 13.5, clampf(current_speed / maxf(1.0, max_sprint_speed), 0.0, 1.0))
	elif pedal_held:
		base_cadence = lerpf(6.5, 10.5, clampf(current_speed / maxf(1.0, max_pedal_speed), 0.0, 1.0))

	_pedal_phase = wrapf(_pedal_phase + base_cadence * delta, 0.0, TAU)


func _update_sprint_and_speed(
	delta: float,
	pedal_held: bool,
	brake_held: bool,
	sprint_held: bool,
	sprint_just_pressed: bool
) -> void:
	var min_sprint_stamina: float = max_stamina * sprint_min_stamina_ratio
	var was_sprinting: bool = is_sprinting
	var am: Node = _audio()

	if sprint_just_pressed and not brake_held:
		if stamina > min_sprint_stamina:
			_sprint_burst_timer = sprint_burst_duration
		elif am:
			am.play_stamina_warn()

	if _sprint_burst_timer > 0.0:
		_sprint_burst_timer = maxf(0.0, _sprint_burst_timer - delta)

	var wants_sprint: bool = (sprint_held or _sprint_burst_timer > 0.0) and not brake_held
	var cadence_pulse: float = 1.0 + cadence_pulse_strength * sin(_pedal_phase * 2.0)
	var aero_mult: float = draft_aero_multiplier if _is_drafting else 1.0
	var drain_mult: float = draft_stamina_multiplier if _is_drafting else 1.0
	var drive_mult: float = 1.15 if _is_drafting else 1.0

	if brake_held:
		is_sprinting = false
		_sprint_burst_timer = 0.0
		var brake_rate: float = lerpf(brake_deceleration * 0.7, brake_deceleration, clampf(current_speed / 10.0, 0.0, 1.0))
		current_speed = move_toward(current_speed, 0.0, brake_rate * delta)
		stamina = minf(max_stamina, stamina + stamina_recovery_rate * delta)
	elif wants_sprint and stamina > min_sprint_stamina:
		is_sprinting = true
		if not was_sprinting and am:
			am.play_sprint_burst()
		stamina = maxf(0.0, stamina - sprint_stamina_drain * delta)
		var sprint_drive: float = sprint_acceleration * cadence_pulse * drive_mult
		var sprint_cap: float = max_sprint_speed + (draft_speed_bonus * 0.5 if _is_drafting else 0.0)
		current_speed = move_toward(current_speed, sprint_cap, sprint_drive * delta)
		if stamina <= min_sprint_stamina:
			is_sprinting = false
			_sprint_burst_timer = 0.0
	elif pedal_held:
		is_sprinting = false
		stamina = maxf(0.0, stamina - pedal_stamina_drain * drain_mult * delta)
		var cruise_cap: float = max_pedal_speed + (draft_speed_bonus if _is_drafting else 0.0)
		var target_speed: float = cruise_cap if stamina > 0.0 else exhausted_speed
		if current_speed < target_speed:
			var pedal_drive: float = pedal_acceleration * cadence_pulse * drive_mult
			current_speed = move_toward(current_speed, target_speed, pedal_drive * delta)
		else:
			var drag: float = rolling_drag + aero_drag_factor * aero_mult * current_speed * current_speed
			current_speed = move_toward(current_speed, target_speed, drag * delta)
	else:
		is_sprinting = false
		var coast_drag: float = rolling_drag + aero_drag_factor * aero_mult * current_speed * current_speed
		current_speed = move_toward(current_speed, 0.0, coast_drag * delta)
		stamina = minf(max_stamina, stamina + stamina_recovery_rate * delta)


func _update_lean_steering(delta: float, steer_input: float) -> void:
	var target_lean: float = steer_input * max_lean_angle_deg
	var lean_rate: float = lean_build_speed_deg if absf(target_lean) > absf(_lean_angle_deg) else lean_return_speed_deg
	_lean_angle_deg = move_toward(_lean_angle_deg, target_lean, lean_rate * delta)

	var lean_ratio: float = clampf(_lean_angle_deg / maxf(1.0, max_lean_angle_deg), -1.0, 1.0)
	var speed_ratio: float = clampf(current_speed / maxf(1.0, max_sprint_speed), 0.0, 1.0)
	var max_turn_at_speed: float = lerpf(low_speed_turn_rate, high_speed_turn_rate, speed_ratio)
	var turn_rate: float = lean_ratio * max_turn_at_speed
	rotate_y(turn_rate * delta)


func _apply_movement_and_wall_slide(delta: float, is_driving: bool) -> void:
	var forward_dir: Vector3 = -global_transform.basis.z
	forward_dir.y = 0.0
	forward_dir = forward_dir.normalized()

	var pre_move_speed: float = current_speed
	velocity.x = forward_dir.x * current_speed
	velocity.z = forward_dir.z * current_speed
	velocity.y = 0.0

	move_and_slide()
	_refresh_track_frame()

	# Log any slide collider at most once per 0.5 s to verify no invisible prop blocks the bike
	if get_slide_collision_count() > 0 and _debug_col_timer <= 0.0:
		for i in range(get_slide_collision_count()):
			var col_obj: Object = get_slide_collision(i).get_collider()
			if col_obj is Node:
				var c_node := col_obj as Node
				if c_node.name != "GroundPlane":
					print("[PlayerBike] Slide collision with: ", c_node.name)
					_debug_col_timer = 0.5
					break

	if not _handle_traffic_collisions(delta, forward_dir) and is_on_wall() and pre_move_speed > 0.05:
		# Never let is_on_wall() lock or zero forward speed; smoothly guide inward along RoutePath
		var road_fwd: Vector3 = _cached_track_frame.fwd
		var road_right: Vector3 = _cached_track_frame.right
		var lateral: float = float(_cached_track_frame.lateral)
		var toward_center: Vector3 = road_right * (-1.0 if lateral > 0.0 else 1.0)
		global_position += toward_center * (2.0 * delta)
		var glide_dir: Vector3 = (road_fwd + toward_center * 0.16).normalized()
		var target_yaw: float = atan2(-glide_dir.x, -glide_dir.z)
		global_rotation.y = lerp_angle(global_rotation.y, target_yaw, clampf(10.0 * delta, 0.0, 1.0))
		current_speed = maxf(pre_move_speed * 0.75, 4.0) if is_driving else maxf(2.5, pre_move_speed * 0.85)
		_lean_angle_deg = move_toward(_lean_angle_deg, 0.0, 200.0 * delta)

	_enforce_track_bounds(delta, is_driving)


func _handle_traffic_collisions(delta: float, forward_dir: Vector3) -> bool:
	var hit_dynamic: bool = false
	for i in range(get_slide_collision_count()):
		var col: KinematicCollision3D = get_slide_collision(i)
		var collider: Object = col.get_collider()
		if not (collider is Node):
			continue
		var col_node := collider as Node
		var is_traffic: bool = col_node.is_in_group("traffic")
		var is_rival: bool = col_node.is_in_group("rivals")
		if not is_traffic and not is_rival:
			continue

		hit_dynamic = true
		if _traffic_hit_cooldown > 0.0:
			break

		var body_node := collider as Node3D
		var n: Vector3 = col.get_normal()
		n.y = 0.0
		if n.length_squared() < 0.0001 and body_node:
			n = global_position - body_node.global_position
			n.y = 0.0
		n = n.normalized() if n.length_squared() > 0.0001 else -forward_dir

		var track_frame := _cached_track_frame
		var road_fwd: Vector3 = track_frame.fwd
		var road_right: Vector3 = track_frame.right
		var lateral: float = track_frame.lateral
		# Always push toward the open centerline (0.0 m) rather than outward toward barriers
		var to_center_sign: float = -1.0 if lateral > 0.0 else 1.0
		var toward_center: Vector3 = road_right * to_center_sign

		if is_rival:
			# Forgiving gentle bump against a rival cyclist: slight speed brush + safe separation
			current_speed = maxf(3.0, current_speed * 0.92)
			_camera_shake = maxf(_camera_shake, 0.09)
			var rival_push: Vector3 = n if n.dot(toward_center) >= 0.0 else toward_center
			global_position += rival_push * 0.18
			var target_yaw: float = atan2(-road_fwd.x, -road_fwd.z)
			global_rotation.y = lerp_angle(global_rotation.y, target_yaw, clampf(4.0 * delta, 0.0, 1.0))
			_traffic_hit_cooldown = 0.16
			var am_r: Node = _audio()
			if am_r:
				am_r.play_bump()
			break

		var rear_alignment: float = -forward_dir.dot(n)
		if rear_alignment > 0.55:
			# Rear-end bump: dip slightly below vehicle speed and nudge toward road centerline
			var v_speed: float = float(body_node.get_meta("vehicle_speed", 7.5)) if body_node else 7.5
			current_speed = minf(current_speed * 0.65, maxf(2.0, v_speed - 1.2))
			_camera_shake = maxf(_camera_shake, 0.32)

			global_position += toward_center * 0.35 + n * 0.10
			var escape_dir: Vector3 = (road_fwd + toward_center * 0.22).normalized()
			var target_yaw: float = atan2(-escape_dir.x, -escape_dir.z)
			global_rotation.y = lerp_angle(global_rotation.y, target_yaw, 0.45)
		else:
			# Side-graze: deflect cleanly with ~18% speed drop; never push outward into barriers
			current_speed = maxf(3.0, current_speed * 0.82)
			_camera_shake = maxf(_camera_shake, 0.18)

			var safe_push: Vector3 = n if n.dot(toward_center) >= 0.0 else Vector3.ZERO
			var tangent: Vector3 = forward_dir - n * forward_dir.dot(n)
			var base_dir: Vector3 = tangent.normalized() if tangent.length_squared() > 0.0001 else road_fwd
			var deflect_dir: Vector3 = (base_dir + toward_center * 0.25).normalized()
			var target_yaw: float = atan2(-deflect_dir.x, -deflect_dir.z)
			global_rotation.y = lerp_angle(global_rotation.y, target_yaw, clampf(10.0 * delta, 0.0, 1.0))
			global_position += safe_push * 0.16

		_lean_angle_deg = move_toward(_lean_angle_deg, 0.0, 160.0 * delta)
		_traffic_hit_cooldown = 0.22
		var am_t: Node = _audio()
		if am_t:
			am_t.play_bump()
		break

	return hit_dynamic


func _enforce_track_bounds(delta: float, is_driving: bool) -> void:
	# Strictly lock bike onto the y = 0.0 road plane so it can never fall below ground
	global_position.y = 0.0
	velocity.y = 0.0

	if not _route_path or not _route_curve:
		return

	var seg_pos: Vector3 = _cached_track_frame.seg_pos
	var road_fwd: Vector3 = _cached_track_frame.fwd
	var road_right: Vector3 = _cached_track_frame.right
	var longitudinal: float = float(_cached_track_frame.longitudinal)
	var lateral: float = float(_cached_track_frame.lateral)

	var clamped_lat: float = clampf(lateral, -max_lateral_offset, max_lateral_offset)
	var clamped_long: float = clampf(longitudinal, -5.0, 36.0)
	var hit_rail: bool = not is_equal_approx(clamped_lat, lateral)
	var was_clamped: bool = hit_rail or not is_equal_approx(clamped_long, longitudinal)

	if was_clamped:
		var inward_sign: float = -signf(lateral) if hit_rail else 0.0
		var rail_lat: float = clamped_lat + inward_sign * minf(0.12, 1.8 * delta)
		var clamped_local: Vector3 = seg_pos + road_fwd * clamped_long + road_right * rail_lat
		var clamped_world: Vector3 = _route_path.to_global(clamped_local)
		clamped_world.y = 0.0
		global_position = clamped_world
		_cached_track_frame.lateral = rail_lat

		if hit_rail:
			# Smooth path-rail guidance: align heading along RoutePath tangent, nudge inward,
			# and retain at least 75% of normal cruise speed while pedaling.
			var inward_dir: Vector3 = (road_fwd + road_right * (inward_sign * 0.14)).normalized()
			var target_yaw: float = atan2(-inward_dir.x, -inward_dir.z)
			global_rotation.y = lerp_angle(global_rotation.y, target_yaw, clampf(10.0 * delta, 0.0, 1.0))
			_lean_angle_deg = move_toward(_lean_angle_deg, 0.0, 200.0 * delta)
			if is_driving:
				var min_cruise: float = minf(current_speed, max_pedal_speed * 0.75)
				current_speed = maxf(min_cruise, current_speed * 0.992)
			else:
				current_speed = maxf(0.0, current_speed * 0.985)


func _refresh_track_frame() -> void:
	if not _route_path or not _route_curve:
		var fallback_fwd := -global_transform.basis.z
		fallback_fwd.y = 0.0
		fallback_fwd = fallback_fwd.normalized() if fallback_fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)
		_cached_track_frame = {
			"offset": 0.0,
			"seg_pos": Vector3.ZERO,
			"fwd": fallback_fwd,
			"right": Vector3(-fallback_fwd.z, 0.0, fallback_fwd.x).normalized(),
			"longitudinal": 0.0,
			"lateral": 0.0,
			"distance": 0.0,
		}
		return

	var local_pos: Vector3 = _route_path.to_local(global_position)
	local_pos.y = 0.0
	var offset: float = _route_curve.get_closest_offset(local_pos)
	var seg_pos: Vector3 = _route_curve.sample_baked(offset)
	seg_pos.y = 0.0

	var fwd: Vector3
	if offset + 1.0 <= _route_baked_len:
		fwd = _route_curve.sample_baked(offset + 1.0) - seg_pos
	else:
		fwd = seg_pos - _route_curve.sample_baked(maxf(0.0, offset - 1.0))
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)

	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var rel: Vector3 = local_pos - seg_pos
	var long_val: float = rel.dot(fwd)
	_cached_track_frame = {
		"offset": offset,
		"seg_pos": seg_pos,
		"fwd": fwd,
		"right": right,
		"longitudinal": long_val,
		"lateral": rel.dot(right),
		"distance": offset + maxf(0.0, long_val),
	}


func set_route_path(path: Path3D) -> void:
	_route_path = path
	if _route_path and _route_path.curve:
		_route_curve = _route_path.curve
		_route_baked_len = maxf(1.0, _route_curve.get_baked_length())
		_refresh_track_frame()


func set_drafting(active: bool) -> void:
	_is_drafting = active


func get_cached_path_offset() -> float:
	return float(_cached_track_frame.offset)


func get_track_progress_and_lane() -> Dictionary:
	return {
		"distance": float(_cached_track_frame.distance),
		"lateral": float(_cached_track_frame.lateral),
		"offset": float(_cached_track_frame.offset),
	}


func _update_visuals_and_camera(delta: float, steer_input: float) -> void:
	var lean_ratio: float = clampf(_lean_angle_deg / maxf(1.0, max_lean_angle_deg), -1.0, 1.0)
	var speed_ratio: float = clampf(current_speed / maxf(1.0, max_sprint_speed), 0.0, 1.0)

	var rock_angle: float = 0.0
	if is_sprinting:
		_sprint_rock_phase = wrapf(_sprint_rock_phase + 9.0 * delta, 0.0, TAU)
		rock_angle = deg_to_rad(3.2) * sin(_sprint_rock_phase)
	else:
		_sprint_rock_phase = move_toward(_sprint_rock_phase, 0.0, 6.0 * delta)

	if bike_visuals:
		bike_visuals.rotation.z = deg_to_rad(_lean_angle_deg) + rock_angle * 0.55

	if rider_body:
		rider_body.rotation.z = -rock_angle * 0.85

	# Dynamic ~6 deg aero tuck at high speed or while drafting
	var tuck_active: bool = _is_drafting or current_speed > 14.5
	var target_tuck: float = deg_to_rad(-6.0) if tuck_active else 0.0
	if torso_pivot:
		torso_pivot.rotation.x = lerpf(torso_pivot.rotation.x, target_tuck, 6.0 * delta)
	if head_pivot:
		head_pivot.rotation.x = lerpf(head_pivot.rotation.x, _head_base_pitch - target_tuck * 0.85, 6.0 * delta)

	if steering_assembly:
		var steer_visual_angle: float = deg_to_rad(max_handlebar_turn_deg) * clampf(lean_ratio * 0.75 + steer_input * 0.25, -1.0, 1.0)
		steering_assembly.rotation.y = lerpf(steering_assembly.rotation.y, steer_visual_angle, 14.0 * delta)

	if wheel_radius > 0.0 and current_speed > 0.01:
		var wheel_spin: float = -(current_speed / wheel_radius) * delta
		if front_wheel_pivot:
			front_wheel_pivot.rotate_x(wheel_spin)
		if rear_wheel_pivot:
			rear_wheel_pivot.rotate_x(wheel_spin)

	if crank_pivot:
		crank_pivot.rotation.x = _pedal_phase
	_solve_leg_ik(left_leg_pivot, left_knee_pivot, _pedal_phase)
	_solve_leg_ik(right_leg_pivot, right_knee_pivot, _pedal_phase + PI)

	if camera_pivot:
		_camera_world_yaw = lerp_angle(_camera_world_yaw, global_rotation.y, camera_yaw_follow * delta)
		camera_pivot.global_rotation = Vector3(0.0, _camera_world_yaw, 0.0)

	if head_pivot:
		_head_base_pitch = head_pivot.rotation.x
	if chase_camera:
		_bob_time += delta * lerpf(8.0, 26.0, speed_ratio)
		_camera_shake = move_toward(_camera_shake, 0.0, 1.4 * delta)
		var shake_x: float = sin(_bob_time * 3.1) * _camera_shake * 0.20
		var shake_y: float = cos(_bob_time * 3.7) * _camera_shake * 0.16
		var shake_roll: float = sin(_bob_time * 2.9) * _camera_shake * 0.08

		var bob_amp: float = 0.010 * speed_ratio * speed_ratio
		var bob_y: float = sin(_bob_time) * bob_amp + sin(_bob_time * 1.7) * (bob_amp * 0.4)
		var bob_x: float = cos(_bob_time * 0.5) * (bob_amp * 0.5)

		var cam_roll: float = deg_to_rad(camera_lean_deg) * lean_ratio + sin(_bob_time * 0.8) * 0.004 * speed_ratio + shake_roll
		chase_camera.rotation.z = lerpf(chase_camera.rotation.z, cam_roll, camera_follow_smooth * delta)
		chase_camera.rotation.x = _camera_base_pitch + cos(_bob_time) * 0.0025 * speed_ratio

		var target_offset: Vector3 = _camera_base_offset + Vector3(-lean_ratio * 0.28 + bob_x + shake_x, bob_y + shake_y, 0.0)
		chase_camera.position = chase_camera.position.lerp(target_offset, camera_follow_smooth * delta)

		var target_fov: float = camera_sprint_fov if is_sprinting else lerpf(camera_base_fov, camera_cruise_fov, speed_ratio)
		chase_camera.fov = lerpf(chase_camera.fov, target_fov, 6.5 * delta)


func _solve_leg_ik(hip_pivot: Node3D, knee_pivot: Node3D, phase: float) -> void:
	if not hip_pivot or not knee_pivot:
		return

	var foot_z: float = bb_pos_yz.x - crank_radius * cos(phase)
	var foot_y: float = bb_pos_yz.y + crank_radius * sin(phase)

	var dx: float = hip_pos_yz.x - foot_z
	var dy: float = hip_pos_yz.y - foot_y
	var max_reach: float = thigh_length + shin_length - 0.015
	var dist: float = clampf(sqrt(dx * dx + dy * dy), 0.08, max_reach)

	var base_angle: float = atan2(dx, dy)
	var cos_a: float = clampf((thigh_length * thigh_length + dist * dist - shin_length * shin_length) / (2.0 * thigh_length * dist), -1.0, 1.0)
	var thigh_angle: float = base_angle + acos(cos_a)

	var cos_b: float = clampf((thigh_length * thigh_length + shin_length * shin_length - dist * dist) / (2.0 * thigh_length * shin_length), -1.0, 1.0)
	var knee_bend: float = PI - acos(cos_b)

	hip_pivot.rotation.x = thigh_angle
	knee_pivot.rotation.x = -knee_bend


func _get_steer_input() -> float:
	var kb_left: bool = _touch_left or Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT)
	var kb_right: bool = _touch_right or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT)
	var kb_steer: float = float(kb_left) - float(kb_right)
	if absf(kb_steer) > 0.01:
		return kb_steer
	# HUD thumbstick emits -1.0 (left) to +1.0 (right); bike lean/yaw uses +1.0 (left) to -1.0 (right)
	return -_touch_steer_axis


func _is_pedal_held() -> bool:
	return _touch_pedal or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP)


func _is_brake_held() -> bool:
	return _touch_brake or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN)


func _is_sprint_held() -> bool:
	return _touch_sprint or Input.is_key_pressed(KEY_SHIFT) or Input.is_key_pressed(KEY_SPACE)


## Applies one of the unlocked Pedal Africa kit + frame colorways to RiderBody and RoadBikeModel.
func apply_colorway(colorway_id: String) -> void:
	var jersey_col: Color = Color(0.85, 0.36, 0.12, 1.0)
	var accent_col: Color = Color(0.96, 0.69, 0.12, 1.0)
	var bib_col: Color = Color(0.06, 0.33, 0.38, 1.0)
	var helmet_col: Color = Color(0.14, 0.16, 0.18, 1.0)
	var frame_col: Color = Color(0.94, 0.56, 0.08, 1.0)

	match colorway_id:
		"lagoon_teal":
			jersey_col = Color(0.0, 0.58, 0.52, 1.0)
			accent_col = Color(1.0, 0.76, 0.03, 1.0)
			bib_col = Color(0.086, 0.129, 0.157, 1.0)
			helmet_col = Color(0.93, 0.95, 0.96, 1.0)
			frame_col = Color(0.0, 0.62, 0.56, 1.0)
		"champion_green":
			jersey_col = Color(0.106, 0.431, 0.290, 1.0)
			accent_col = Color(1.0, 0.78, 0.08, 1.0)
			bib_col = Color(0.09, 0.11, 0.13, 1.0)
			helmet_col = Color(0.95, 0.96, 0.96, 1.0)
			frame_col = Color(0.11, 0.52, 0.33, 1.0)

	var mat_jersey := StandardMaterial3D.new()
	mat_jersey.albedo_color = jersey_col
	mat_jersey.roughness = 0.80

	var mat_accent := StandardMaterial3D.new()
	mat_accent.albedo_color = accent_col
	mat_accent.roughness = 0.76

	var mat_bib := StandardMaterial3D.new()
	mat_bib.albedo_color = bib_col
	mat_bib.roughness = 0.86

	var mat_helmet := StandardMaterial3D.new()
	mat_helmet.albedo_color = helmet_col
	mat_helmet.roughness = 0.34
	mat_helmet.metallic = 0.12

	var mat_frame := StandardMaterial3D.new()
	mat_frame.albedo_color = frame_col
	mat_frame.roughness = 0.28
	mat_frame.metallic = 0.25

	for path in [
		"BikeVisuals/RiderBody/TorsoPivot/Lumbar",
		"BikeVisuals/RiderBody/TorsoPivot/ChestShoulders",
		"BikeVisuals/RiderBody/TorsoPivot/ShoulderL",
		"BikeVisuals/RiderBody/TorsoPivot/ShoulderR",
		"BikeVisuals/RiderBody/TorsoPivot/UpperArmL",
		"BikeVisuals/RiderBody/TorsoPivot/UpperArmR",
	]:
		var m := get_node_or_null(path) as MeshInstance3D
		if m:
			m.material_override = mat_jersey

	for path in [
		"BikeVisuals/RiderBody/TorsoPivot/CollarTrim",
		"BikeVisuals/RiderBody/TorsoPivot/RacingStripe",
		"BikeVisuals/RiderBody/TorsoPivot/PocketLeft",
		"BikeVisuals/RiderBody/TorsoPivot/PocketCenter",
		"BikeVisuals/RiderBody/TorsoPivot/PocketRight",
		"BikeVisuals/RiderBody/TorsoPivot/SleeveCuffL",
		"BikeVisuals/RiderBody/TorsoPivot/SleeveCuffR",
		"BikeVisuals/RiderBody/TorsoPivot/HeadPivot/HelmetStripe",
	]:
		var m := get_node_or_null(path) as MeshInstance3D
		if m:
			m.material_override = mat_accent

	for path in [
		"BikeVisuals/RiderBody/TorsoPivot/Pelvis",
		"BikeVisuals/RiderBody/LeftLegPivot/HipJoint",
		"BikeVisuals/RiderBody/LeftLegPivot/ThighUpper",
		"BikeVisuals/RiderBody/LeftLegPivot/BibBand",
		"BikeVisuals/RiderBody/RightLegPivot/HipJoint",
		"BikeVisuals/RiderBody/RightLegPivot/ThighUpper",
		"BikeVisuals/RiderBody/RightLegPivot/BibBand",
	]:
		var m := get_node_or_null(path) as MeshInstance3D
		if m:
			m.material_override = mat_bib

	for path in [
		"BikeVisuals/RiderBody/TorsoPivot/HeadPivot/HelmetDome",
		"BikeVisuals/RiderBody/TorsoPivot/HeadPivot/HelmetTail",
	]:
		var m := get_node_or_null(path) as MeshInstance3D
		if m:
			m.material_override = mat_helmet

	var bike_model := get_node_or_null("BikeVisuals/RoadBikeModel")
	if bike_model:
		_apply_frame_material_recursive(bike_model, mat_frame)


func _apply_frame_material_recursive(node: Node, mat_frame: StandardMaterial3D) -> void:
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.name.begins_with("Frame"):
			mi.material_override = mat_frame
		elif mi.mesh:
			for s_idx in range(mi.mesh.get_surface_count()):
				var surf_mat: Material = mi.mesh.surface_get_material(s_idx)
				if surf_mat and surf_mat.resource_name in ["finbike1lambert25SG1", "finbike1lambert24SG1", "finbike1lambert9SG1"]:
					mi.set_surface_override_material(s_idx, mat_frame)
	for child in node.get_children():
		_apply_frame_material_recursive(child, mat_frame)


## Returns current forward ground speed in km/h.
func get_speed_kmh() -> float:
	return current_speed * 3.6


## Returns highest recorded ground speed in km/h during the current race.
func get_top_speed_kmh() -> float:
	return top_speed_mps * 3.6


## Locks or unlocks all player cycling controls (used during 3-2-1 countdown).
func set_controls_locked(locked: bool) -> void:
	controls_locked = locked
	if locked:
		is_sprinting = false
		_sprint_burst_timer = 0.0
		_prev_sprint_held = false
		clear_touch_inputs()


## Disables manual input and gently coasts the bike to a stop after crossing the finish line.
func start_finish_coast() -> void:
	finish_coasting = true
	is_sprinting = false
	_sprint_burst_timer = 0.0
	_prev_sprint_held = false
	_is_drafting = false
	clear_touch_inputs()


## Resets bike transform, speed, lean, and stamina to a clean starting state.
func reset_bike(spawn_transform: Transform3D) -> void:
	global_transform = spawn_transform
	velocity = Vector3.ZERO
	current_speed = 0.0
	top_speed_mps = 0.0
	stamina = max_stamina
	is_sprinting = false
	controls_locked = false
	finish_coasting = false
	_is_drafting = false
	_lean_angle_deg = 0.0
	_pedal_phase = 0.0
	_sprint_rock_phase = 0.0
	_camera_shake = 0.0
	_traffic_hit_cooldown = 0.0
	_wall_bump_cooldown = 0.0
	_debug_col_timer = 0.0
	_sprint_burst_timer = 0.0
	_prev_sprint_held = false
	_camera_world_yaw = global_rotation.y
	clear_touch_inputs()
	_refresh_track_frame()
	if bike_visuals:
		bike_visuals.rotation = Vector3.ZERO
	if rider_body:
		rider_body.rotation = Vector3.ZERO
	if torso_pivot:
		torso_pivot.rotation.x = 0.0
	if head_pivot:
		head_pivot.rotation.x = _head_base_pitch
	if steering_assembly:
		steering_assembly.rotation = Vector3.ZERO
	if camera_pivot:
		camera_pivot.global_rotation = Vector3(0.0, _camera_world_yaw, 0.0)
	if head_pivot:
		_head_base_pitch = head_pivot.rotation.x
	if chase_camera:
		chase_camera.position = _camera_base_offset
		chase_camera.rotation = Vector3(_camera_base_pitch, 0.0, 0.0)
		chase_camera.fov = camera_base_fov


## Clears all latched touch button states (e.g., on pause or reset).
func clear_touch_inputs() -> void:
	_touch_steer_axis = 0.0
	_touch_left = false
	_touch_right = false
	_touch_pedal = false
	_touch_brake = false
	_touch_sprint = false


## Touch signal handlers connected by MainRace from RaceHUD.
func set_touch_steer_axis(axis: float) -> void:
	_touch_steer_axis = clampf(axis, -1.0, 1.0)


func set_touch_steer_left(pressed: bool) -> void:
	_touch_left = pressed


func set_touch_steer_right(pressed: bool) -> void:
	_touch_right = pressed


func set_touch_pedal(pressed: bool) -> void:
	_touch_pedal = pressed


func set_touch_brake(pressed: bool) -> void:
	_touch_brake = pressed


func set_touch_sprint(pressed: bool) -> void:
	_touch_sprint = pressed


func trigger_sprint_burst() -> void:
	if controls_locked or finish_coasting:
		return
	var am: Node = _audio()
	if stamina > max_stamina * sprint_min_stamina_ratio and not _is_brake_held():
		if not is_sprinting and am:
			am.play_sprint_burst()
		_sprint_burst_timer = sprint_burst_duration
	elif stamina <= max_stamina * sprint_min_stamina_ratio and not _is_brake_held() and am:
		am.play_stamina_warn()


func _check_danfo_pass_horn() -> void:
	if _danfo_check_timer > 0.0 or current_speed < 8.5 or not is_inside_tree():
		return
	_danfo_check_timer = 0.18

	var am: Node = _audio()
	if not am:
		return
	var my_pos: Vector3 = global_position
	for node in get_tree().get_nodes_in_group("traffic"):
		if not (node is Node3D):
			continue
		var t_node := node as Node3D
		if not t_node.name.begins_with("TrafficDanfo"):
			continue
		var rel: Vector3 = t_node.global_position - my_pos
		rel.y = 0.0
		if rel.length_squared() <= 36.0:
			am.play_danfo_horn()
			return
