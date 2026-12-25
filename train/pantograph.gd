class_name Pantograph
extends Node3D
## A sprung single-arm pantograph. The head is pushed up against the contact wire;
## at speed it bounces, and when it lifts off for a moment there is a spark.
## Placed in car space at TrainMesh.PANTOGRAPH, on the sprung body.

const WIRE_Y := 5.0
const PUSH := 26.0       # upward acceleration of the free head, m/s2
const DAMPING := 9.0
const SPARK_GAP := 0.0035
const POLE_EVERY := 30.0

var _low: Node3D
var _high: Node3D
var _head: Node3D
var _sparks: GPUParticles3D
var _flash: OmniLight3D
var _y := WIRE_Y
var _v := 0.0
var _flash_left := 0.0
var _rest := 0.0
## 0 folded on the roof to 1 pushing on the wire.
var _raised := 1.0


func build(meshes: Dictionary[String, ArrayMesh], glow: Texture2D) -> void:
	_low = _part(meshes["panto_low"])
	_high = _part(meshes["panto_high"])
	_head = _part(meshes["panto_head"])
	_add_sparks(glow)
	_pose(WIRE_Y)


## Gap between the carbon strips and the wire in metres.
func gap() -> float:
	return WIRE_Y - _y


## Folds or raises the arm. Below 1 it is held there, with no bounce and no sparks.
func set_raised(raised: float) -> void:
	if raised == _raised:
		return
	_raised = raised
	_y = lerpf(TrainMesh.PANTOGRAPH.y + 0.45, WIRE_Y, raised)
	_v = 0.0
	_flash.visible = false
	_pose(_y)


## wire_y: height of the wire above the car's own rails, from the leaning body.
func update(delta: float, speed: float, travel: float, body: Transform3D) -> void:
	# Hard points at the masts and small waves in the wire knock the head down.
	if _raised < 1.0:
		return
	var rush := clampf(speed / 28.0, 0.0, 1.0)
	var left := minf(delta, 0.1)
	while left > 0.0:
		var h := minf(left, 1.0 / 120.0)
		travel += speed * h
		var hit := exp(-fmod(travel, POLE_EVERY) * 1.4)
		_v += (PUSH - _v * DAMPING - hit * rush * 52.0) * h
		_y += _v * h
		if _y >= WIRE_Y:
			_y = WIRE_Y
			_v = minf(_v, 0.0)
		_y = maxf(_y, WIRE_Y - 0.06)
		left -= h
	_rest -= delta
	_flash_left -= delta
	if gap() > SPARK_GAP and rush > 0.35 and _rest <= 0.0:
		_rest = 2.6
		_flash_left = 0.07
		_sparks.restart()
		_sparks.emitting = true
	_flash.visible = _flash_left > 0.0
	# The head follows the wire, not the leaning roof.
	_pose((body.affine_inverse() * Vector3(0.0, _y, TrainMesh.PANTOGRAPH.z)).y)


func _pose(head_y: float) -> void:
	var rise := clampf(head_y - 0.10 - TrainMesh.PANTOGRAPH.y - 0.06, 0.25, 1.95)
	# Knee angle from the triangle of both arms, with the head kept over a fixed point.
	var a := TrainMesh.ARM_LOW
	var b := TrainMesh.ARM_HIGH
	var back := 0.10
	var reach := minf(sqrt(rise * rise + back * back), a + b - 0.01)
	var lean := atan2(back, rise)
	var at_foot := acos(clampf((a * a + reach * reach - b * b) / (2.0 * a * reach), -1.0, 1.0))
	var foot := Vector3(0.0, 0.06, 0.45)
	# Positive turn about X takes +Y towards +Z, so the knee points back.
	var low_turn := lean * -1.0 + at_foot
	_low.transform = Transform3D(Basis(Vector3.RIGHT, low_turn), foot)
	var knee := foot + Vector3(0.0, cos(low_turn), sin(low_turn)) * a
	var top := foot + Vector3(0.0, rise, -back)
	var up := top - knee
	_high.transform = Transform3D(Basis(Vector3.RIGHT, atan2(up.z, up.y)), knee)
	_head.position = top + Vector3(0.0, 0.10, 0.0)
	_sparks.position = _head.position
	_flash.position = _head.position + Vector3(0.0, 0.15, 0.0)


func _part(mesh: ArrayMesh) -> Node3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.gi_mode = GeometryInstance3D.GI_MODE_DYNAMIC
	add_child(node)
	return node


func _add_sparks(glow: Texture2D) -> void:
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0.0, 0.5, 1.0)
	process.spread = 38.0
	process.initial_velocity_min = 2.0
	process.initial_velocity_max = 7.0
	process.gravity = Vector3(0.0, -9.8, 0.0)
	process.scale_min = 0.4
	process.scale_max = 1.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.95, 0.85))
	fade.set_color(1, Color(1.0, 0.35, 0.05, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(4.0, 4.0, 4.0)
	material.albedo_texture = glow
	var quad := QuadMesh.new()
	quad.size = Vector2(0.05, 0.05)
	quad.material = material

	_sparks = GPUParticles3D.new()
	_sparks.name = "Sparks"
	_sparks.process_material = process
	_sparks.draw_pass_1 = quad
	_sparks.amount = 36
	_sparks.lifetime = 0.55
	_sparks.one_shot = true
	_sparks.explosiveness = 0.85
	_sparks.emitting = false
	_sparks.visibility_aabb = AABB(Vector3(-3, -4, -3), Vector3(6, 6, 12))
	_sparks.add_to_group("ultra_only")
	add_child(_sparks)

	_flash = OmniLight3D.new()
	_flash.light_color = Color(0.65, 0.8, 1.0)
	_flash.light_energy = 5.0
	_flash.omni_range = 7.0
	_flash.visible = false
	add_child(_flash)
