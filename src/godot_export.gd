extends RefCounted

const TEMPLATE_PATH := "res://templates/StackedSprite.gd.txt"


static func export_action(action: Dictionary, folder: String, angle: float, fps: int, ping_pong: bool, frame: int) -> String:
  if not DirAccess.dir_exists_absolute(folder):
    return "The output folder does not exist."
  var source: String = action["path"]
  var png_name := source.get_file()
  var basename := png_name.get_basename()
  var png_path := folder.path_join(png_name)
  var png := FileAccess.get_file_as_bytes(source)
  if png.is_empty():
    return "Could not read the selected PNG."
  var context := HashingContext.new()
  context.start(HashingContext.HASH_SHA256)
  context.update(png)
  if context.finish() != action["digest"]:
    return "The PNG has changed. Finish saving and wait for the preview to reload before exporting."
  var png_exists := FileAccess.file_exists(png_path)
  if png_exists and FileAccess.get_file_as_bytes(png_path) != png:
    return "A different PNG with the same name already exists in the output folder."

  var template := FileAccess.get_file_as_string(TEMPLATE_PATH)
  if template.is_empty():
    return "Could not read the Godot script template."
  var script_name := _script_name(folder, template)
  var tile: Vector2i = action["tile"]
  var frames: int = action["frames"]
  var layers: int = action["layers"]
  var game_scale: float = action["scale"] / 2.0
  var initial_frame := clampi(frame, 0, frames - 1)
  var metadata := {
    "version": 1,
    "image": png_name,
    "frame_width": tile.x,
    "frame_height": tile.y,
    "slice_count": layers,
    "frame_count": frames,
    "frame_index": initial_frame,
    "slice_spacing": action["spacing"],
    "squash": action["squash"],
    "rotation_deg": angle,
    "scale": game_scale,
    "preview_scale": action["scale"],
    "fps": fps,
    "loop": "pingpong" if ping_pong else "repeat",
    "action_name": action["name"]
  }
  if not png_exists and not _write(png_path, png):
    return "Could not write the PNG to the output folder."
  var script_path := folder.path_join(script_name)
  if not FileAccess.file_exists(script_path) and not _write(script_path, template.to_utf8_buffer()):
    return "Could not write the Godot script."
  if not _write(folder.path_join(basename + ".stack.json"), (JSON.stringify(metadata, "  ") + "\n").to_utf8_buffer()):
    return "Could not write the stack metadata."
  var scene := _scene(png_name, script_name, metadata, tile, ping_pong)
  if not _write(folder.path_join(basename + ".tscn"), scene.to_utf8_buffer()):
    return "Could not write the Godot scene."
  return ""


static func _script_name(folder: String, template: String) -> String:
  # 内容が一致する雛形だけを再利用し、既存スクリプトを保護する。
  var name := "StackedSprite.gd"
  var number := 2
  while FileAccess.file_exists(folder.path_join(name)):
    if FileAccess.get_file_as_string(folder.path_join(name)) == template:
      break
    name = "StackedSprite_%d.gd" % number
    number += 1
  return name


static func _scene(png_name: String, script_name: String, data: Dictionary, tile: Vector2i, ping_pong: bool) -> String:
  # 文字列の引用符やバックスラッシュをエスケープする。
  var scene := "[gd_scene load_steps=3 format=3]\n\n"
  scene += "[ext_resource type=\"Texture2D\" path=%s id=\"1\"]\n" % JSON.stringify(png_name)
  scene += "[ext_resource type=\"Script\" path=%s id=\"2\"]\n\n" % JSON.stringify(script_name)
  scene += "[node name=\"StackedSprite\" type=\"Node2D\"]\n"
  scene += "texture_filter = 1\nscript = ExtResource(\"2\")\nsheet = ExtResource(\"1\")\n"
  scene += "frame_size = Vector2i(%d, %d)\n" % [tile.x, tile.y]
  scene += "slice_count = %d\nframe_count = %d\nframe = %d\n" % [data["slice_count"], data["frame_count"], data["frame_index"]]
  scene += "slice_spacing = %s\nsquash = %s\nrotation_deg = %s\n" % [data["slice_spacing"], data["squash"], data["rotation_deg"]]
  scene += "fps = %s\n" % data["fps"]
  scene += "ping_pong = %s\nplaying = true\n" % ("true" if ping_pong else "false")
  return scene


static func _write(path: String, bytes: PackedByteArray) -> bool:
  var file := FileAccess.open(path, FileAccess.WRITE)
  if file == null:
    return false
  file.store_buffer(bytes)
  file.flush()
  return file.get_error() == OK
