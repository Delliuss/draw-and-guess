extends Control

class_name DrawingCanvas

var cursor_pos: Vector2 = Vector2(-100, -100)

# Настройки кисти
var brush_color: Color = Color.BLACK
var brush_size: float = 6.0
var is_eraser: bool = false

# Модификаторы режима "Телефон"
var mod_invisible_ink: bool = false
var mod_limited_ink: bool = false
var mod_blind_mode: bool = false

var max_ink: float = 3000.0 # Запас пикселей длины линии
var current_ink: float = 3000.0

# Хранилище штрихов: [{"points": PackedVector2Array, "color": Color, "size": float, "time": float}]
var strokes: Array = []
var current_stroke: Dictionary = {}
var is_drawing: bool = false

signal ink_changed(ratio: float)

func _ready():
	# Ограничиваем отрисовку границами холста
	clip_contents = true

func _process(_delta):
	# Для модификатора "Невидимые чернила" перерисовываем холст каждый кадр, чтобы линии плавно исчезали
	if mod_invisible_ink and strokes.size() > 0:
		queue_redraw()

func _gui_input(event: InputEvent):
	# 1. Обновляем координаты прицела кисти (для тача на Android и мыши на ПК/Web)
	if event is InputEventScreenTouch:
		cursor_pos = event.position if event.pressed else Vector2(-100, -100)
		queue_redraw()
	elif event is InputEventScreenDrag:
		cursor_pos = event.position
		queue_redraw()
	elif event is InputEventMouseMotion or event is InputEventMouseButton:
		cursor_pos = event.position
		queue_redraw()

	# 2. Логика самого рисования (остаётся без изменений)
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if mod_limited_ink and current_ink <= 0:
				return
			is_drawing = true
			current_stroke = {
				"points": PackedVector2Array([event.position]),
				"color": Color.WHITE if is_eraser else brush_color,
				"size": brush_size * 2.0 if is_eraser else brush_size,
				"time": Time.get_ticks_msec() / 1000.0
			}
			strokes.append(current_stroke)
			queue_redraw()
		else:
			is_drawing = false

	elif event is InputEventMouseMotion and is_drawing:
		if mod_limited_ink and current_ink <= 0:
			is_drawing = false
			return
		var pts: PackedVector2Array = current_stroke["points"]
		var last_pt = pts[pts.size() - 1]
		var dist = last_pt.distance_to(event.position)
		if dist > 2.0:
			pts.append(event.position)
			current_stroke["points"] = pts
			current_stroke["time"] = Time.get_ticks_msec() / 1000.0
			if mod_limited_ink and not is_eraser:
				current_ink = max(0.0, current_ink - dist)
				emit_signal("ink_changed", current_ink / max_ink)
			queue_redraw()


func _draw():
	# Белый фон листа
	draw_rect(Rect2(Vector2.ZERO, size), Color.WHITE)

	if mod_blind_mode:
		return # В слепом режиме холст остаётся белым до конца раунда

	var now = Time.get_ticks_msec() / 1000.0
	for stroke in strokes:
		var col: Color = stroke["color"]
		if mod_invisible_ink:
			var age = now - stroke["time"]
			if age > 1.2:
				continue
			col.a = clamp(1.0 - (age / 1.2), 0.0, 1.0)

		var pts: PackedVector2Array = stroke["points"]
		var sz: float = stroke["size"]
		if pts.size() == 1:
			draw_circle(pts[0], sz * 0.5, col)
		elif pts.size() > 1:
			draw_polyline(pts, col, sz, true)
	# Рисуем видимый прицел кисти на белом листе
	if cursor_pos.x >= 0 and cursor_pos.y >= 0:
		var r = brush_size if is_eraser else brush_size * 0.5
		draw_arc(cursor_pos, max(r, 3.0), 0, TAU, 24, Color("#2D3142"), 1.5, true)


func undo():
	if strokes.size() > 0:
		strokes.pop_back()
		queue_redraw()

func clear_canvas():
	strokes.clear()
	current_ink = max_ink
	emit_signal("ink_changed", 1.0)
	queue_redraw()

# Экспорт рисунка в Base64 PNG для отправки на сервер
func export_to_base64() -> String:
	# Создаём изолированный SubViewport ровно под размер текущего холста
	var svp := SubViewport.new()
	svp.size = Vector2i(size)
	svp.render_target_update_mode = SubViewport.UPDATE_ONCE
	svp.transparent_bg = false

	# Создаём копию нашего холста внутри SubViewport
	var temp_canvas := DrawingCanvas.new()
	temp_canvas.size = size
	temp_canvas.strokes = strokes.duplicate(true)
	temp_canvas.mod_invisible_ink = false
	temp_canvas.mod_blind_mode = false

	svp.add_child(temp_canvas)
	add_child(svp)

	# Ждём один кадр, чтобы SubViewport отрисовал штрихи
	await RenderingServer.frame_post_draw

	var img: Image = svp.get_texture().get_image()
	img.resize(640, 480, Image.INTERPOLATE_BILINEAR)

	# Удаляем временные узлы
	svp.queue_free()

	var jpg_buffer: PackedByteArray = img.save_jpg_to_buffer(0.85)
	return Marshalls.raw_to_base64(jpg_buffer)
