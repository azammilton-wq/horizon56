extends SceneTree
## Turns the raw files of bake.py into the resources of the game.
##
##   godot --headless --path . --script res://people/tools/pack.gd -- FOLDER
##
## Writes the meshes and the movements to people/model/. The textures and the list
## of movements are copied as they are.

const OUT := "res://people/model/"


func _init() -> void:
	var folder := OS.get_cmdline_user_args()[0] + "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://people/textures"))
	for file in DirAccess.get_files_at(folder):
		if not file.ends_with(".json") or file == "clips.json":
			continue
		var tag := file.get_basename()
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder + file))
		for level: String in ["near", "mid", "far"]:
			var mesh := _mesh(folder + "%s_%s.bin" % [tag, level])
			ResourceSaver.save(mesh, OUT + "%s_%s.res" % [tag, level], ResourceSaver.FLAG_COMPRESS)
		_moves(folder + tag + "_moves.bin", tag)
		print("%s: %s" % [tag, info.levels])
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".webp"):
			DirAccess.copy_absolute(folder + file, ProjectSettings.globalize_path("res://people/textures/" + file))
	# A script, because loose JSON files are left out of the exported game.
	var moves: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(folder + "clips.json"))
	var out := FileAccess.open("res://people/crowd_moves.gd", FileAccess.WRITE)
	out.store_string("class_name CrowdMoves\nextends RefCounted\n## Written by tools/pack.gd: first row, number of steps and seconds of every movement.\n\n")
	out.store_string("const TABLE := %s\n" % JSON.stringify(moves, "\t", false))
	out.close()
	quit()


func _mesh(path: String) -> ArrayMesh:
	var f := FileAccess.open(path, FileAccess.READ)
	var n := f.get_32()
	var t := f.get_32()
	var a := []
	a.resize(Mesh.ARRAY_MAX)
	a[Mesh.ARRAY_VERTEX] = _vec3(f, n)
	a[Mesh.ARRAY_NORMAL] = _vec3(f, n)
	a[Mesh.ARRAY_TANGENT] = f.get_buffer(n * 16).to_float32_array()
	var uv := f.get_buffer(n * 8).to_float32_array()
	var uvs := PackedVector2Array()
	uvs.resize(n)
	for i in n:
		uvs[i] = Vector2(uv[i * 2], uv[i * 2 + 1])
	a[Mesh.ARRAY_TEX_UV] = uvs
	var col := f.get_buffer(n * 16).to_float32_array()
	var cols := PackedByteArray()  # colours of the crowd come from the MultiMesh, so these go in a custom channel
	cols.resize(n * 4)
	for i in n * 4:
		cols[i] = roundi(clampf(col[i], 0.0, 1.0) * 255.0)
	a[Mesh.ARRAY_CUSTOM0] = f.get_buffer(n * 4)
	a[Mesh.ARRAY_CUSTOM1] = f.get_buffer(n * 4)
	a[Mesh.ARRAY_CUSTOM2] = cols
	a[Mesh.ARRAY_INDEX] = f.get_buffer(t * 12).to_int32_array()
	var mesh := ArrayMesh.new()
	var format := (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT) | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT) \
			| (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM2_SHIFT)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, format)
	return mesh


func _vec3(f: FileAccess, n: int) -> PackedVector3Array:
	return f.get_buffer(n * 12).to_vector3_array()


func _moves(path: String, tag: String) -> void:
	var data := FileAccess.get_file_as_bytes(path)
	var wide := 22 * 3
	var image := Image.create_from_data(wide, data.size() / (wide * 16), false, Image.FORMAT_RGBAF, data)
	ResourceSaver.save(ImageTexture.create_from_image(image), OUT + tag + "_moves.res", ResourceSaver.FLAG_COMPRESS)
