extends RefCounted

const HELP := """Usage: Godot --headless --path <project> -- --render --out <output.png> [options]

  --image <path>        Source PNG. Overrides the image in --config.
  --config <path>       Version 1 .stack.json. Its image path is relative to the JSON.
  --out <path>          Destination PNG (required).
  --frame-width <px>    Slice width (default: 32).
  --frame-height <px>   Slice height (default: slice width).
  --angle <degrees>     Clockwise rotation (default: 25).
  --directions <N>     Render 1–360 equally spaced clockwise directions from 0°,
                       in up to four columns. Cannot be combined with --angle.
  --scale <factor>      Pixel scaling factor (default: 6).
  --spacing <px>        Layer separation before scaling (default: 0.5).
  --squash <ratio>      Vertical compression, from 0.01 to 1 (default: 1).
  --frame <index>       Zero-based source row (default: 0).
  --all-frames         Render every source row in order, stacked vertically.
  --help               Show this help.
"""

const VALUE_OPTIONS := [
  "--image", "--config", "--out", "--frame-width", "--frame-height",
  "--angle", "--directions", "--scale", "--spacing", "--squash", "--frame"
]
const MAX_EDGE := 16384
const MAX_PIXELS := 16_777_216
const MAX_SAMPLES := 100_000_000
const CELL_MARGIN := 2


static func run(args: PackedStringArray) -> int:
  if "--help" in args:
    print(HELP)
    return 0

  var options := {}
  var index := 0
  while index < args.size():
    var argument := args[index]
    index += 1
    if argument == "--render":
      continue
    if argument == "--all-frames":
      options[argument] = true
      continue
    if argument not in VALUE_OPTIONS:
      return _fail("Unknown option: %s" % argument)
    if index >= args.size() or args[index].begins_with("--") or args[index].is_empty():
      return _fail("Missing value for %s." % argument)
    options[argument] = args[index]
    index += 1

  if not options.has("--out"):
    return _fail("--out is required.")
  if options.has("--angle") and options.has("--directions"):
    return _fail("--angle and --directions cannot be used together.")
  if options.has("--frame") and options.has("--all-frames"):
    return _fail("--frame and --all-frames cannot be used together.")
  var directions := options.has("--directions")
  var direction_count := 1
  if directions:
    var value: String = options["--directions"]
    if not value.is_valid_int() or int(value) < 1 or int(value) > 360:
      return _fail("--directions must be an integer between 1 and 360.")
    direction_count = int(value)

  var config := {}
  var config_path := ""
  if options.has("--config"):
    config_path = _absolute_path(options["--config"])
    var file := FileAccess.open(config_path, FileAccess.READ)
    if file == null:
      return _fail("Could not read config: %s" % config_path)
    var parsed: Variant = JSON.parse_string(file.get_as_text())
    if not parsed is Dictionary or parsed.get("version") != 1:
      return _fail("Config must be a version 1 JSON object.")
    config = parsed

  var input_path := ""
  if options.has("--image"):
    input_path = _absolute_path(options["--image"])
  elif config.get("image") is String and not config["image"].is_empty():
    input_path = _absolute_path(config["image"], config_path.get_base_dir())
  if input_path.is_empty():
    return _fail("Specify --image or set image in the config.")
  if input_path.get_extension().to_lower() != "png":
    return _fail("The source image must be a PNG.")

  var output_path := _absolute_path(options["--out"])
  if output_path.get_extension().to_lower() != "png":
    return _fail("--out must end in .png.")
  var target := _resolved_links(output_path)
  if target.is_empty() or _same_path(target, _resolved_links(input_path)) or _same_path(target, _resolved_links(config_path)):
    return _fail("The output path must differ from the input paths.")

  var width := _number(options, "--frame-width", config.get("frame_width", 32))
  var height := _number(options, "--frame-height", config.get("frame_height", width))
  var scale := _number(options, "--scale", config.get("preview_scale", config.get("scale", 6)))
  var spacing := _number(options, "--spacing", config.get("slice_spacing", 0.5))
  var squash := _number(options, "--squash", config.get("squash", 1))
  var angle := _number(options, "--angle", config.get("rotation_deg", 25))
  var row := _number(options, "--frame", config.get("frame_index", 0))
  var all_frames := options.has("--all-frames")

  if not _is_integer_in_range(width, 1, MAX_EDGE) or not _is_integer_in_range(height, 1, MAX_EDGE):
    return _fail("Slice width and height must be positive integers up to %d." % MAX_EDGE)
  if not is_finite(scale) or scale <= 0.0:
    return _fail("Scale must be a finite number greater than zero.")
  if not is_finite(spacing) or spacing < 0.0:
    return _fail("Spacing must be a finite nonnegative number.")
  if not is_finite(squash) or squash < 0.01 or squash > 1.0:
    return _fail("Squash must be between 0.01 and 1.")
  if not directions and not is_finite(angle):
    return _fail("Angle must be a finite number.")
  if not all_frames and not _is_integer_in_range(row, 0, MAX_EDGE - 1):
    return _fail("Frame index must be a nonnegative integer.")

  var input := Image.load_from_file(input_path)
  if input == null or input.is_empty():
    return _fail("Could not load source PNG: %s" % input_path)
  if input.get_width() > MAX_EDGE or input.get_height() > MAX_EDGE:
    return _fail("The source image is too large.")
  var tile := Vector2i(int(width), int(height))
  if input.get_width() % tile.x != 0 or input.get_height() % tile.y != 0:
    return _fail("Image width and height must be multiples of the slice dimensions.")
  var layers := floori(input.get_width() / width)
  var frame_count := floori(input.get_height() / height)
  if not all_frames and row >= frame_count:
    return _fail("Frame index must be between 0 and %d for this image." % (frame_count - 1))
  input.convert(Image.FORMAT_RGBA8)

  var angles := PackedFloat64Array()
  if directions:
    for direction in range(direction_count):
      angles.append(direction * 360.0 / direction_count)
  else:
    angles.append(fposmod(angle, 360.0))
  var columns := mini(direction_count, 4)
  var direction_rows := ceili(float(direction_count) / columns)
  var output_frames := frame_count if all_frames else 1

  # 全方向のスライスが対角線の長さに収まる大きさにセルをそろえる。
  var radius := Vector2(tile).length() * 0.5 * scale
  var step := spacing * scale if layers > 1 else 0.0
  var stack_height := (layers - 1) * step
  var cell_width := 2.0 * ceilf(radius) + CELL_MARGIN * 2
  var cell_height := 2.0 * ceilf(radius * squash) + roundf(stack_height) + CELL_MARGIN * 2
  var output_width := cell_width * columns
  var output_height := cell_height * direction_rows * output_frames
  if not is_finite(output_width) or not is_finite(output_height) or output_width > MAX_EDGE or output_height > MAX_EDGE or output_width * output_height > MAX_PIXELS:
    return _fail("The requested output is too large.")
  var layer_samples := (ceilf(radius * 2.0) + 2.0) * (ceilf(radius * squash * 2.0) + 2.0)
  if layer_samples * layers * angles.size() * output_frames > MAX_SAMPLES:
    return _fail("The requested output requires too many pixel samples.")

  var cell := Vector2i(int(cell_width), int(cell_height))
  var size := Vector2i(int(output_width), int(output_height))
  var output := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
  var anchor := (Vector2(cell) * 0.5 + Vector2(0.0, stack_height * 0.5)).round()
  for frame_offset in range(output_frames):
    var source_row := frame_offset if all_frames else int(row)
    for direction in range(angles.size()):
      var cell_origin := Vector2i(direction % columns, floori(float(direction) / columns) + frame_offset * direction_rows) * cell
      _render_cell(input, output, tile, layers, source_row, scale, step, squash, angles[direction], cell, cell_origin, anchor)

  var folder := output_path.get_base_dir()
  if DirAccess.make_dir_recursive_absolute(folder) != OK:
    return _fail("Could not create output folder: %s" % folder)
  # 一時ファイルを置き換えるため、別名で同じファイルを参照していても入力は変わらない。
  var temporary := output_path + "." + Crypto.new().generate_random_bytes(8).hex_encode() + ".tmp"
  var error := output.save_png(temporary)
  if error == OK:
    error = DirAccess.rename_absolute(temporary, output_path)
  if error != OK:
    if FileAccess.file_exists(temporary):
      DirAccess.remove_absolute(temporary)
    return _fail("Could not save PNG: %s (%s)" % [output_path, error_string(error)])
  print("Wrote %s (%d × %d)." % [output_path, size.x, size.y])
  return 0


static func _render_cell(input: Image, output: Image, tile: Vector2i, layers: int, row: int, scale: float, step: float, squash: float, angle: float, cell: Vector2i, offset: Vector2i, anchor: Vector2) -> void:
  var radians := deg_to_rad(angle)
  var cosine := cos(radians)
  var sine := sin(radians)
  var half := Vector2(tile) * 0.5
  var extent := Vector2(
    (absf(cosine) * half.x + absf(sine) * half.y) * scale,
    (absf(sine) * half.x + absf(cosine) * half.y) * scale * squash
  )
  for layer in range(layers):
    var origin := anchor - Vector2(0.0, roundf(layer * step))
    var left := maxi(0, floori(origin.x - extent.x))
    var top := maxi(0, floori(origin.y - extent.y))
    var right := mini(cell.x, ceili(origin.x + extent.x))
    var bottom := mini(cell.y, ceili(origin.y + extent.y))
    for y in range(top, bottom):
      var rotated_y := (y + 0.5 - origin.y) / (scale * squash)
      for x in range(left, right):
        # 出力の画素中心を逆変換し、元スライス内の最近傍の画素を採る。
        var rotated_x := (x + 0.5 - origin.x) / scale
        var source_x := floori(cosine * rotated_x + sine * rotated_y + half.x)
        var source_y := floori(-sine * rotated_x + cosine * rotated_y + half.y)
        if source_x < 0 or source_x >= tile.x or source_y < 0 or source_y >= tile.y:
          continue
        var source := input.get_pixel(layer * tile.x + source_x, row * tile.y + source_y)
        if source.a == 0.0:
          continue
        var pixel := offset + Vector2i(x, y)
        if source.a < 1.0:
          source = output.get_pixelv(pixel).blend(source)
        output.set_pixelv(pixel, source)


static func _number(options: Dictionary, flag: String, fallback: Variant) -> float:
  if options.has(flag):
    var value: String = options[flag]
    return float(value) if value.is_valid_float() else NAN
  return float(fallback) if fallback is int or fallback is float else NAN


static func _is_integer_in_range(value: float, lower: int, upper: int) -> bool:
  return is_finite(value) and value >= lower and value <= upper and value == floorf(value)


static func _absolute_path(path: String, base := "") -> String:
  if path.begins_with("res://") or path.begins_with("user://"):
    return ProjectSettings.globalize_path(path).simplify_path()
  if path.is_absolute_path():
    return path.simplify_path()
  if base.is_empty():
    base = OS.get_environment("PWD")
    if not base.is_absolute_path():
      base = DirAccess.open(".").get_current_dir()
  return base.path_join(path).simplify_path()


static func _resolved_links(path: String) -> String:
  if path.is_empty():
    return ""
  for attempt in range(40):
    var part := path
    while part != part.get_base_dir():
      var parent_path := part.get_base_dir()
      var directory := DirAccess.open(parent_path)
      if directory != null and directory.is_link(part.get_file()):
        var link := directory.read_link(part.get_file())
        path = _absolute_path(link, parent_path) + path.substr(part.length())
        break
      part = parent_path
    if part == part.get_base_dir():
      return path
  return ""


static func _same_path(left: String, right: String) -> bool:
  if OS.has_feature("macos") or OS.has_feature("windows"):
    return left.nocasecmp_to(right) == 0
  return left == right


static func _fail(message: String) -> int:
  printerr("Render error: ", message)
  return 1
