extends Control

class_name LobbyCanvas

var strokes: Array = []
var current_pts: Array = []
var is_drawing: bool = false

func _ready():
	mouse_filter = Control.MOUSE_FILTER_PASS
	Network.lobby_stroke_received.connect(_on_remote_stroke)

func _gui_input(event: InputEvent):
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			is_drawing = true
			current_pts = [[event.position.x, event.position.y]]
		else:
			if is_drawing and current_pts.size() > 0:
				_add_stroke(current_pts)
				Network.send_lobby_draw(current_pts)
			is_drawing = false
			current_pts = []
		queue_redraw()

	elif event is InputEventMouseMotion and is_drawing:
		var last = Vector2(current_pts[-1][0], current_pts[-1][1])
		if last.distance_to(event.position) > 3.0:
			current_pts.append([int(event.position.x), int(event.position.y)])
			queue_redraw()

func _on_remote_stroke(pts: Array):
	if pts.size() > 0:
		_add_stroke(pts)
		queue_redraw()

func _add_stroke(pts: Array):
	var packed := PackedVector2Array()
	for p in pts:
		if p.size() >= 2:
			packed.append(Vector2(p[0], p[1]))
	strokes.append(packed)
	# Ограничиваем историю 60 линиями, чтобы не тормозило при долгом ожидании
	if strokes.size() > 60:
		strokes.pop_front()

func clear_all():
	strokes.clear()
	current_pts.clear()
	queue_redraw()

func _draw():
	var col = Color("#2D3142", 0.75) 
	for pts in strokes:
		if pts.size() == 1:
			draw_circle(pts[0], 1.5, col)
		elif pts.size() > 1:
			draw_polyline(pts, col, 3.0, true)

	# Рисуем текущую линию игрока в реальном времени
	if current_pts.size() > 1:
		var live := PackedVector2Array()
		for p in current_pts:
			live.append(Vector2(p[0], p[1]))
		draw_polyline(live, col, 3.0, true)
