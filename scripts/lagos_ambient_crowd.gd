class_name LagosAmbientCrowd
extends Node3D
## Populates and animates Lagos Expressway ambient life with ZERO physics colliders
## and strict distance culling (Android GLES3 mobile optimized):
## - 32 bumper-to-bumper outer service-lane "go-slow" vehicles (|lat| = 14.0..17.4 m)
## - 32 bus-stop commuters at Track/BusStops shelters
## - 40 strolling sidewalk pedestrians (|lat| >= 8.8 m)
## - 28 outer-lane traffic hawkers weaving between jammed vehicles carrying Lagos goods
## - 4 reactive edge-curb hawkers (|lat| = 5.35 m, zero collision, step back to 7.8 m on approach)

const CULL_BEHIND_M: float = 190.0
const CULL_AHEAD_M: float = 250.0
const ANIM_RANGE_M: float = 155.0

var _curve: Curve3D = null
var _route_path: Path3D = null
var _player: Node3D = null
var _baked_len: float = 1800.0
var _factory := LagosCrowdFactory.new()
var _time: float = 0.0

# Pooled ambient arrays (no get_closest_offset() ever called!)
var _jam_vehicles: Array[Dictionary] = []
var _pedestrians: Array[Dictionary] = []
var _commuters: Array[Dictionary] = []
var _hawkers: Array[Dictionary] = []
var _edge_hawkers: Array[Dictionary] = []


func setup(route_path: Path3D, player: Node3D, bus_stops_root: Node3D) -> void:
	_route_path = route_path
	_player = player
	if not _route_path or not _route_path.curve:
		return
	_curve = _route_path.curve
	_baked_len = maxf(10.0, _curve.get_baked_length())
	_factory.ensure_init()

	_spawn_outer_lane_jam()
	_spawn_bus_stop_commuters(bus_stops_root)
	_spawn_sidewalk_pedestrians()
	_spawn_outer_traffic_hawkers()
	_spawn_edge_curb_hawkers()


func _spawn_outer_lane_jam() -> void:
	# 32 bumper-to-bumper crawling vehicles across Left (-14.2, -17.4) & Right (+14.0, +17.2) service lanes
	var lanes: Array[float] = [-14.2, -17.4, 14.0, 17.2]
	var total_jam: int = 32
	for i in range(total_jam):
		var lane: float = lanes[i % lanes.size()]
		var off: float = fmod(35.0 + float(i) * 54.0 + float((i % 3) * 7), _baked_len - 30.0)
		var veh: Node3D
		match i % 6:
			0:
				veh = _factory.build_lowpoly_danfo(i % 12 == 0, false)
			1:
				veh = _factory.build_sedan(i, true, false) # Lagos Taxi
			2:
				veh = _factory.build_keke_napep(false)
			3:
				veh = _factory.build_suv(i, false)
			4:
				veh = _factory.build_sedan(i, false, false)
			_:
				veh = _factory.build_lowpoly_brt(false)
		veh.name = "JamVeh_%02d" % i
		add_child(veh)
		_jam_vehicles.append({
			"node": veh,
			"offset": off,
			"lane": lane,
			"base_speed": 1.6 + float(i % 5) * 0.65,
			"wave_phase": float(i) * 0.85,
		})


func _spawn_bus_stop_commuters(bus_stops_root: Node3D) -> void:
	if not bus_stops_root:
		return
	var idx: int = 0
	for stop in bus_stops_root.get_children():
		if not (stop is Node3D):
			continue
		var s_node := stop as Node3D
		var local_p: Vector3 = _route_path.to_local(s_node.global_position)
		var stop_off: float = _curve.get_closest_offset(local_p)
		for k in range(4):
			var h: Dictionary = _factory.build_human(idx * 7 + k, false, 0)
			var person := h.root as Node3D
			person.name = "Commuter_%02d_%d" % [idx, k]
			# Cluster neatly inside/beside shelter facing the service lane
			var jitter := Vector3(float(k - 1.5) * 0.85, 0.0, -0.55 if (k % 2 == 0) else 0.45)
			var world_p: Vector3 = s_node.global_transform * jitter
			world_p.y = 0.0
			add_child(person)
			person.global_position = world_p
			person.rotation.y = s_node.rotation.y
			_commuters.append({
				"root": person,
				"arm_l": h.arm_l,
				"arm_r": h.arm_r,
				"offset": stop_off,
				"phase": float(idx * 4 + k) * 1.1,
			})
		idx += 1


func _spawn_sidewalk_pedestrians() -> void:
	# 40 strolling pedestrians strictly on sidewalks/verges (|lat| = 9.0..10.2 or 20.3..21.1, always >= 8.2 m)
	var sidewalk_lanes: Array[float] = [-9.4, 9.4, -20.5, 20.5]
	for i in range(40):
		var h: Dictionary = _factory.build_human(100 + i, false, 0)
		var person := h.root as Node3D
		person.name = "Ped_%02d" % i
		add_child(person)
		var lane: float = sidewalk_lanes[i % sidewalk_lanes.size()] + (0.35 if (i % 8 < 4) else -0.35)
		var dir: float = 1.0 if (i % 2 == 0) else -1.0
		_pedestrians.append({
			"root": person,
			"arm_l": h.arm_l,
			"arm_r": h.arm_r,
			"leg_l": h.leg_l,
			"leg_r": h.leg_r,
			"offset": fmod(25.0 + float(i) * 43.0, _baked_len - 20.0),
			"lane": lane,
			"dir": dir,
			"speed": 1.15 + float(i % 4) * 0.22,
			"phase": float(i) * 0.7,
		})


func _spawn_outer_traffic_hawkers() -> void:
	# 28 iconic Lagos traffic hawkers weaving between the jammed service-lane columns (-15.8 m / +15.6 m)
	for i in range(28):
		var goods_type: int = i % 5
		var h: Dictionary = _factory.build_human(200 + i, true, goods_type)
		var person := h.root as Node3D
		person.name = "Hawker_%02d" % i
		add_child(person)
		var is_left: bool = (i % 2 == 0)
		var base_lane: float = -15.8 if is_left else 15.6
		_hawkers.append({
			"root": person,
			"arm_l": h.arm_l,
			"arm_r": h.arm_r,
			"leg_l": h.leg_l,
			"leg_r": h.leg_r,
			"offset": fmod(50.0 + float(i) * 62.0, _baked_len - 30.0),
			"base_lane": base_lane,
			"dir": -1.0 if (i % 3 == 0) else 1.0,
			"phase": float(i) * 1.3,
		})


func _spawn_edge_curb_hawkers() -> void:
	# 4 reactive edge-curb hawkers on straight stretches (|lat| = 5.35 m, ZERO collision, step back to 7.8 m)
	var spots: Array[Dictionary] = [
		{"off": 115.0, "sign": 1.0, "goods": 0},
		{"off": 570.0, "sign": -1.0, "goods": 1},
		{"off": 1140.0, "sign": 1.0, "goods": 2},
		{"off": 1590.0, "sign": -1.0, "goods": 3},
	]
	for i in range(spots.size()):
		var sp: Dictionary = spots[i]
		var h: Dictionary = _factory.build_human(300 + i, true, int(sp.goods))
		var person := h.root as Node3D
		person.name = "EdgeHawker_%02d" % i
		add_child(person)
		var side_sign: float = float(sp.sign)
		_edge_hawkers.append({
			"root": person,
			"arm_l": h.arm_l,
			"arm_r": h.arm_r,
			"leg_l": h.leg_l,
			"leg_r": h.leg_r,
			"offset": float(sp.off),
			"side_sign": side_sign,
			"current_lane": side_sign * 5.35,
			"phase": float(i) * 1.7,
		})


func _process(delta: float) -> void:
	if get_tree().paused or not _curve:
		return
	_time += delta

	var player_off: float = 0.0
	if _player and _player.has_method("get_cached_path_offset"):
		player_off = float(_player.get_cached_path_offset())

	var min_vis: float = player_off - CULL_BEHIND_M
	var max_vis: float = player_off + CULL_AHEAD_M

	# 1. Outer service-lane bumper-to-bumper go-slow traffic
	for v in _jam_vehicles:
		var wave: float = 0.25 + 0.75 * maxf(0.0, sin(_time * 0.55 + float(v.wave_phase)))
		var off: float = float(v.offset) + float(v.base_speed) * wave * delta
		if off > _baked_len - 15.0:
			off = 25.0
		v.offset = off
		var node := v.node as Node3D
		var in_range: bool = (off >= min_vis and off <= max_vis)
		if node.visible != in_range:
			node.visible = in_range
		if in_range:
			_place_on_curve(node, off, float(v.lane), 0.0)

	# 2. Bus-stop commuters (static world pos, subtle idle shift within 155m)
	for c in _commuters:
		var off: float = float(c.offset)
		var root_n := c.root as Node3D
		var in_range: bool = (off >= min_vis and off <= max_vis)
		if root_n.visible != in_range:
			root_n.visible = in_range
		if in_range and absf(off - player_off) <= ANIM_RANGE_M:
			var sway: float = sin(_time * 2.1 + float(c.phase)) * 0.08
			(c.arm_l as Node3D).rotation.x = sway
			(c.arm_r as Node3D).rotation.x = -sway

	# 3. Sidewalk pedestrians strolling in both directions
	for p in _pedestrians:
		var off: float = float(p.offset) + float(p.dir) * float(p.speed) * delta
		if off > _baked_len - 15.0:
			off = 20.0
		elif off < 15.0:
			off = _baked_len - 20.0
		p.offset = off
		var root_n := p.root as Node3D
		var in_range: bool = (off >= min_vis and off <= max_vis)
		if root_n.visible != in_range:
			root_n.visible = in_range
		if in_range:
			var yaw_extra: float = 0.0 if float(p.dir) > 0.0 else PI
			_place_on_curve(root_n, off, float(p.lane), yaw_extra)
			if absf(off - player_off) <= ANIM_RANGE_M:
				var stride: float = sin(_time * 5.2 + float(p.phase)) * 0.48
				(p.leg_l as Node3D).rotation.x = stride
				(p.leg_r as Node3D).rotation.x = -stride
				(p.arm_l as Node3D).rotation.x = -stride * 0.75
				(p.arm_r as Node3D).rotation.x = stride * 0.75

	# 4. Outer service-lane traffic hawkers (walk between jammed cars, pause & wave at windows)
	for hk in _hawkers:
		var cycle: float = fmod(_time + float(hk.phase), 6.0)
		var is_waving: bool = (cycle > 3.6)
		var off: float = float(hk.offset)
		if not is_waving:
			off += float(hk.dir) * 1.15 * delta
			if off > _baked_len - 20.0:
				off = 30.0
			elif off < 25.0:
				off = _baked_len - 25.0
			hk.offset = off
		var root_n := hk.root as Node3D
		var in_range: bool = (off >= min_vis and off <= max_vis)
		if root_n.visible != in_range:
			root_n.visible = in_range
		if in_range:
			var weave_lat: float = float(hk.base_lane) + sin(_time * 0.9 + float(hk.phase)) * 0.45
			var yaw_extra: float = (PI * 0.5 if float(hk.base_lane) < 0.0 else -PI * 0.5) if is_waving else (0.0 if float(hk.dir) > 0.0 else PI)
			_place_on_curve(root_n, off, weave_lat, yaw_extra)
			if absf(off - player_off) <= ANIM_RANGE_M:
				if is_waving:
					(hk.leg_l as Node3D).rotation.x = 0.0
					(hk.leg_r as Node3D).rotation.x = 0.0
					(hk.arm_l as Node3D).rotation.x = -0.15
					(hk.arm_r as Node3D).rotation.x = -1.15 + sin(_time * 8.0 + float(hk.phase)) * 0.35
				else:
					var stride: float = sin(_time * 4.8 + float(hk.phase)) * 0.40
					(hk.leg_l as Node3D).rotation.x = stride
					(hk.leg_r as Node3D).rotation.x = -stride
					(hk.arm_l as Node3D).rotation.x = -stride * 0.55
					(hk.arm_r as Node3D).rotation.x = -0.35 # steadying goods/hand

	# 5. Reactive edge-curb hawkers (step cleanly onto sidewalk verge when player nears within 7.5m)
	for eh in _edge_hawkers:
		var off: float = float(eh.offset)
		var root_n := eh.root as Node3D
		var in_range: bool = (off >= min_vis and off <= max_vis)
		if root_n.visible != in_range:
			root_n.visible = in_range
		if in_range:
			var side_s: float = float(eh.side_sign)
			var ahead_gap: float = off - player_off
			var player_near: bool = (ahead_gap > -4.0 and ahead_gap < 8.5)
			var target_lat: float = side_s * (7.80 if player_near else 5.35)
			eh.current_lane = move_toward(float(eh.current_lane), target_lat, 5.2 * delta)
			var face_road_yaw: float = -PI * 0.5 if side_s > 0.0 else PI * 0.5
			_place_on_curve(root_n, off, float(eh.current_lane), face_road_yaw)
			if absf(off - player_off) <= ANIM_RANGE_M:
				(eh.arm_r as Node3D).rotation.x = -1.10 + sin(_time * 7.5 + float(eh.phase)) * 0.30
				var stepping: float = absf(float(eh.current_lane) - target_lat)
				var step_swing: float = sin(_time * 9.0) * 0.45 if stepping > 0.08 else 0.0
				(eh.leg_l as Node3D).rotation.x = step_swing
				(eh.leg_r as Node3D).rotation.x = -step_swing


func _place_on_curve(node: Node3D, dist: float, lane_offset: float, yaw_extra: float) -> void:
	var d: float = clampf(dist, 0.0, _baked_len)
	var pos: Vector3 = _curve.sample_baked(d)
	var fwd: Vector3
	if d + 0.5 <= _baked_len:
		fwd = _curve.sample_baked(d + 0.5) - pos
	else:
		fwd = pos - _curve.sample_baked(maxf(0.0, d - 0.5))
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)
	var right := Vector3(-fwd.z, 0.0, fwd.x).normalized()
	var yaw: float = atan2(-fwd.x, -fwd.z) + yaw_extra
	var wpos: Vector3 = _route_path.to_global(pos + right * lane_offset)
	wpos.y = 0.0
	node.global_transform = Transform3D(Basis(Vector3.UP, yaw), wpos)
