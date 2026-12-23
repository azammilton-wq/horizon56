class_name MeshKit
extends RefCounted
## A set of MeshBatch objects, one for each material, for building one part.

var _batches := {}
var _origin: Vector3
var _frame := Transform3D.IDENTITY


func _init(origin := Vector3.ZERO) -> void:
	_origin = origin


## The batch of a material from TrackSurfaces.
func of(material: String) -> MeshBatch:
	if not _batches.has(material):
		var batch := MeshBatch.new(_origin)
		batch.frame = _frame
		_batches[material] = batch
	return _batches[material]


## Sets the space for the shapes that follow.
func at(frame: Transform3D) -> void:
	_frame = frame
	for batch: MeshBatch in _batches.values():
		batch.frame = frame


## One mesh with a surface for each material. `only` and `skip` choose materials.
func mesh(only: Array = [], skip: Array = []) -> ArrayMesh:
	var made := ArrayMesh.new()
	for name: String in _batches:
		if (only.is_empty() or only.has(name)) and not skip.has(name):
			(_batches[name] as MeshBatch).add_to(made, TrackSurfaces.of(name))
	return made


func has(material: String) -> bool:
	return _batches.has(material) and not (_batches[material] as MeshBatch).is_empty()
