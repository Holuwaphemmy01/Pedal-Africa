class_name GtaMinimap
extends Control
## Lightweight 2D vector GPS radar for Pedal Africa (Android GLES3 optimized).
## Caches RoutePath baked points once in X/Z ground space, throttles redraws to ~15 Hz,
## and reuses typed PackedArrays to avoid per-frame allocations.

const VIEW_AHEAD_METERS: float = 260.0
const CULL_RADIUS_SQ: float = 340.0 * 340.0
const REDRAW_INTERVAL_MS: int = 66 # ~15 Hz mobile radar cadence

const COL_BG: Color = Color(0.0431373, 0.054902, 0.0705882, 0.84)
const COL_GRID: Color = Color(0.16, 0.21, 0.26, 0.22)
const COL_BORDER: Color = Color(0.0, 0.658824, 0.588235, 0.85)
const COL_ASPHALT: Color = Color(0.24, 0.27, 0.31, 0.94)
const COL_ROUTE_LINE: Color = Color(0.0, 0.658824, 0.588235, 0.98)
const COL_HAZARD: Color = Color(1.0, 0.64, 0.06, 1.0)
const COL_DANFO: Color = Color(1.0, 0.756863, 0.027451, 1.0)
const COL_TRAFFIC_PIP: Color = Color(0.76, 0.80, 0.84, 0.72)
const COL_WHITE: Color = Color(0.972549, 0.980392, 0.988235, 1.0)
const COL_DARK: Color = Color(0.043, 0.055, 0.071, 1.0)

var _route_points_2d: PackedVector2Array = PackedVector2Array()
var _player_pos_2d: Vector2 = Vector2.ZERO
var _player_yaw: float = 0.0
var _finish_pos_2d: Vector2 = Vector2(0.0, -1800.0)
var _has_finish: bool = false
var _rival_pos_2d: PackedVector2Array = PackedVector2Array()
var _rival_cols: PackedColorArray = PackedColorArray()
var _hazards_2d: PackedVector2Array = PackedVector2Array()
var _traffic_2d: PackedVector2Array = PackedVector2Array()
var _last_redraw_ms: int = 0
var _last_route_idx: int = 0


func _ready() -> void:
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Caches RoutePath baked points once onto X/Z ground coordinates (strided for mobile speed).
func set_route_path(path: Path3D) -> void:
	_route_points_2d.clear()
	_last_route_idx = 0
	if not path or not path.curve:
		queue_redraw()
		return

	var baked: PackedVector3Array = path.curve.get_baked_points()
	var count: int = baked.size()
	if count == 0:
		queue_redraw()
		return

	# Keep every 2nd point (~5m spacing) plus final point for crisp low-vertex polylines
	var stride: int = 2 if count > 120 else 1
	var i: int = 0
	while i < count:
		var world_pt: Vector3 = path.to_global(baked[i])
		_route_points_2d.append(Vector2(world_pt.x, world_pt.z))
		i += stride
	if (count - 1) % stride != 0:
		var last_w: Vector3 = path.to_global(baked[count - 1])
		_route_points_2d.append(Vector2(last_w.x, last_w.z))

	var end_w: Vector3 = path.to_global(baked[count - 1])
	_finish_pos_2d = Vector2(end_w.x, end_w.z)
	_has_finish = true
	_last_redraw_ms = 0
	queue_redraw()


## Updates radar state and throttles redraws to ~15 Hz (paused when SceneTree is paused).
func update_radar(
	player_pos: Vector3,
	player_yaw: float,
	rivals: Array,
	hazards: Array,
	finish_pos: Vector3,
	traffic_positions: PackedVector3Array = PackedVector3Array()
) -> void:
	if is_inside_tree() and get_tree() and get_tree().paused:
		return

	var now_ms: int = Time.get_ticks_msec()
	if _last_redraw_ms > 0 and (now_ms - _last_redraw_ms) < REDRAW_INTERVAL_MS:
		return
	_last_redraw_ms = now_ms

	_player_pos_2d = Vector2(player_pos.x, player_pos.z)
	_player_yaw = player_yaw
	if finish_pos != Vector3.ZERO or not _has_finish:
		_finish_pos_2d = Vector2(finish_pos.x, finish_pos.z)
		_has_finish = true

	var r_count: int = rivals.size()
	if _rival_pos_2d.size() != r_count:
		_rival_pos_2d.resize(r_count)
		_rival_cols.resize(r_count)
	var r_idx: int = 0
	for r in rivals:
		if r is Node3D:
			var r_node := r as Node3D
			var r_col: Color = COL_WHITE
			if "jersey_color" in r_node:
				r_col = r_node.get("jersey_color")
			_rival_pos_2d[r_idx] = Vector2(r_node.global_position.x, r_node.global_position.z)
			_rival_cols[r_idx] = r_col
			r_idx += 1
		elif r is Dictionary and r.has("pos"):
			var p: Variant = r.pos
			_rival_pos_2d[r_idx] = Vector2(p.x, p.z) if p is Vector3 else (p as Vector2)
			_rival_cols[r_idx] = r.get("color", COL_WHITE)
			r_idx += 1
	if r_idx != _rival_pos_2d.size():
		_rival_pos_2d.resize(r_idx)
		_rival_cols.resize(r_idx)

	var h_count: int = hazards.size()
	if _hazards_2d.size() != h_count:
		_hazards_2d.resize(h_count)
	var h_idx: int = 0
	for h in hazards:
		if h is Node3D:
			var hp: Vector3 = (h as Node3D).global_position
			_hazards_2d[h_idx] = Vector2(hp.x, hp.z)
			h_idx += 1
		elif h is Vector3:
			_hazards_2d[h_idx] = Vector2(h.x, h.z)
			h_idx += 1
		elif h is Vector2:
			_hazards_2d[h_idx] = h
			h_idx += 1
	if h_idx != _hazards_2d.size():
		_hazards_2d.resize(h_idx)

	var t_count: int = mini(12, traffic_positions.size())
	if _traffic_2d.size() != t_count:
		_traffic_2d.resize(t_count)
	for ti in range(t_count):
		var tp: Vector3 = traffic_positions[ti]
		_traffic_2d[ti] = Vector2(tp.x, tp.z)

	queue_redraw()


func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 2.0 or h <= 2.0:
		return

	# 1. Matte charcoal backdrop + lightweight grid
	draw_rect(Rect2(Vector2.ZERO, size), COL_BG, true)
	var gx: float = 48.0
	while gx < w:
		draw_line(Vector2(gx, 0.0), Vector2(gx, h), COL_GRID, 1.0, false)
		gx += 48.0
	var gy: float = 48.0
	while gy < h:
		draw_line(Vector2(0.0, gy), Vector2(w, gy), COL_GRID, 1.0, false)
		gy += 48.0

	var anchor := Vector2(w * 0.5, h * 0.78)
	var px_per_m: float = (h * 0.76) / VIEW_AHEAD_METERS

	var sin_y: float = sin(_player_yaw)
	var cos_y: float = cos(_player_yaw)
	var fwd := Vector2(-sin_y, -cos_y)
	var right := Vector2(cos_y, -sin_y)

	# 2. Cached road ribbon + Lagoon Teal route centerline
	var pt_count: int = _route_points_2d.size()
	if pt_count >= 2:
		var best_idx: int = clampi(_last_route_idx, 0, pt_count - 1)
		var best_d2: float = (_route_points_2d[best_idx] - _player_pos_2d).length_squared()
		# Local window search first; fallback to full scan if teleported/reset
		var win_start: int = maxi(0, best_idx - 20)
		var win_end: int = mini(pt_count - 1, best_idx + 40)
		for idx in range(win_start, win_end + 1):
			var d2: float = (_route_points_2d[idx] - _player_pos_2d).length_squared()
			if d2 < best_d2:
				best_d2 = d2
				best_idx = idx
		if best_d2 > 2500.0:
			for idx in range(pt_count):
				var d2: float = (_route_points_2d[idx] - _player_pos_2d).length_squared()
				if d2 < best_d2:
					best_d2 = d2
					best_idx = idx
		_last_route_idx = best_idx

		var draw_start: int = maxi(0, best_idx - 16)
		var draw_end: int = mini(pt_count - 1, best_idx + 68)
		var visible_pts := PackedVector2Array()
		for i in range(draw_start, draw_end + 1):
			var rel: Vector2 = _route_points_2d[i] - _player_pos_2d
			if rel.length_squared() <= CULL_RADIUS_SQ:
				visible_pts.append(Vector2(
					anchor.x + rel.dot(right) * px_per_m,
					anchor.y - rel.dot(fwd) * px_per_m
				))
		if visible_pts.size() >= 2:
			draw_polyline(visible_pts, COL_ASPHALT, 10.0, false)
			draw_polyline(visible_pts, COL_ROUTE_LINE, 2.5, true)

	# 3. Checkered finish line marker
	if _has_finish:
		var f_rel: Vector2 = _finish_pos_2d - _player_pos_2d
		if f_rel.length_squared() <= CULL_RADIUS_SQ:
			var f_pt := Vector2(anchor.x + f_rel.dot(right) * px_per_m, anchor.y - f_rel.dot(fwd) * px_per_m)
			_draw_finish_marker(f_pt)

	# 4. Roadwork / stalled-Danfo hazard amber triangles
	for h_pt in _hazards_2d:
		var h_rel: Vector2 = h_pt - _player_pos_2d
		if h_rel.length_squared() <= CULL_RADIUS_SQ:
			var sp := Vector2(anchor.x + h_rel.dot(right) * px_per_m, anchor.y - h_rel.dot(fwd) * px_per_m)
			var tri := PackedVector2Array([
				sp + Vector2(0.0, -5.5),
				sp + Vector2(5.0, 4.0),
				sp + Vector2(-5.0, 4.0),
			])
			draw_colored_polygon(tri, COL_HAZARD)

	# 4b. Nearest ahead main-road traffic vehicles (subtle muted-grey rectangular blips)
	for t_pt in _traffic_2d:
		var t_rel: Vector2 = t_pt - _player_pos_2d
		if t_rel.length_squared() <= CULL_RADIUS_SQ:
			var sp := Vector2(anchor.x + t_rel.dot(right) * px_per_m, anchor.y - t_rel.dot(fwd) * px_per_m)
			draw_rect(Rect2(sp - Vector2(2.0, 3.0), Vector2(4.0, 6.0)), COL_TRAFFIC_PIP, true)

	# 5. Rival cyclist colored dots
	for i in range(_rival_pos_2d.size()):
		var r_rel: Vector2 = _rival_pos_2d[i] - _player_pos_2d
		if r_rel.length_squared() <= CULL_RADIUS_SQ:
			var sp := Vector2(anchor.x + r_rel.dot(right) * px_per_m, anchor.y - r_rel.dot(fwd) * px_per_m)
			draw_circle(sp, 5.0, COL_DARK)
			draw_circle(sp, 3.6, _rival_cols[i])

	# 6. Player chevron pointing UP at anchor
	var chevron := PackedVector2Array([
		anchor + Vector2(0.0, -9.0),
		anchor + Vector2(7.0, 6.5),
		anchor + Vector2(0.0, 2.5),
		anchor + Vector2(-7.0, 6.5),
	])
	draw_colored_polygon(chevron, COL_DANFO)
	draw_polyline(PackedVector2Array([chevron[0], chevron[1], chevron[2], chevron[3], chevron[0]]), COL_WHITE, 1.5, true)

	# 7. Crisp sharp outer frame border
	draw_rect(Rect2(Vector2(1.0, 1.0), size - Vector2(2.0, 2.0)), COL_BORDER, false, 2.0)


func _draw_finish_marker(center: Vector2) -> void:
	var cell: float = 4.0
	var top_left := center - Vector2(cell * 2.0, cell)
	draw_rect(Rect2(top_left - Vector2(1.5, 1.5), Vector2(cell * 4.0 + 3.0, cell * 2.0 + 3.0)), COL_DANFO, true)
	for row in range(2):
		for col in range(4):
			var c: Color = COL_WHITE if ((row + col) % 2 == 0) else COL_DARK
			draw_rect(Rect2(top_left + Vector2(col * cell, row * cell), Vector2(cell, cell)), c, true)
