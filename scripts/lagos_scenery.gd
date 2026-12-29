@tool
class_name LagosScenery
extends Node3D
## Procedurally populates Lagos street details along RoutePath using MultiMeshInstance3D
## batches and shared procedural NoiseTexture2D materials for mobile Compatibility performance.

@export var route_path: NodePath = NodePath("../../RoutePath")
@export var runoff_length: float = 40.0

@export_group("Shared PBR Materials")
@export var mat_curb_white_override: StandardMaterial3D
@export var mat_curb_black_override: StandardMaterial3D
@export var mat_concrete_override: StandardMaterial3D
@export var mat_slab_override: StandardMaterial3D
@export var mat_terra_override: StandardMaterial3D
@export var mat_cream_override: StandardMaterial3D
@export var mat_ochre_override: StandardMaterial3D

var _rng := RandomNumberGenerator.new()


class TrackSample:
	var pos: Vector3
	var fwd: Vector3
	var left: Vector3
	var basis: Basis


func _ready() -> void:
	rebuild_scenery()


func rebuild_scenery() -> void:
	_clear_children()
	var path_node: Path3D = get_node_or_null(route_path) as Path3D
	if not path_node or not path_node.curve or path_node.curve.get_point_count() < 2:
		return

	_rng.seed = 20260401
	var curve: Curve3D = path_node.curve
	var baked_len: float = curve.get_baked_length()
	var total_len: float = baked_len + runoff_length

	# Shared PBR materials (use scene-shared resources when provided to minimize draw calls)
	var mat_lane_white := _make_mat(Color(0.80, 0.784, 0.753), 0.88, 0.0)
	var mat_white: StandardMaterial3D = mat_curb_white_override if mat_curb_white_override else _make_concrete_pbr(Color(1.55, 1.52, 1.46), 0.88, 0.45)
	var mat_black: StandardMaterial3D = mat_curb_black_override if mat_curb_black_override else _make_concrete_pbr(Color(0.20, 0.21, 0.23), 0.88, 0.45)
	var mat_concrete: StandardMaterial3D = mat_concrete_override if mat_concrete_override else _make_concrete_pbr(Color(1.05, 1.02, 0.98), 0.90, 0.35)
	var mat_slab: StandardMaterial3D = mat_slab_override if mat_slab_override else _make_concrete_pbr(Color(1.12, 1.09, 1.04), 0.92, 0.28)
	var mat_silver := _make_mat(Color(0.58, 0.61, 0.64), 0.45, 0.55)
	var mat_lamp := _make_emissive_mat(Color(0.95, 0.84, 0.60), Color(1.0, 0.82, 0.48), 0.9)
	var mat_trunk := _make_mat(Color(0.32, 0.22, 0.14), 0.94, 0.0)
	var mat_frond := _make_noise_mat(Color(0.176, 0.353, 0.153), Color(0.227, 0.420, 0.196), 0.82, 0.12, 0.5)
	var mat_terra: StandardMaterial3D = mat_terra_override if mat_terra_override else _make_concrete_pbr(Color(1.25, 0.56, 0.38), 0.90, 0.16)
	var mat_cream: StandardMaterial3D = mat_cream_override if mat_cream_override else _make_concrete_pbr(Color(1.48, 1.43, 1.35), 0.90, 0.16)
	var mat_ochre: StandardMaterial3D = mat_ochre_override if mat_ochre_override else _make_concrete_pbr(Color(1.42, 1.00, 0.44), 0.90, 0.16)
	var mat_window := _make_mat(Color(0.11, 0.15, 0.19), 0.35, 0.15)
	var mat_corrugated := _make_mat(Color(0.38, 0.35, 0.33), 0.72, 0.28)
	var mat_danfo_yellow := _make_mat(Color(0.86, 0.64, 0.04), 0.72, 0.0)
	var mat_teal := _make_mat(Color(0.03, 0.46, 0.43), 0.74, 0.0)
	var mat_coral := _make_mat(Color(0.70, 0.21, 0.19), 0.76, 0.0)
	var mat_blue := _make_mat(Color(0.11, 0.32, 0.62), 0.74, 0.0)

	# Transform lists for MultiMeshInstance3D batches
	var x_dashes: Array[Transform3D] = []
	var x_edge_lines: Array[Transform3D] = []
	var x_curbs_white: Array[Transform3D] = []
	var x_curbs_black: Array[Transform3D] = []
	var x_jersey_base: Array[Transform3D] = []
	var x_jersey_top: Array[Transform3D] = []
	var x_slabs: Array[Transform3D] = []

	var x_poles: Array[Transform3D] = []
	var x_arm_curves: Array[Transform3D] = []
	var x_lamp_heads: Array[Transform3D] = []

	var x_palm_trunks: Array[Transform3D] = []
	var x_palm_fronds: Array[Transform3D] = []

	var x_bldg_terra: Array[Transform3D] = []
	var x_bldg_cream: Array[Transform3D] = []
	var x_bldg_ochre: Array[Transform3D] = []
	var x_bldg_win: Array[Transform3D] = []
	var x_bldg_ledge: Array[Transform3D] = []

	var x_shop_bodies: Array[Transform3D] = []
	var x_shop_roofs: Array[Transform3D] = []
	var x_umb_poles: Array[Transform3D] = []
	var x_umb_yellow: Array[Transform3D] = []
	var x_umb_teal: Array[Transform3D] = []
	var x_umb_coral: Array[Transform3D] = []
	var x_umb_blue: Array[Transform3D] = []

	var x_bb_posts: Array[Transform3D] = []
	var x_bb_boards_teal: Array[Transform3D] = []
	var x_bb_boards_yellow: Array[Transform3D] = []

	# 1. Center dashed lines (every 9m)
	var d: float = 5.0
	while d < total_len - 4.0:
		var s := _sample(curve, baked_len, d)
		x_dashes.append(Transform3D(s.basis, s.pos + Vector3(0, 0.016, 0)))
		d += 9.0

	# 2. Solid white outer edge lines (every 3.0m, 3.1m long for seamless curve coverage)
	d = 1.5
	while d < total_len - 2.0:
		var s := _sample(curve, baked_len, d)
		x_edge_lines.append(Transform3D(s.basis, s.pos + s.left * 6.55 + Vector3(0, 0.015, 0)))
		x_edge_lines.append(Transform3D(s.basis, s.pos - s.left * 6.55 + Vector3(0, 0.015, 0)))
		d += 3.0

	# 3. Alternating black & white curbs on racing edges + outer median/service edges
	d = 1.2
	var curb_idx: int = 0
	var curb_offsets: Array[float] = [6.95, 11.95, -6.95, -11.35, -19.65]
	while d < total_len - 2.0:
		var s := _sample(curve, baked_len, d)
		for off: float in curb_offsets:
			var xf: Transform3D = Transform3D(s.basis, s.pos + s.left * off + Vector3(0, 0.11, 0))
			if curb_idx % 2 == 0:
				x_curbs_white.append(xf)
			else:
				x_curbs_black.append(xf)
		curb_idx += 1
		d += 2.2

	# 4. Concrete Jersey-style median barriers on right median (-7.65 along left = +7.65 right)
	d = 1.5
	while d < total_len - 2.0:
		var s := _sample(curve, baked_len, d)
		var base_pos: Vector3 = s.pos - s.left * 7.65
		x_jersey_base.append(Transform3D(s.basis, base_pos + Vector3(0, 0.18, 0)))
		x_jersey_top.append(Transform3D(s.basis, base_pos + Vector3(0, 0.76, 0)))
		d += 2.95

	# 5. Occasional concrete walkway slabs on left red-earth median
	d = 24.0
	while d < total_len - 25.0:
		var s := _sample(curve, baked_len, d)
		x_slabs.append(Transform3D(s.basis, s.pos + s.left * 9.45 + Vector3(0, 0.04, 0)))
		d += 46.0

	# 6. Dual-arm silver streetlights (left median) & single-arm (right sidewalk)
	d = 16.0
	while d < total_len - 12.0:
		var s := _sample(curve, baked_len, d)
		# Left dual-arm streetlight at +9.5m
		var l_base: Vector3 = s.pos + s.left * 9.5
		x_poles.append(Transform3D(s.basis, l_base + Vector3(0, 4.1, 0)))
		# Arm extending toward road (-left = +X) and toward left service lane (+left = -X)
		var arm_inward_basis: Basis = s.basis * Basis(Vector3.FORWARD, deg_to_rad(-18.0))
		var arm_outward_basis: Basis = s.basis * Basis(Vector3.FORWARD, deg_to_rad(18.0))
		x_arm_curves.append(Transform3D(arm_inward_basis, l_base - s.left * 1.10 + Vector3(0, 8.38, 0)))
		x_arm_curves.append(Transform3D(arm_outward_basis, l_base + s.left * 1.10 + Vector3(0, 8.38, 0)))
		x_lamp_heads.append(Transform3D(s.basis, l_base - s.left * 2.20 + Vector3(0, 8.70, 0)))
		x_lamp_heads.append(Transform3D(s.basis, l_base + s.left * 2.20 + Vector3(0, 8.70, 0)))

		# Right single-arm streetlight at -20.6m (pointing inward toward road = +left = -X)
		var r_base: Vector3 = s.pos - s.left * 20.6
		x_poles.append(Transform3D(s.basis, r_base + Vector3(0, 4.1, 0)))
		x_arm_curves.append(Transform3D(arm_outward_basis, r_base + s.left * 1.10 + Vector3(0, 8.38, 0)))
		x_lamp_heads.append(Transform3D(s.basis, r_base + s.left * 2.20 + Vector3(0, 8.70, 0)))
		d += 36.0

	# 7. Tropical palm trees with curved multi-segment trunks & radiating green fronds
	d = 22.0
	while d < total_len - 15.0:
		var s := _sample(curve, baked_len, d)
		_append_palm(s.pos + s.left * 22.2, x_palm_trunks, x_palm_fronds)
		_append_palm(s.pos - s.left * 22.2, x_palm_trunks, x_palm_fronds)
		d += 30.0

	# 8. 2-4 story Terracotta, Cream, and Ochre concrete Lagos buildings
	d = 32.0
	var b_idx: int = 0
	while d < total_len - 20.0:
		var s := _sample(curve, baked_len, d)
		_append_building(
			s.pos + s.left * 29.5, s.basis, b_idx % 3, _rng.randf_range(0.75, 1.45),
			x_bldg_terra, x_bldg_cream, x_bldg_ochre, x_bldg_win, x_bldg_ledge
		)
		_append_building(
			s.pos - s.left * 29.5, s.basis.rotated(Vector3.UP, PI), (b_idx + 1) % 3, _rng.randf_range(0.75, 1.45),
			x_bldg_terra, x_bldg_cream, x_bldg_ochre, x_bldg_win, x_bldg_ledge
		)
		b_idx += 1
		d += 32.0

	# 9. Low roadside shopfronts with corrugated roofs & colorful market umbrellas
	d = 18.0
	var sh_idx: int = 0
	while d < total_len - 18.0:
		var s := _sample(curve, baked_len, d)
		for side_sign: float in [1.0, -1.0]:
			var off: float = 22.8 * side_sign
			var b: Basis = s.basis if side_sign > 0.0 else s.basis.rotated(Vector3.UP, PI)
			var shop_pos: Vector3 = s.pos + s.left * off
			x_shop_bodies.append(Transform3D(b, shop_pos + Vector3(0, 1.45, 0)))
			var roof_b: Basis = b * Basis(Vector3.FORWARD, deg_to_rad(11.0))
			x_shop_roofs.append(Transform3D(roof_b, shop_pos - s.left * (side_sign * 0.45) + Vector3(0, 3.05, 0)))

			# Market umbrella in front of shop
			var umb_pos: Vector3 = shop_pos - s.left * (side_sign * 2.1) + s.fwd * 1.4
			x_umb_poles.append(Transform3D(Basis.IDENTITY, umb_pos + Vector3(0, 1.15, 0)))
			var umb_top := Transform3D(Basis.IDENTITY, umb_pos + Vector3(0, 2.32, 0))
			match sh_idx % 4:
				0: x_umb_yellow.append(umb_top)
				1: x_umb_teal.append(umb_top)
				2: x_umb_coral.append(umb_top)
				_: x_umb_blue.append(umb_top)
			sh_idx += 1
		d += 24.0

	# 10. Occasional horizontal landscape roadside billboards strictly off the road (|lat| = 12.2 m)
	d = 85.0
	var bb_idx: int = 0
	while d < total_len - 65.0:
		var s := _sample(curve, baked_len, d)
		var side: float = 1.0 if (bb_idx % 2 == 0) else -1.0
		var bb_pos: Vector3 = s.pos + s.left * (12.2 * side)
		# Verify billboard stays strictly >= 11.0 m from every point on RoutePath (protects inner bends)
		var closest_pt: Vector3 = curve.get_closest_point(bb_pos)
		var planar_dist: float = Vector2(bb_pos.x - closest_pt.x, bb_pos.z - closest_pt.z).length()
		if planar_dist >= 11.0:
			# Slight Y-yaw toward approaching riders (Z-roll strictly 0, upright Y post)
			var bb_basis: Basis = s.basis.rotated(Vector3.UP, deg_to_rad(-12.0 * side))
			x_bb_posts.append(Transform3D(Basis.IDENTITY, bb_pos + Vector3(0, 2.7, 0)))
			var board_xf := Transform3D(bb_basis, bb_pos + Vector3(0, 5.6, 0))
			if bb_idx % 2 == 0:
				x_bb_boards_teal.append(board_xf)
			else:
				x_bb_boards_yellow.append(board_xf)
		bb_idx += 1
		d += 185.0

	# Create MultiMeshInstance3D nodes
	_add_mm("DashedCenterlines", _box(Vector3(0.22, 0.014, 3.6), mat_lane_white), x_dashes)
	_add_mm("SolidEdgeLines", _box(Vector3(0.18, 0.014, 3.2), mat_lane_white), x_edge_lines)
	_add_mm("CurbsWhite", _box(Vector3(0.38, 0.22, 2.15), mat_white), x_curbs_white)
	_add_mm("CurbsBlack", _box(Vector3(0.38, 0.22, 2.15), mat_black), x_curbs_black)
	_add_mm("JerseyMedianBase", _box(Vector3(0.62, 0.36, 2.9), mat_concrete), x_jersey_base)
	_add_mm("JerseyMedianTop", _box(Vector3(0.30, 0.85, 2.9), mat_concrete), x_jersey_top)
	_add_mm("WalkwaySlabs", _box(Vector3(3.4, 0.08, 9.5), mat_slab), x_slabs)

	_add_mm("StreetlightPoles", _cyl(0.08, 0.13, 8.2, 6, mat_silver), x_poles)
	_add_mm("StreetlightArms", _box(Vector3(2.4, 0.09, 0.10), mat_silver), x_arm_curves)
	_add_mm("StreetlightLamps", _box(Vector3(0.55, 0.13, 0.26), mat_lamp), x_lamp_heads)

	_add_mm("PalmTrunks", _cyl(0.16, 0.24, 2.5, 6, mat_trunk), x_palm_trunks)
	_add_mm("PalmFronds", _box(Vector3(0.62, 0.07, 2.8), mat_frond), x_palm_fronds)

	_add_mm("BuildingsTerra", _box(Vector3(11.5, 11.0, 15.0), mat_terra), x_bldg_terra)
	_add_mm("BuildingsCream", _box(Vector3(11.5, 11.0, 15.0), mat_cream), x_bldg_cream)
	_add_mm("BuildingsOchre", _box(Vector3(11.5, 11.0, 15.0), mat_ochre), x_bldg_ochre)
	_add_mm("BuildingWindows", _box(Vector3(11.7, 1.15, 13.4), mat_window), x_bldg_win)
	_add_mm("BuildingLedges", _box(Vector3(12.2, 0.35, 15.6), mat_concrete), x_bldg_ledge)

	_add_mm("ShopfrontBodies", _box(Vector3(4.2, 2.9, 7.6), mat_cream), x_shop_bodies)
	_add_mm("ShopfrontRoofs", _box(Vector3(5.6, 0.12, 8.2), mat_corrugated), x_shop_roofs)
	_add_mm("UmbrellaPoles", _cyl(0.03, 0.03, 2.3, 6, mat_silver), x_umb_poles)
	_add_mm("UmbrellasYellow", _cyl(0.15, 1.45, 0.48, 8, mat_danfo_yellow), x_umb_yellow)
	_add_mm("UmbrellasTeal", _cyl(0.15, 1.45, 0.48, 8, mat_teal), x_umb_teal)
	_add_mm("UmbrellasCoral", _cyl(0.15, 1.45, 0.48, 8, mat_coral), x_umb_coral)
	_add_mm("UmbrellasBlue", _cyl(0.15, 1.45, 0.48, 8, mat_blue), x_umb_blue)

	_add_mm("BillboardPosts", _cyl(0.20, 0.24, 5.4, 6, mat_silver), x_bb_posts)
	_add_mm("BillboardsTeal", _box(Vector3(7.4, 3.0, 0.32), mat_teal), x_bb_boards_teal)
	_add_mm("BillboardsYellow", _box(Vector3(7.4, 3.0, 0.32), mat_danfo_yellow), x_bb_boards_yellow)


func _sample(curve: Curve3D, baked_len: float, dist: float) -> TrackSample:
	var clamped: float = clampf(dist, 0.0, baked_len)
	var pos: Vector3 = curve.sample_baked(clamped)
	var fwd: Vector3
	if clamped + 0.5 <= baked_len:
		fwd = (curve.sample_baked(clamped + 0.5) - pos)
	else:
		fwd = (pos - curve.sample_baked(maxf(0.0, clamped - 0.5)))
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = Vector3(0, 0, -1)
	else:
		fwd = fwd.normalized()

	if dist > baked_len:
		pos += fwd * (dist - baked_len)

	var left: Vector3 = Vector3(fwd.z, 0.0, -fwd.x).normalized()
	var yaw: float = atan2(-fwd.x, -fwd.z)
	var sample := TrackSample.new()
	sample.pos = pos
	sample.fwd = fwd
	sample.left = left
	sample.basis = Basis(Vector3.UP, yaw)
	return sample


func _append_palm(base_pos: Vector3, trunks: Array[Transform3D], fronds: Array[Transform3D]) -> void:
	var yaw: float = _rng.randf_range(0.0, TAU)
	var lean_dir := Vector3(cos(yaw), 0.0, sin(yaw))
	var cur := base_pos
	for seg in range(3):
		var tilt: float = 0.06 * float(seg + 1)
		var b := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, tilt)
		var seg_center := cur + lean_dir * (0.22 * float(seg)) + Vector3(0, 1.15, 0)
		trunks.append(Transform3D(b, seg_center))
		cur += lean_dir * (0.28 * float(seg)) + Vector3(0, 2.2, 0)

	var crown := cur + Vector3(0, 0.15, 0)
	for f in range(6):
		var fa: float = yaw + float(f) * (TAU / 6.0)
		var fb := Basis(Vector3.UP, fa) * Basis(Vector3.RIGHT, deg_to_rad(-24.0))
		var f_dir := Vector3(-sin(fa), 0.0, -cos(fa))
		fronds.append(Transform3D(fb, crown + f_dir * 1.15 - Vector3(0, 0.15, 0)))


func _append_building(
	base_pos: Vector3,
	basis: Basis,
	variant: int,
	h_scale: float,
	terra: Array[Transform3D],
	cream: Array[Transform3D],
	ochre: Array[Transform3D],
	windows: Array[Transform3D],
	ledges: Array[Transform3D]
) -> void:
	var b := basis.scaled(Vector3(1.0, h_scale, 1.0))
	var body_xf := Transform3D(b, base_pos + Vector3(0, 5.5 * h_scale, 0))
	match variant:
		0: terra.append(body_xf)
		1: cream.append(body_xf)
		_: ochre.append(body_xf)

	var height: float = 11.0 * h_scale
	var floor_y: float = 2.6
	while floor_y < height - 1.2:
		windows.append(Transform3D(basis, base_pos + Vector3(0, floor_y, 0)))
		ledges.append(Transform3D(basis, base_pos + Vector3(0, floor_y + 1.15, 0)))
		floor_y += 3.4
	ledges.append(Transform3D(basis, base_pos + Vector3(0, height, 0)))


func _add_mm(node_name: String, mesh: Mesh, transforms: Array[Transform3D]) -> void:
	if transforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	var bounds := AABB(transforms[0].origin, Vector3.ZERO)
	for i in range(transforms.size()):
		mm.set_instance_transform(i, transforms[i])
		bounds = bounds.expand(transforms[i].origin)
	mm.custom_aabb = bounds.grow(24.0)

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.extra_cull_margin = 24.0
	if node_name in [
		"LaneDashes", "EdgeLines", "CurbsWhite", "CurbsBlack",
		"SidewalkSlabs", "BuildingWindows", "BuildingLedges",
		"LampHeads", "PalmFronds", "ShopRoofs",
		"UmbrellaPoles", "UmbrellasYellow", "UmbrellasTeal",
		"UmbrellasCoral", "UmbrellasBlue", "BillboardBoardsTeal",
		"BillboardBoardsYellow"
	]:
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)


func _clear_children() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()


func _box(size: Vector3, mat: Material) -> BoxMesh:
	var m := BoxMesh.new()
	m.size = size
	m.material = mat
	return m


func _cyl(top_r: float, bot_r: float, height: float, segs: int, mat: Material) -> CylinderMesh:
	var m := CylinderMesh.new()
	m.top_radius = top_r
	m.bottom_radius = bot_r
	m.height = height
	m.radial_segments = segs
	m.material = mat
	return m


func _make_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _make_emissive_mat(col: Color, emit: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.3
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	return m


func _make_concrete_pbr(tint: Color, rough: float, triplanar_scale: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = tint
	m.albedo_texture = load("res://textures/concrete/Concrete042A_1K-JPG_Color.jpg") as Texture2D
	m.roughness = rough
	m.roughness_texture = load("res://textures/concrete/Concrete042A_1K-JPG_Roughness.jpg") as Texture2D
	m.normal_enabled = true
	m.normal_scale = 0.7
	m.normal_texture = load("res://textures/concrete/Concrete042A_1K-JPG_NormalGL.jpg") as Texture2D
	m.ao_enabled = true
	m.ao_light_affect = 0.35
	m.ao_texture = load("res://textures/concrete/Concrete042A_1K-JPG_AmbientOcclusion.jpg") as Texture2D
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(triplanar_scale, triplanar_scale, triplanar_scale)
	return m


func _make_noise_mat(c1: Color, c2: Color, rough: float, freq: float, triplanar_scale: float) -> StandardMaterial3D:
	var fn := FastNoiseLite.new()
	fn.noise_type = FastNoiseLite.TYPE_SIMPLEX
	fn.frequency = freq
	fn.fractal_octaves = 3

	var grad := Gradient.new()
	grad.colors = PackedColorArray([c1, c2])

	var nt := NoiseTexture2D.new()
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	nt.color_ramp = grad
	nt.noise = fn

	var m := StandardMaterial3D.new()
	m.albedo_texture = nt
	m.roughness = rough
	return m
