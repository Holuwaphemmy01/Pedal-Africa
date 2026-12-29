@tool
class_name RoadHazardManager
extends Node3D
## Populates blinking amber hazard lights and an 18m upstream warning triangle
## on each shoulder-parked stalled Danfo in Track/RoadHazards (no lane barricades or cones).

var _amber_mat: StandardMaterial3D = null
var _blink_time: float = 0.0
var _last_flash_on: bool = true


func _ready() -> void:
	_build_hazard_props()


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or not _amber_mat:
		return
	_blink_time += delta
	# Crisp 2.2 Hz automotive hazard flasher (only write material on state transition)
	var flash_on: bool = fmod(_blink_time, 0.45) < 0.22
	if flash_on == _last_flash_on:
		return
	_last_flash_on = flash_on
	_amber_mat.emission_energy_multiplier = 4.2 if flash_on else 0.15
	_amber_mat.albedo_color = Color(1.0, 0.72, 0.08, 1.0) if flash_on else Color(0.45, 0.28, 0.05, 1.0)


func _build_hazard_props() -> void:
	var mat_dark := _make_mat(Color(0.14, 0.16, 0.18, 1.0), 0.82)
	var mat_red := _make_mat(Color(0.88, 0.12, 0.12, 1.0), 0.40)
	_amber_mat = StandardMaterial3D.new()
	_amber_mat.albedo_color = Color(1.0, 0.72, 0.08, 1.0)
	_amber_mat.roughness = 0.25
	_amber_mat.emission_enabled = true
	_amber_mat.emission = Color(1.0, 0.62, 0.04, 1.0)
	_amber_mat.emission_energy_multiplier = 3.6

	var mesh_flasher := BoxMesh.new()
	mesh_flasher.size = Vector3(0.20, 0.14, 0.12)
	mesh_flasher.material = _amber_mat

	var mesh_tri_leg := BoxMesh.new()
	mesh_tri_leg.size = Vector3(0.05, 0.55, 0.05)
	mesh_tri_leg.material = mat_dark

	var mesh_tri_bar := BoxMesh.new()
	mesh_tri_bar.size = Vector3(0.78, 0.09, 0.06)
	mesh_tri_bar.material = mat_red

	var mesh_tri_inner := BoxMesh.new()
	mesh_tri_inner.size = Vector3(0.38, 0.07, 0.07)
	mesh_tri_inner.material = _amber_mat

	for child in get_children():
		if not (child is Node3D):
			continue
		var zone := child as Node3D
		var collider := zone.get_node_or_null("HazardCollider") as StaticBody3D
		if collider:
			collider.add_to_group("traffic")
			collider.add_to_group("hazard")

		var props := zone.get_node_or_null("GeneratedProps")
		if props:
			props.queue_free()

		var holder := Node3D.new()
		holder.name = "GeneratedProps"
		zone.add_child(holder)

		# 1. Four blinking amber hazard corner lights on the stalled shoulder Danfo
		var flasher_offsets: Array[Vector3] = [
			Vector3(-0.92, 0.72, 2.25),
			Vector3(0.92, 0.72, 2.25),
			Vector3(-0.92, 0.72, -2.25),
			Vector3(0.92, 0.72, -2.25),
		]
		for f_pos in flasher_offsets:
			var fl := MeshInstance3D.new()
			fl.mesh = mesh_flasher
			fl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			fl.position = f_pos
			holder.add_child(fl)

		# 2. Compact warning triangle 18 m upstream along the same shoulder (+Z = 18.0)
		var tri_root := Node3D.new()
		tri_root.name = "WarningTriangle18m"
		tri_root.position = Vector3(0.0, 0.0, 18.0)
		holder.add_child(tri_root)

		var stand := MeshInstance3D.new()
		stand.mesh = mesh_tri_leg
		stand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		stand.position = Vector3(0.0, 0.275, 0.0)
		tri_root.add_child(stand)

		var base_bar := MeshInstance3D.new()
		base_bar.mesh = mesh_tri_bar
		base_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		base_bar.position = Vector3(0.0, 0.38, 0.0)
		tri_root.add_child(base_bar)

		var left_bar := MeshInstance3D.new()
		left_bar.mesh = mesh_tri_bar
		left_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		left_bar.position = Vector3(-0.18, 0.70, 0.0)
		left_bar.rotation.z = deg_to_rad(60.0)
		tri_root.add_child(left_bar)

		var right_bar := MeshInstance3D.new()
		right_bar.mesh = mesh_tri_bar
		right_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		right_bar.position = Vector3(0.18, 0.70, 0.0)
		right_bar.rotation.z = deg_to_rad(-60.0)
		tri_root.add_child(right_bar)

		var inner_mark := MeshInstance3D.new()
		inner_mark.mesh = mesh_tri_inner
		inner_mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inner_mark.position = Vector3(0.0, 0.60, 0.02)
		inner_mark.rotation.z = deg_to_rad(90.0)
		tri_root.add_child(inner_mark)


func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m
