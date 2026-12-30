class_name AdjacentTraffic
extends Node3D
## Drives main-road Lagos traffic (Danfo, BRT, and sedans) along RoutePath using
## AnimatableBody3D (sync_to_physics = true) with staggered lanes, rival-safe wrapping,
## and real-time obstacle bounds exposed for AI rival anti-clip avoidance.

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
var _half_lengths: Array[float] = []
var _half_widths: Array[float] = []
var _hazard_zones: Array[Dictionary] = []
var _obstacle_bounds: Array[Dictionary] = []
var _crowd_factory := LagosCrowdFactory.new()
var _nearest_traffic_buf: PackedVector3Array = PackedVector3Array()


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
				var h_half_w: float = 1.05
				var h_half_l: float = 2.35
				var col_shape := hz.get_node_or_null("HazardCollider/CollisionShape3D") as CollisionShape3D
				if col_shape and col_shape.shape is BoxShape3D:
					var bsz: Vector3 = (col_shape.shape as BoxShape3D).size
					h_half_w = bsz.x * 0.5
					h_half_l = bsz.z * 0.5
				_hazard_zones.append({
					"dist": float(hz.get_meta("hazard_distance", 0.0)),
					"lane": float(hz.get_meta("lane_offset", 5.1)),
					"half_width": h_half_w,
					"half_length": h_half_l,
				})

	for child in get_children():
		if child is AnimatableBody3D:
			var body := child as AnimatableBody3D
			body.sync_to_physics = true
			body.add_to_group("traffic")
			var dist: float = float(body.get_meta("start_distance", 60.0))
			var lane: float = float(body.get_meta("lane_offset", -3.4))
			var spd: float = float(body.get_meta("vehicle_speed", 8.0))
			var dims: Vector2 = _read_vehicle_half_extents(body)
			_vehicles.append(body)
			_start_distances.append(dist)
			_distances.append(dist)
			_base_lanes.append(lane)
			_lanes.append(lane)
			_base_speeds.append(spd)
			_effective_speeds.append(spd)
			_half_widths.append(dims.x)
			_half_lengths.append(dims.y)
			_place_vehicle(_vehicles.size() - 1)

	_spawn_extra_lagos_vehicles()
	_init_obstacle_bounds()
	_sync_obstacle_bounds()


func _spawn_extra_lagos_vehicles() -> void:
	# Add Keke Napeps, Compact SUVs, and a Lagos Taxi into verified open longitudinal gaps (>= 34m)
	var specs: Array[Dictionary] = [
		{"kind": "keke", "dist": 102.0, "lane": 1.85, "speed": 7.4, "w": 1.32, "h": 1.62, "l": 2.50},
		{"kind": "suv", "dist": 380.0, "lane": -3.20, "speed": 9.3, "w": 1.94, "h": 1.75, "l": 4.50},
		{"kind": "keke", "dist": 690.0, "lane": -1.85, "speed": 7.2, "w": 1.32, "h": 1.62, "l": 2.50},
		{"kind": "taxi", "dist": 990.0, "lane": 3.20, "speed": 9.6, "w": 1.82, "h": 1.45, "l": 4.10},
		{"kind": "suv", "dist": 1310.0, "lane": 3.20, "speed": 9.1, "w": 1.94, "h": 1.75, "l": 4.50},
		{"kind": "keke", "dist": 1585.0, "lane": 1.85, "speed": 7.6, "w": 1.32, "h": 1.62, "l": 2.50},
	]
	_crowd_factory.ensure_init()
	for i in range(specs.size()):
		var sp: Dictionary = specs[i]
		var target_d: float = float(sp.dist)
		# Verify >= 32m longitudinal gap from existing main-road vehicles so no side-by-side roadblock occurs
		for attempt in range(8):
			var clear: bool = true
			for existing_d in _distances:
				if absf(existing_d - target_d) < 32.0:
					clear = false
					break
			if clear:
				break
			target_d = fmod(target_d + 36.0, maxf(100.0, _baked_len - 40.0))
			if target_d < 60.0:
				target_d = 60.0

		var body := AnimatableBody3D.new()
		body.name = "TrafficExtra_%s_%02d" % [str(sp.kind).capitalize(), i]
		body.collision_layer = 4
		body.collision_mask = 0
		body.sync_to_physics = true
		body.add_to_group("traffic")
		body.set_meta("start_distance", target_d)
		body.set_meta("lane_offset", float(sp.lane))
		body.set_meta("vehicle_speed", float(sp.speed))

		var col := CollisionShape3D.new()
		col.name = "CollisionShape3D"
		var box := BoxShape3D.new()
		box.size = Vector3(float(sp.w), float(sp.h), float(sp.l))
		col.shape = box
		col.position = Vector3(0.0, float(sp.h) * 0.5, 0.0)
		body.add_child(col)

		var visual: Node3D
		match str(sp.kind):
			"keke":
				visual = _crowd_factory.build_keke_napep(false)
			"taxi":
				visual = _crowd_factory.build_sedan(i, true, false)
			_:
				visual = _crowd_factory.build_suv(i + 1, false)
		body.add_child(visual)
		add_child(body)

		_vehicles.append(body)
		_start_distances.append(target_d)
		_distances.append(target_d)
		_base_lanes.append(float(sp.lane))
		_lanes.append(float(sp.lane))
		_base_speeds.append(float(sp.speed))
		_effective_speeds.append(float(sp.speed))
		_half_widths.append(float(sp.w) * 0.5)
		_half_lengths.append(float(sp.l) * 0.5)
		_place_vehicle(_vehicles.size() - 1)


func _read_vehicle_half_extents(body: AnimatableBody3D) -> Vector2:
	var col := body.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col and col.shape is BoxShape3D:
		var sz: Vector3 = (col.shape as BoxShape3D).size
		return Vector2(sz.x * 0.5, sz.z * 0.5)
	if "BRT" in body.name:
		return Vector2(1.40, 5.25)
	if "Danfo" in body.name:
		return Vector2(1.10, 2.25)
	return Vector2(0.95, 2.10)


func _init_obstacle_bounds() -> void:
	_obstacle_bounds.clear()
	for i in range(_vehicles.size()):
		_obstacle_bounds.append({
			"offset": _distances[i],
			"lane": _lanes[i],
			"speed": _effective_speeds[i],
			"half_length": _half_lengths[i],
			"half_width": _half_widths[i],
			"is_hazard": false,
		})
	for hz in _hazard_zones:
		_obstacle_bounds.append({
			"offset": float(hz.dist),
			"lane": float(hz.lane),
			"speed": 0.0,
			"half_length": float(hz.half_length),
			"half_width": float(hz.half_width),
			"is_hazard": true,
		})


func _sync_obstacle_bounds() -> void:
	for i in range(_vehicles.size()):
		var entry: Dictionary = _obstacle_bounds[i]
		entry.offset = _distances[i]
		entry.lane = _lanes[i]
		entry.speed = _effective_speeds[i]


## Returns the live per-frame bounds of all moving traffic + stalled shoulder hazards.
func get_obstacle_bounds() -> Array[Dictionary]:
	return _obstacle_bounds


## Returns up to max_count nearest ahead main-road vehicle world positions for the GPS radar.
func get_nearest_ahead_positions(player_offset: float, max_count: int = 12) -> PackedVector3Array:
	_nearest_traffic_buf.clear()
	for i in range(_vehicles.size()):
		var ahead: float = _distances[i] - player_offset
		if ahead >= -20.0 and ahead <= 265.0:
			_nearest_traffic_buf.append(_vehicles[i].global_position)
			if _nearest_traffic_buf.size() >= max_count:
				break
	return _nearest_traffic_buf


func reset_traffic() -> void:
	for i in range(_vehicles.size()):
		_distances[i] = _start_distances[i]
		_lanes[i] = _base_lanes[i]
		_effective_speeds[i] = _base_speeds[i]
		_vehicles[i].set_meta("vehicle_speed", _base_speeds[i])
		_place_vehicle(i)
	_sync_obstacle_bounds()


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

	var rival_nodes: Array[Node] = get_tree().get_nodes_in_group("rivals")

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
				next_d = maxf(loop_start_distance, player_dist + min_player_wrap_clearance)
			# Ensure wrapped vehicle never spawns on top of neighboring traffic, player, or any rival
			for attempt in range(12):
				var blocked: bool = false
				if player_dist >= 0.0 and absf(next_d - player_dist) < min_player_wrap_clearance:
					blocked = true
				if not blocked:
					for r_node in rival_nodes:
						if is_instance_valid(r_node) and "current_distance" in r_node:
							if absf(float(r_node.get("current_distance")) - next_d) < min_player_wrap_clearance:
								blocked = true
								break
				if not blocked:
					for j in range(_vehicles.size()):
						if j != i and absf(_distances[j] - next_d) < min_traffic_wrap_gap:
							blocked = true
							break
				if not blocked:
					break
				next_d += min_traffic_wrap_gap
			_distances[i] = clampf(next_d, loop_start_distance, wrap_end - 20.0)

		_place_vehicle(i)

	_sync_obstacle_bounds()


func _compute_hazard_clear_lane(dist: float, base_lane: float) -> float:
	for hz in _hazard_zones:
		var hz_d: float = float(hz.dist)
		var hz_lane: float = float(hz.lane)
		if dist >= hz_d - 34.0 and dist <= hz_d + 14.0:
			if absf(base_lane - hz_lane) < 3.4:
				# Merge cleanly to open opposite lane while passing shoulder hazard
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
