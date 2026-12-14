extends Control

signal sheets_reloaded()

const TILE_SIZE := 32
const DEFAULT_ANGLE := 25.0
const DEFAULT_SCALE := 6.0
const BACKGROUND := Color("#182332")
const GRID_DOT := Color("#263748")
const RELOAD_INTERVAL := 0.5
const PNG_SIGNATURE := [137, 80, 78, 71, 13, 10, 26, 10]
const PNG_END := [0, 0, 0, 0, 73, 69, 78, 68, 174, 66, 96, 130]
const PNG_MIN_SIZE := 57
const SIZE_ERROR := "Image width and height must be multiples of the slice dimensions."
const INVALID_TILE_ERROR := "Slice width and height must be valid positive integers."

var actions: Array = []
var current := -1
var frame := 0:
  set(value):
    frame = value
    queue_redraw()
var playing := true:
  set(value):
    if playing != value:
      _elapsed = 0.0
    playing = value
var fps := 8:
  set(value):
    if fps != value:
      _elapsed = 0.0
    fps = maxi(1, value)
var ping_pong := false:
  set(value):
    if ping_pong != value:
      _direction = 1
    ping_pong = value
var auto_rotate := false
var angle_deg := DEFAULT_ANGLE:
  set(value):
    angle_deg = fposmod(value, 360.0)
    if current >= 0:
      actions[current]["angle"] = angle_deg
    queue_redraw()

var _elapsed := 0.0
var _reload_elapsed := 0.0
var _direction := 1
var _dragging := false
var _grid: ImageTexture


func _ready() -> void:
  mouse_filter = MOUSE_FILTER_STOP
  texture_filter = TEXTURE_FILTER_NEAREST
  clip_contents = true
  var grid_image := Image.create_empty(16, 16, false, Image.FORMAT_RGBA8)
  grid_image.set_pixel(12, 12, GRID_DOT)
  _grid = ImageTexture.create_from_image(grid_image)
  resized.connect(queue_redraw)


func load_png(path: String, append: bool, tile_override: Vector2i = Vector2i.ZERO) -> String:
  if path.get_extension().to_lower() != "png":
    return "Choose a PNG file."
  if not FileAccess.file_exists(path):
    return "PNG file not found."
  var settings := {}
  var metadata_path := path.get_basename() + ".stack.json"
  if FileAccess.file_exists(metadata_path):
    var metadata := FileAccess.open(metadata_path, FileAccess.READ)
    if metadata == null:
      return "Could not read the adjacent metadata file."
    var parsed: Variant = JSON.parse_string(metadata.get_as_text())
    if not parsed is Dictionary or parsed.get("version") != 1:
      return "The adjacent metadata file must be version 1 JSON."
    settings = parsed

  var tile := tile_override
  if tile == Vector2i.ZERO:
    var width := _read_number(settings, "frame_width", TILE_SIZE)
    var height := _read_number(settings, "frame_height", width)
    if width < 1.0 or height < 1.0 or width > 2147483647 or height > 2147483647:
      return INVALID_TILE_ERROR
    tile = Vector2i(int(width), int(height))
    if width != tile.x or height != tile.y:
      return INVALID_TILE_ERROR

  var contents := FileAccess.get_file_as_bytes(path)
  var sheet := _decode_sheet(contents, tile)
  if sheet.has("error"):
    return sheet["error"]
  var action := {
    "name": path.get_file().get_basename(),
    "path": path,
    "digest": _sheet_digest(contents),
    "spacing": maxf(0.0, _read_number(settings, "slice_spacing", 0.5)),
    "squash": clampf(_read_number(settings, "squash", 1.0), 0.01, 1.0),
    "angle": _read_number(settings, "rotation_deg", DEFAULT_ANGLE),
    "scale": maxf(0.01, _read_number(settings, "preview_scale", _read_number(settings, "scale", DEFAULT_SCALE * 0.5) * 2.0))
  }
  action.merge(sheet)
  # 旧版のメタデータでは再生設定を変更しない。
  if settings.has("fps"):
    action["export_fps"] = clampi(int(_read_number(settings, "fps", 8)), 1, 60)
  if settings.get("loop") in ["repeat", "pingpong"]:
    action["export_loop"] = settings["loop"]
  if settings.has("frame_index"):
    action["export_frame"] = clampi(int(_read_number(settings, "frame_index", 0)), 0, int(sheet["frames"]) - 1)
  if settings.get("action_name") is String and not settings["action_name"].is_empty():
    action["name"] = settings["action_name"]
  if append or current < 0:
    actions.append(action)
    select_action(actions.size() - 1)
  else:
    actions[current] = action
    select_action(current)
  return ""


func set_slice_size(tile: Vector2i) -> String:
  if current < 0:
    return "Select an action before changing its slice dimensions."
  var action: Dictionary = actions[current]
  var texture: ImageTexture = action["texture"]
  var shape := _sheet_shape(Vector2i(texture.get_size()), tile)
  if shape.has("error"):
    return shape["error"]
  if action["tile"] != tile:
    # 元の寸法で読み込めなかった変更も、新しい寸法で再判定する。
    action.erase("rejected_digest")
  action.merge(shape, true)
  frame = clampi(frame, 0, int(action["frames"]) - 1)
  sheets_reloaded.emit()
  return ""


func select_action(index: int) -> void:
  if index < 0 or index >= actions.size():
    return
  current = index
  frame = 0
  angle_deg = actions[index]["angle"]
  _elapsed = 0.0
  _direction = 1


func delete_action(index: int) -> void:
  if index < 0 or index >= actions.size():
    return
  actions.remove_at(index)
  if actions.is_empty():
    reset_all()
  elif index == current:
    select_action(mini(index, actions.size() - 1))
  elif index < current:
    # 表示中のコマと再生位置はそのままにする。
    current -= 1


func reset_all() -> void:
  actions.clear()
  current = -1
  frame = 0
  _elapsed = 0.0
  _reload_elapsed = 0.0
  _direction = 1


func step(direction: int) -> void:
  if current < 0:
    return
  frame = posmod(frame + direction, actions[current]["frames"])
  _elapsed = 0.0
  _direction = 1


func adjust_spacing(direction: int) -> void:
  if current < 0:
    return
  var action: Dictionary = actions[current]
  action["spacing"] = maxf(0.0, snappedf(float(action["spacing"]) + direction * 0.1, 0.1))
  queue_redraw()


func adjust_camera(direction: int) -> void:
  if current < 0:
    return
  var action: Dictionary = actions[current]
  action["squash"] = clampf(snappedf(float(action["squash"]) + direction * 0.05, 0.01), 0.4, 1.0)
  queue_redraw()


func adjust_sprite_zoom(direction: int) -> void:
  if current < 0:
    return
  var action: Dictionary = actions[current]
  action["scale"] = maxf(1.0, float(action["scale"]) + direction)
  queue_redraw()


func _reload_changed_sheets() -> void:
  var reloaded := false
  for action: Dictionary in actions:
    var file := FileAccess.open(action["path"], FileAccess.READ)
    if file == null:
      continue
    var contents := file.get_buffer(file.get_length())
    if contents.is_empty():
      continue
    var digest := _sheet_digest(contents)
    if digest == action["digest"] or digest == action.get("rejected_digest"):
      continue
    # 上書き途中のデータは捨て、内容が変わるまで前の画像を表示する。
    if (
      contents.size() < PNG_MIN_SIZE
      or contents.slice(0, PNG_SIGNATURE.size()) != PackedByteArray(PNG_SIGNATURE)
      or contents.slice(-PNG_END.size()) != PackedByteArray(PNG_END)
    ):
      action["rejected_digest"] = digest
      continue
    var sheet := _decode_sheet(contents, action["tile"])
    if sheet.has("error"):
      action["rejected_digest"] = digest
      continue
    action.merge(sheet, true)
    action["digest"] = digest
    action.erase("rejected_digest")
    reloaded = true
  if reloaded:
    frame = mini(frame, int(actions[current]["frames"]) - 1)
    sheets_reloaded.emit()


func _decode_sheet(contents: PackedByteArray, tile: Vector2i) -> Dictionary:
  var image := Image.new()
  if contents.is_empty() or image.load_png_from_buffer(contents) != OK or image.is_empty():
    return {"error": "Could not load the PNG file."}
  var shape := _sheet_shape(image.get_size(), tile)
  if not shape.has("error"):
    shape["texture"] = ImageTexture.create_from_image(image)
  return shape


func _sheet_shape(dimensions: Vector2i, tile: Vector2i) -> Dictionary:
  if tile.x <= 0 or tile.y <= 0:
    return {"error": INVALID_TILE_ERROR}
  if dimensions.x % tile.x != 0 or dimensions.y % tile.y != 0:
    return {"error": SIZE_ERROR}
  return {
    "tile": tile,
    "frames": int(float(dimensions.y) / tile.y),
    "layers": int(float(dimensions.x) / tile.x)
  }


func _sheet_digest(contents: PackedByteArray) -> PackedByteArray:
  var context := HashingContext.new()
  context.start(HashingContext.HASH_SHA256)
  context.update(contents)
  return context.finish()


func _process(delta: float) -> void:
  if current < 0:
    return
  _reload_elapsed += delta
  if _reload_elapsed >= RELOAD_INTERVAL:
    _reload_elapsed = fmod(_reload_elapsed, RELOAD_INTERVAL)
    _reload_changed_sheets()
  if auto_rotate and not _dragging:
    angle_deg += delta * 45.0
  var count: int = actions[current]["frames"]
  if not playing or count < 2:
    return
  var interval := 1.0 / fps
  _elapsed += delta
  var ticks := int(_elapsed / interval)
  if ticks == 0:
    return
  _elapsed -= ticks * interval
  if ping_pong:
    # 折り返しを含む周期に換算し、端のコマを連続させない。
    var period := 2 * (count - 1)
    var position := frame if _direction > 0 else period - frame
    position = posmod(position + ticks, period)
    frame = mini(position, period - position)
    _direction = 1 if position < count - 1 else -1
  else:
    frame = posmod(frame + ticks, count)


func _gui_input(event: InputEvent) -> void:
  if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
    _dragging = event.pressed and current >= 0
    accept_event()
  elif event is InputEventMouseMotion and _dragging:
    if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
      _dragging = false
      return
    angle_deg += event.relative.x * 1.5
    accept_event()


func _draw() -> void:
  draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND)
  draw_texture_rect(_grid, Rect2(Vector2.ZERO, size), true)
  if current < 0 or size.x <= 0.0 or size.y <= 0.0:
    return

  var action: Dictionary = actions[current]
  var tile: Vector2 = Vector2(action["tile"])
  var magnification: float = action["scale"] * minf(size.x, size.y) / 320.0
  var spacing: float = action["spacing"] * magnification
  var squash: float = action["squash"]
  var layers: int = action["layers"]
  var anchor := (size * 0.5 + Vector2(0, spacing * (layers - 1) * 0.5)).round()

  var radians := deg_to_rad(angle_deg)
  var cosine := cos(radians) * magnification
  var sine := sin(radians) * magnification
  var axis_x := Vector2(cosine, sine * squash)
  var axis_y := Vector2(-sine, cosine * squash)
  var destination := Rect2(-tile * 0.5, tile)
  var row := clampi(frame, 0, int(action["frames"]) - 1)
  # 同じ回転中心を使い、下層から順に描画する。
  for layer in range(layers):
    var origin := anchor - Vector2(0, roundf(layer * spacing))
    draw_set_transform_matrix(Transform2D(axis_x, axis_y, origin))
    var source := Rect2(Vector2(tile.x * layer, tile.y * row), tile)
    draw_texture_rect_region(action["texture"], destination, source)
  draw_set_transform_matrix(Transform2D.IDENTITY)


func _read_number(settings: Dictionary, key: String, fallback: float) -> float:
  var value: Variant = settings.get(key, fallback)
  if (value is float or value is int) and is_finite(float(value)):
    return float(value)
  return fallback
