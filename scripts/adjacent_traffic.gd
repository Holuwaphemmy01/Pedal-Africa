class_name AdjacentTraffic
extends Node3D
## Drives main-road Lagos traffic (Danfo, BRT, and sedans) along RoutePath using
## AnimatableBody3D (sync_to_physics = true) with staggered lanes and loop safety.

@export var route_path: NodePath = NodePath("../../RoutePath")
@export var player_path: NodePath = NodePath("../../PlayerBike")
@export var loop_start_distance: float = 48.0
@export var loop_end_margin: float = 14.0
@export var min_player_wrap_clearance: float = 42.0
@export var min_traffic_wrap_gap: float = 42.0
@export var same_lane_min_gap: float = 22.0

var _curve: Curve3D = null
var _baked_len: float = 1800.0
var _player: Node3D = null

var _vehicles: Array[AnimatableBody3D] = []
var _start_distances: Array[float] = []
var _distances: Array[float] = []
var _base_lanes: Array[float] = []
var _lanes: Array[float] = []
var _base_speeds: Array[float] = []
var _effective_speeds: Array[float] = []
var _hazard_zones: Array[Dictionary] = []


func _ready() -> void:
	var path_node := get_node_or_null(route_path) as Path3D
	if path_node and path_node.curve:
		_curve = path_node.curve
		_baked_len = maxf(10.0, _curve.get_baked_length())

	_player = get_node_or_null(player_path) as Node3D

	var hazards_root := get_parent().get_node_or_null("RoadHazards")
	if hazards_root:
		for hz in hazards_root.get_children():
			if hz is Node3D and hz.has_meta("hazard_distance"):
				_hazard_zones.append({
					"dist": float(hz.get_meta("hazard_distance", 0.0)),
					"lane": float(hz.get_meta("lane_offset", 4.3)),
				})

	for child in get_children():
		if child is AnimatableBody3D:
			var body := child as AnimatableBody3D
			body.sync_to_physics = true
			body.add_to_group("traffic")
			var dist: float = float(body.get_meta("start_distance", 60.0))
			var lane: float = float(body.get_meta("lane_offset", -3.4))
			var spd: float = float(body.get_meta("vehicle_speed", 8.0))
			_vehicles.append(body)
			_start_distances.append(dist)
			_distances.append(dist)
			_base_lanes.append(lane)
			_lanes.append(lane)
			_base_speeds.append(spd)
			_effective_speeds.append(spd)
			_place_vehicle(_vehicles.size() - 1)


func reset_traffic() -> void:
	for i in range(_vehicles.size()):
		_distances[i] = _start_distances[i]
		_lanes[i] = _base_lanes[i]
		_effective_speeds[i] = _base_speeds[i]
		_vehicles[i].set_meta("vehicle_speed", _base_speeds[i])
		_place_vehicle(i)


func _physics_process(delta: float) -> void:
	if get_tree().paused or not _curve:
		return

	var wrap_end: float = maxf(loop_start_distance + 20.0, _baked_len - loop_end_margin)
	var player_dist: float = -1.0
	if _player:
		if _player.has_method("get_cached_path_offset"):
			player_dist = float(_player.get_cached_path_offset())
		else:
			var local_p: Vector3 = _curve_local_pos(_player.global_position)
			player_dist = _curve.get_closest_offset(local_p)

	for i in range(_vehicles.size()):
		var target_lane: float = _compute_hazard_clear_lane(_distances[i], _base_lanes[i])
		_lanes[i] = move_toward(_lanes[i], target_lane, 3.2 * delta)
		var spd: float = _compute_lane_safe_speed(i)
		_effective_speeds[i] = spd
		_vehicles[i].set_meta("vehicle_speed", spd)

		_distances[i] += spd * delta
		if _distances[i] > wrap_end:
			var next_d: float = loop_start_distance
			if player_dist >= 0.0 and absf(next_d - player_dist) < min_player_wrap_clearance:
				# Place safely ahead while staying clear of the 0-45m start spawn zone
				next_d = maxf(loop_start_distance, player_dist + min_player_wrap_clearance)
			# Ensure wrapped vehicle keeps safe longitudinal clearance from neighboring traffic
			for attempt in range(8):
				var blocked: bool = false
				for j in range(_vehicles.size()):
					if j != i and absf(_distances[j] - next_d) < min_traffic_wrap_gap:
						blocked = true
						break
				if not blocked:
					break
				next_d += min_traffic_wrap_gap
			_distances[i] = clampf(next_d, loop_start_distance, wrap_end - 20.0)

		_place_vehicle(i)


func _compute_hazard_clear_lane(dist: float, base_lane: float) -> float:
	for hz in _hazard_zones:
		var hz_d: float = float(hz.dist)
		var hz_lane: float = float(hz.lane)
		if dist >= hz_d - 34.0 and dist <= hz_d + 14.0:
			if absf(base_lane - hz_lane) < 3.4:
				# Merge cleanly to open opposite lane while passing roadwork zone
				return -3.40 if hz_lane > 0.0 else 3.40
	return base_lane


func _compute_lane_safe_speed(idx: int) -> float:
	var my_d: float = _distances[idx]
	var my_lane: float = _lanes[idx]
	var target_spd: float = _base_speeds[idx]

	for j in range(_vehicles.size()):
		if j == idx:
			continue
		if absf(_lanes[j] - my_lane) > 1.5:
			continue
		var gap: float = _distances[j] - my_d
		if gap > 0.5 and gap < same_lane_min_gap:
			target_spd = minf(target_spd, _effective_speeds[j] * 0.95)
	return maxf(4.0, target_spd)


func _place_vehicle(idx: int) -> void:
	if not _curve:
		return
	var d: float = clampf(_distances[idx], 0.0, _baked_len)
	var pos: Vector3 = _curve.sample_baked(d)
	var fwd: Vector3
	if d + 0.5 <= _baked_len:
		fwd = _curve.sample_baked(d + 0.5) - pos
	else:
		fwd = pos - _curve.sample_baked(maxf(0.0, d - 0.5))
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)

	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var yaw: float = atan2(-fwd.x, -fwd.z)
	_vehicles[idx].global_transform = Transform3D(Basis(Vector3.UP, yaw), pos + right * _lanes[idx])


func _curve_local_pos(world_pos: Vector3) -> Vector3:
	var path_node := get_node_or_null(route_path) as Path3D
	return path_node.to_local(world_pos) if path_node else world_pos
