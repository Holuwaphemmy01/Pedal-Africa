class_name LagosCrowdFactory
extends RefCounted
## Builds lightweight low-poly Lagos vehicles (Keke Napep, Lagos Taxi, Commuter Sedan,
## Compact SUV, Danfo, BRT), sidewalk pedestrians, and iconic Lagos traffic hawkers
## using shared Mesh and StandardMaterial3D resources for high Android Compatibility FPS.

var _initialized: bool = false

# Shared materials
var mat_tire: StandardMaterial3D
var mat_glass: StandardMaterial3D
var mat_black: StandardMaterial3D
var mat_headlight: StandardMaterial3D
var mat_taillight: StandardMaterial3D
var mat_danfo_yellow: StandardMaterial3D
var mat_brt_blue: StandardMaterial3D
var mat_keke_yellow: StandardMaterial3D
var mat_keke_green: StandardMaterial3D
var mat_paint_palette: Array[StandardMaterial3D] = []

var mat_skin_palette: Array[StandardMaterial3D] = []
var mat_shirt_palette: Array[StandardMaterial3D] = []
var mat_pants_palette: Array[StandardMaterial3D] = []
var mat_hivis: StandardMaterial3D
var mat_water_pack: StandardMaterial3D
var mat_gala_red: StandardMaterial3D
var mat_chips_yellow: StandardMaterial3D
var mat_orange_fruit: StandardMaterial3D
var mat_cooler_blue: StandardMaterial3D
var mat_white_tray: StandardMaterial3D

# Shared human meshes
var mesh_head: SphereMesh
var mesh_torso: BoxMesh
var mesh_limb: BoxMesh
var mesh_cap: CylinderMesh

# Shared vehicle wheel meshes
var mesh_wheel_car: CylinderMesh
var mesh_wheel_keke: CylinderMesh
var mesh_wheel_bus: CylinderMesh


func ensure_init() -> void:
	if _initialized:
		return
	_initialized = true

	mat_tire = _mat(Color(0.07, 0.075, 0.08), 0.90, 0.0)
	mat_glass = _mat(Color(0.07, 0.11, 0.15), 0.18, 0.35)
	mat_black = _mat(Color(0.10, 0.11, 0.12), 0.72, 0.05)
	mat_headlight = _emit_mat(Color(1.0, 0.96, 0.84), Color(1.0, 0.92, 0.72), 1.8)
	mat_taillight = _emit_mat(Color(0.95, 0.14, 0.12), Color(1.0, 0.15, 0.10), 2.0)

	mat_danfo_yellow = _mat(Color(0.95, 0.72, 0.04), 0.42, 0.10)
	mat_brt_blue = _mat(Color(0.08, 0.38, 0.76), 0.40, 0.12)
	mat_keke_yellow = _mat(Color(0.98, 0.78, 0.05), 0.38, 0.12)
	mat_keke_green = _mat(Color(0.06, 0.50, 0.24), 0.45, 0.08)

	for c: Color in [
		Color(0.76, 0.78, 0.80), # Silver
		Color(0.88, 0.88, 0.86), # White
		Color(0.12, 0.24, 0.48), # Deep Blue
		Color(0.48, 0.12, 0.14), # Maroon
		Color(0.20, 0.22, 0.25), # Charcoal
		Color(0.95, 0.74, 0.06), # Lagos Taxi Yellow
	]:
		mat_paint_palette.append(_mat(c, 0.36, 0.18))

	for s: Color in [
		Color(0.32, 0.19, 0.12),
		Color(0.24, 0.14, 0.09),
		Color(0.40, 0.25, 0.16),
		Color(0.28, 0.17, 0.10),
	]:
		mat_skin_palette.append(_mat(s, 0.78, 0.0))

	for sh: Color in [
		Color(0.88, 0.24, 0.16), # Ankara Coral Red
		Color(0.04, 0.56, 0.50), # Lagoon Teal
		Color(0.94, 0.70, 0.10), # Ochre Gold
		Color(0.14, 0.34, 0.72), # Royal Blue
		Color(0.90, 0.90, 0.88), # Crisp White
		Color(0.56, 0.14, 0.34), # Burgundy
		Color(0.22, 0.54, 0.24), # Lagos Green
		Color(0.30, 0.34, 0.38), # Slate
	]:
		mat_shirt_palette.append(_mat(sh, 0.82, 0.0))

	for pt: Color in [
		Color(0.11, 0.13, 0.18),
		Color(0.18, 0.22, 0.30),
		Color(0.16, 0.14, 0.12),
		Color(0.26, 0.24, 0.20),
	]:
		mat_pants_palette.append(_mat(pt, 0.86, 0.0))

	mat_hivis = _mat(Color(0.86, 0.94, 0.10), 0.65, 0.0)
	mat_water_pack = _mat(Color(0.45, 0.78, 0.96), 0.25, 0.05)
	mat_gala_red = _mat(Color(0.86, 0.16, 0.12), 0.65, 0.0)
	mat_chips_yellow = _mat(Color(0.96, 0.80, 0.16), 0.45, 0.0)
	mat_orange_fruit = _mat(Color(0.95, 0.46, 0.05), 0.55, 0.0)
	mat_cooler_blue = _mat(Color(0.10, 0.44, 0.84), 0.35, 0.05)
	mat_white_tray = _mat(Color(0.90, 0.90, 0.88), 0.60, 0.0)

	mesh_head = SphereMesh.new()
	mesh_head.radius = 0.125
	mesh_head.height = 0.25
	mesh_head.radial_segments = 6
	mesh_head.rings = 4

	mesh_torso = BoxMesh.new()
	mesh_torso.size = Vector3(0.36, 0.54, 0.20)

	mesh_limb = BoxMesh.new()
	mesh_limb.size = Vector3(0.12, 0.58, 0.12)

	mesh_cap = CylinderMesh.new()
	mesh_cap.top_radius = 0.13
	mesh_cap.bottom_radius = 0.14
	mesh_cap.height = 0.07
	mesh_cap.radial_segments = 6

	mesh_wheel_car = _cyl(0.30, 0.30, 0.20, 8, mat_tire)
	mesh_wheel_keke = _cyl(0.20, 0.20, 0.14, 8, mat_tire)
	mesh_wheel_bus = _cyl(0.42, 0.42, 0.26, 8, mat_tire)


## Builds a Keke Napep (distinctive yellow/green Lagos 3-wheeler, ~2.5m long x 1.32m wide).
func build_keke_napep(cast_shadows: bool = false) -> Node3D:
	ensure_init()
	var root := Node3D.new()
	_add_box(root, Vector3(1.24, 0.58, 2.25), Vector3(0, 0.52, 0.08), mat_keke_yellow, cast_shadows)
	_add_box(root, Vector3(1.18, 0.14, 2.10), Vector3(0, 1.56, 0.12), mat_keke_green, cast_shadows)
	# Canopy posts & front windshield frame
	_add_box(root, Vector3(1.06, 0.56, 0.08), Vector3(0, 1.12, -0.82), mat_glass, false)
	for sx: float in [-0.56, 0.56]:
		_add_box(root, Vector3(0.06, 0.72, 0.06), Vector3(sx, 1.18, -0.78), mat_black, false)
		_add_box(root, Vector3(0.06, 0.72, 0.06), Vector3(sx, 1.18, 1.05), mat_black, false)
		_add_box(root, Vector3(0.16, 0.12, 0.46), Vector3(sx, 0.26, 0.76), mat_black, false)
	# Front nose + headlight + rear taillights
	_add_box(root, Vector3(0.56, 0.54, 0.36), Vector3(0, 0.50, -1.06), mat_keke_yellow, cast_shadows)
	_add_box(root, Vector3(0.24, 0.14, 0.06), Vector3(0, 0.56, -1.25), mat_headlight, false)
	_add_box(root, Vector3(0.20, 0.10, 0.06), Vector3(-0.42, 0.48, 1.22), mat_taillight, false)
	_add_box(root, Vector3(0.20, 0.10, 0.06), Vector3(0.42, 0.48, 1.22), mat_taillight, false)
	# 3 wheels grounded at Y = 0.0 (radius 0.20)
	_add_wheel(root, mesh_wheel_keke, Vector3(0.0, 0.20, -0.92))
	_add_wheel(root, mesh_wheel_keke, Vector3(-0.58, 0.20, 0.76))
	_add_wheel(root, mesh_wheel_keke, Vector3(0.58, 0.20, 0.76))
	return root


## Builds a Lagos Taxi or Commuter Sedan (~4.1m long x 1.82m wide).
func build_sedan(color_idx: int, is_taxi: bool = false, cast_shadows: bool = false) -> Node3D:
	ensure_init()
	var root := Node3D.new()
	var paint: StandardMaterial3D = mat_danfo_yellow if is_taxi else mat_paint_palette[color_idx % mat_paint_palette.size()]
	_add_box(root, Vector3(1.78, 0.58, 4.05), Vector3(0, 0.58, 0), paint, cast_shadows)
	_add_box(root, Vector3(1.52, 0.50, 2.05), Vector3(0, 1.10, 0.12), mat_glass, false)
	_add_box(root, Vector3(1.48, 0.08, 1.75), Vector3(0, 1.38, 0.14), paint, cast_shadows)
	if is_taxi:
		_add_box(root, Vector3(1.82, 0.11, 3.65), Vector3(0, 0.62, 0), mat_black, false)
	_add_box(root, Vector3(1.76, 0.18, 0.14), Vector3(0, 0.36, -2.02), mat_black, false)
	_add_box(root, Vector3(1.76, 0.18, 0.14), Vector3(0, 0.36, 2.02), mat_black, false)
	for sx: float in [-0.62, 0.62]:
		_add_box(root, Vector3(0.28, 0.12, 0.06), Vector3(sx, 0.62, -2.04), mat_headlight, false)
		_add_box(root, Vector3(0.30, 0.12, 0.06), Vector3(sx, 0.64, 2.04), mat_taillight, false)
	for wx: float in [-0.84, 0.84]:
		_add_wheel(root, mesh_wheel_car, Vector3(wx, 0.30, -1.24))
		_add_wheel(root, mesh_wheel_car, Vector3(wx, 0.30, 1.24))
	return root


## Builds a Compact Lagos SUV / Crossover (~4.5m long x 1.94m wide).
func build_suv(color_idx: int, cast_shadows: bool = false) -> Node3D:
	ensure_init()
	var root := Node3D.new()
	var paint: StandardMaterial3D = mat_paint_palette[color_idx % (mat_paint_palette.size() - 1)]
	_add_box(root, Vector3(1.90, 0.72, 4.45), Vector3(0, 0.72, 0), paint, cast_shadows)
	_add_box(root, Vector3(1.72, 0.60, 2.65), Vector3(0, 1.36, 0.25), mat_glass, false)
	_add_box(root, Vector3(1.68, 0.10, 2.45), Vector3(0, 1.70, 0.25), paint, cast_shadows)
	_add_box(root, Vector3(1.92, 0.22, 0.16), Vector3(0, 0.42, -2.22), mat_black, false)
	_add_box(root, Vector3(1.92, 0.22, 0.16), Vector3(0, 0.42, 2.22), mat_black, false)
	for sx: float in [-0.68, 0.68]:
		_add_box(root, Vector3(0.30, 0.14, 0.06), Vector3(sx, 0.76, -2.24), mat_headlight, false)
		_add_box(root, Vector3(0.30, 0.16, 0.06), Vector3(sx, 0.78, 2.24), mat_taillight, false)
	for wx: float in [-0.90, 0.90]:
		_add_wheel(root, mesh_wheel_car, Vector3(wx, 0.34, -1.36))
		_add_wheel(root, mesh_wheel_car, Vector3(wx, 0.34, 1.36))
	return root


## Builds a lightweight low-poly Danfo minibus for dense outer-lane jams (~4.5m x 2.05m).
func build_lowpoly_danfo(with_rack: bool = false, cast_shadows: bool = false) -> Node3D:
	ensure_init()
	var root := Node3D.new()
	_add_box(root, Vector3(2.00, 1.62, 4.45), Vector3(0, 1.15, 0), mat_danfo_yellow, cast_shadows)
	# Twin iconic Lagos black stripes
	_add_box(root, Vector3(2.04, 0.12, 4.47), Vector3(0, 0.92, 0), mat_black, false)
	_add_box(root, Vector3(2.04, 0.10, 4.47), Vector3(0, 0.68, 0), mat_black, false)
	# Windshield & side windows
	_add_box(root, Vector3(1.86, 0.56, 4.10), Vector3(0, 1.48, -0.08), mat_glass, false)
	if with_rack:
		_add_box(root, Vector3(1.65, 0.12, 2.60), Vector3(0, 2.04, 0.2), mat_black, false)
	for sx: float in [-0.70, 0.70]:
		_add_box(root, Vector3(0.28, 0.14, 0.06), Vector3(sx, 0.66, -2.24), mat_headlight, false)
		_add_box(root, Vector3(0.26, 0.18, 0.06), Vector3(sx, 0.68, 2.24), mat_taillight, false)
	for wx: float in [-0.94, 0.94]:
		_add_wheel(root, mesh_wheel_car, Vector3(wx, 0.32, -1.35))
		_add_wheel(root, mesh_wheel_car, Vector3(wx, 0.32, 1.35))
	return root


## Builds a lightweight low-poly Lagos Blue BRT bus for outer-lane jams (~9.8m x 2.55m).
func build_lowpoly_brt(cast_shadows: bool = false) -> Node3D:
	ensure_init()
	var root := Node3D.new()
	_add_box(root, Vector3(2.50, 2.45, 9.60), Vector3(0, 1.65, 0), mat_brt_blue, cast_shadows)
	_add_box(root, Vector3(2.54, 0.85, 8.80), Vector3(0, 2.02, -0.1), mat_glass, false)
	_add_box(root, Vector3(2.54, 0.16, 9.62), Vector3(0, 1.35, 0), mat_danfo_yellow, false)
	for sx: float in [-0.92, 0.92]:
		_add_box(root, Vector3(0.32, 0.16, 0.06), Vector3(sx, 0.74, -4.82), mat_headlight, false)
		_add_box(root, Vector3(0.32, 0.24, 0.06), Vector3(sx, 0.84, 4.82), mat_taillight, false)
	for wx: float in [-1.16, 1.16]:
		_add_wheel(root, mesh_wheel_bus, Vector3(wx, 0.42, -3.10))
		_add_wheel(root, mesh_wheel_bus, Vector3(wx, 0.42, 3.00))
	return root


## Builds a lightweight stylized Lagos pedestrian or traffic hawker grounded at Y = 0.0.
## Returns {root, arm_l, arm_r, leg_l, leg_r} for distance-culled procedural animation.
func build_human(seed_idx: int, is_hawker: bool = false, goods_type: int = 0) -> Dictionary:
	ensure_init()
	var root := Node3D.new()
	var skin: StandardMaterial3D = mat_skin_palette[seed_idx % mat_skin_palette.size()]
	var shirt: StandardMaterial3D = mat_hivis if (is_hawker and seed_idx % 4 == 0) else mat_shirt_palette[(seed_idx * 3 + 1) % mat_shirt_palette.size()]
	var pants: StandardMaterial3D = mat_pants_palette[(seed_idx * 2) % mat_pants_palette.size()]

	# Head + optional cap on hawkers
	var head := MeshInstance3D.new()
	head.mesh = mesh_head
	head.material_override = skin
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	head.position = Vector3(0, 1.56, 0)
	root.add_child(head)

	if is_hawker and (seed_idx % 2 == 0):
		var cap := MeshInstance3D.new()
		cap.mesh = mesh_cap
		cap.material_override = mat_danfo_yellow if (seed_idx % 4 == 0) else mat_gala_red
		cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cap.position = Vector3(0, 1.67, 0)
		root.add_child(cap)

	# Torso
	var torso := MeshInstance3D.new()
	torso.mesh = mesh_torso
	torso.material_override = shirt
	torso.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	torso.position = Vector3(0, 1.12, 0)
	root.add_child(torso)

	# Arms pivoted at shoulder (Y = 1.34)
	var arm_l := _make_limb_pivot(Vector3(-0.24, 1.34, 0), Vector3(0, -0.25, 0), Vector3(0.82, 0.88, 0.82), skin)
	var arm_r := _make_limb_pivot(Vector3(0.24, 1.34, 0), Vector3(0, -0.25, 0), Vector3(0.82, 0.88, 0.82), skin)
	root.add_child(arm_l)
	root.add_child(arm_r)

	# Legs pivoted at hip (Y = 0.82) -> feet grounded at Y = 0.0
	var leg_l := _make_limb_pivot(Vector3(-0.10, 0.82, 0), Vector3(0, -0.41, 0), Vector3(1.0, 1.40, 1.0), pants)
	var leg_r := _make_limb_pivot(Vector3(0.10, 0.82, 0), Vector3(0, -0.41, 0), Vector3(1.0, 1.40, 1.0), pants)
	root.add_child(leg_l)
	root.add_child(leg_r)

	if is_hawker:
		_attach_hawker_goods(root, arm_r, goods_type % 5)

	return {
		"root": root,
		"arm_l": arm_l,
		"arm_r": arm_r,
		"leg_l": leg_l,
		"leg_r": leg_r,
	}


func _attach_hawker_goods(root: Node3D, arm_r: Node3D, goods_type: int) -> void:
	match goods_type:
		0:
			# Stacked bottled-water / pure-water blue pack on head tray
			_add_box(root, Vector3(0.46, 0.04, 0.36), Vector3(0, 1.72, 0), mat_white_tray, false)
			_add_box(root, Vector3(0.40, 0.24, 0.30), Vector3(0, 1.86, 0), mat_water_pack, false)
		1:
			# Gala / sausage-roll cardboard snack tray (red & yellow)
			_add_box(root, Vector3(0.50, 0.05, 0.38), Vector3(0, 1.72, 0), mat_gala_red, false)
			_add_box(root, Vector3(0.42, 0.14, 0.30), Vector3(0, 1.81, 0), mat_danfo_yellow, false)
		2:
			# Plantain chips / biscuits clear-yellow container
			_add_box(root, Vector3(0.46, 0.22, 0.36), Vector3(0, 1.82, 0), mat_chips_yellow, false)
		3:
			# Enamel bowl of bright oranges / bananas
			_add_box(root, Vector3(0.48, 0.10, 0.48), Vector3(0, 1.75, 0), mat_white_tray, false)
			_add_box(root, Vector3(0.36, 0.14, 0.36), Vector3(0, 1.86, 0), mat_orange_fruit, false)
		_:
			# Insulated blue cold drink cooler on head + small hand-held item in right hand
			_add_box(root, Vector3(0.44, 0.30, 0.32), Vector3(0, 1.85, 0), mat_cooler_blue, false)
			_add_box(root, Vector3(0.46, 0.05, 0.34), Vector3(0, 2.02, 0), mat_white_tray, false)
			_add_box(arm_r, Vector3(0.08, 0.26, 0.08), Vector3(0.04, -0.50, -0.06), mat_danfo_yellow, false)


func _make_limb_pivot(pivot_pos: Vector3, mesh_offset: Vector3, limb_scale: Vector3, mat: Material) -> Node3D:
	var piv := Node3D.new()
	piv.position = pivot_pos
	var mi := MeshInstance3D.new()
	mi.mesh = mesh_limb
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = mesh_offset
	mi.scale = limb_scale
	piv.add_child(mi)
	return piv


func _add_box(parent: Node3D, sz: Vector3, pos: Vector3, mat: Material, cast_shadows: bool) -> void:
	var m := BoxMesh.new()
	m.size = sz
	m.material = mat
	var mi := MeshInstance3D.new()
	mi.mesh = m
	mi.position = pos
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadows else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _add_wheel(parent: Node3D, wheel_mesh: CylinderMesh, pos: Vector3) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = wheel_mesh
	mi.position = pos
	mi.rotation.z = PI * 0.5
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _cyl(r_top: float, r_bot: float, h: float, segs: int, mat: Material) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = r_top
	c.bottom_radius = r_bot
	c.height = h
	c.radial_segments = segs
	c.material = mat
	return c


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _emit_mat(col: Color, emit: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = 0.25
	m.emission_enabled = true
	m.emission = emit
	m.emission_energy_multiplier = energy
	return m
