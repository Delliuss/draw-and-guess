extends Control

# Верхняя панель
@onready var phase_title = $TopBar/PhaseTitle
@onready var timer_bar = $TopBar/TimerBar
@onready var progress_label = $TopBar/ProgressLabel

# Фаза выбора 1 из 3 фраз (CHOOSE_PHRASE)
@onready var choose_phase = $ChoosePhrasePhase
@onready var choice_btns = [
	$ChoosePhrasePhase/VBox/ChoiceBtn1,
	$ChoosePhrasePhase/VBox/ChoiceBtn2,
	$ChoosePhrasePhase/VBox/ChoiceBtn3
]

# Фаза угадывания картинки (GUESS)
@onready var guess_phase = $GuessPhase
@onready var drawing_preview = $GuessPhase/VBox/DrawingPreview
@onready var prompt_hint = $GuessPhase/VBox/PromptHint
@onready var word_input = $GuessPhase/VBox/WordInput
@onready var submit_word_btn = $GuessPhase/VBox/SubmitWordBtn

# Фаза рисования (DRAW)
@onready var draw_phase = $DrawPhase
@onready var word_to_draw_label = $DrawPhase/HeaderRow/WordToDrawLabel
@onready var palette_grid = $DrawPhase/CenterArea/LeftPalette
@onready var eraser_btn = $DrawPhase/CenterArea/RightTools/EraserBtn
@onready var fill_btn = $DrawPhase/CenterArea/RightTools/FillBtn
@onready var undo_btn = $DrawPhase/CenterArea/RightTools/UndoBtn
@onready var clear_btn = $DrawPhase/CenterArea/RightTools/ClearBtn
@onready var canvas: DrawingCanvas = $DrawPhase/CenterArea/CanvasHolder/DrawingCanvas
@onready var ink_bar = $DrawPhase/CenterArea/RightTools/InkBar
@onready var submit_draw_btn = $DrawPhase/CenterArea/RightTools/SubmitDrawBtn

# Фаза ожидания
@onready var waiting_phase = $WaitingPhase

# Финальный альбом в стиле Draw & Guess (SHOWCASE)
@onready var showcase_phase = $ShowcasePhase
@onready var album_sheet = $ShowcasePhase/AlbumSheet
@onready var slide_view = $ShowcasePhase/AlbumSheet/SlideView
@onready var drawer_avatar = $ShowcasePhase/AlbumSheet/SlideView/TopSticker/DrawerAvatar
@onready var drawer_name = $ShowcasePhase/AlbumSheet/SlideView/TopSticker/DrawerName
@onready var prompt_text = $ShowcasePhase/AlbumSheet/SlideView/TopSticker/PromptSticker/PromptText
@onready var slide_image = $ShowcasePhase/AlbumSheet/SlideView/SlideImage
@onready var bottom_sticker = $ShowcasePhase/AlbumSheet/SlideView/BottomSticker
@onready var guesser_avatar = $ShowcasePhase/AlbumSheet/SlideView/BottomSticker/GuesserAvatar
@onready var guesser_name = $ShowcasePhase/AlbumSheet/SlideView/BottomSticker/GuesserName
@onready var guess_text = $ShowcasePhase/AlbumSheet/SlideView/BottomSticker/GuessSticker/GuessText

@onready var vote_view = $ShowcasePhase/AlbumSheet/VoteView
@onready var comparison_label = $ShowcasePhase/AlbumSheet/VoteView/ComparisonLabel
@onready var vote_yes_btn = $ShowcasePhase/AlbumSheet/VoteView/VoteButtons/VoteYesBtn
@onready var vote_no_btn = $ShowcasePhase/AlbumSheet/VoteView/VoteButtons/VoteNoBtn
@onready var votes_count_label = $ShowcasePhase/AlbumSheet/VoteView/VotesCountLabel
@onready var host_next_btn = $ShowcasePhase/HostNextBtn

var current_phase: String = ""
var time_left: float = 0.0
var is_timer_running: bool = false
var has_submitted: bool = false
var current_choices: Array = []

var all_chains: Array = []
var current_chain_idx: int = 0

const PALETTE_COLORS = [
	Color.BLACK, Color.WHITE, Color.DIM_GRAY, Color.LIGHT_GRAY,
	Color.RED, Color.DARK_RED, Color.ORANGE, Color.YELLOW,
	Color.GREEN, Color.DARK_GREEN, Color.CYAN, Color.BLUE,
	Color.DARK_BLUE, Color.PURPLE, Color.HOT_PINK, Color.SADDLE_BROWN
]

func _ready():
	_build_palette()
	_connect_ui()
	Network.vote_result_received.connect(_on_vote_result_received)
	Network.submission_progress.connect(_on_submission_progress)
	Network.game_over.connect(_on_game_over)
	Network.showcase_synced.connect(_on_showcase_synced)

func _build_palette():
	for col in PALETTE_COLORS:
		var btn = Button.new()
		btn.custom_minimum_size = Vector2(52, 52)
		var style = StyleBoxFlat.new()
		style.bg_color = col
		style.set_corner_radius_all(6)
		style.set_border_width_all(2)
		style.border_color = Color.DARK_SLATE_GRAY
		btn.add_theme_stylebox_override("normal", style)
		btn.add_theme_stylebox_override("hover", style)
		btn.add_theme_stylebox_override("pressed", style)
		btn.pressed.connect(func():
			canvas.is_eraser = false
			canvas.is_fill_mode = false
			canvas.brush_color = col
		)
		palette_grid.add_child(btn)

func _connect_ui():
	for i in range(3):
		choice_btns[i].pressed.connect(func():
			if i < current_choices.size():
				_submit_choice(current_choices[i])
		)

	submit_word_btn.pressed.connect(_submit_word)
	submit_draw_btn.pressed.connect(_submit_drawing)

	$DrawPhase/CenterArea/RightTools/SizesRow/SizeSmallBtn.pressed.connect(func(): canvas.brush_size = 3.0; canvas.is_eraser = false; canvas.is_fill_mode = false)
	$DrawPhase/CenterArea/RightTools/SizesRow/SizeMedBtn.pressed.connect(func(): canvas.brush_size = 8.0; canvas.is_eraser = false; canvas.is_fill_mode = false)
	$DrawPhase/CenterArea/RightTools/SizesRow/SizeLargeBtn.pressed.connect(func(): canvas.brush_size = 18.0; canvas.is_eraser = false; canvas.is_fill_mode = false)
	
	eraser_btn.pressed.connect(func(): canvas.is_eraser = true)
	undo_btn.pressed.connect(func(): canvas.undo())
	clear_btn.pressed.connect(func(): canvas.clear_canvas())
	canvas.ink_changed.connect(func(ratio): ink_bar.value = ratio * 100.0)

	fill_btn.pressed.connect(func():
		canvas.is_eraser = false
		canvas.is_fill_mode = true
	)

	host_next_btn.pressed.connect(func(): Network.showcase_next())
	vote_yes_btn.pressed.connect(func(): Network.showcase_vote(true))
	vote_no_btn.pressed.connect(func(): Network.showcase_vote(false))

func _process(delta):
	if not is_timer_running:
		return
	time_left -= delta
	timer_bar.value = max(0.0, time_left)
	if time_left <= 0.0:
		is_timer_running = false
		_auto_submit_on_timeout()

func start_phase(phase: String, prompt: Dictionary, settings: Dictionary):
	current_phase = phase
	has_submitted = false
	progress_label.text = ""

	choose_phase.visible = false
	guess_phase.visible = false
	draw_phase.visible = false
	waiting_phase.visible = false
	showcase_phase.visible = false

	match phase:
		"CHOOSE_PHRASE":
			phase_title.text = "ВЫБЕРИ ФРАЗУ"
			current_choices = prompt.get("choices", ["Скрипучая дверь", "Бег Наруто", "Лунная тень"])
			for i in range(3):
				choice_btns[i].text = current_choices[i] if i < current_choices.size() else ""
			choose_phase.visible = true
			_start_timer(float(settings.get("choose_time", 15)))

		"DRAW":
			phase_title.text = "НАРИСУЙ ФРАЗУ"
			var sender_name = str(prompt.get("author", ""))
			var sender_ava = int(prompt.get("author_avatar", 0))
			$DrawPhase/HeaderRow/SenderAvatar.texture = Network.get_avatar_texture(sender_ava)
			word_to_draw_label.text = "От %s: %s" % [sender_name, str(prompt.get("content", ""))]
			canvas.clear_canvas()
			_apply_modifiers(settings)
			draw_phase.visible = true
			_start_timer(float(settings.get("draw_time", 60)))

		"GUESS":
			phase_title.text = "ЧТО ПРОИСХОДИТ НА КАРТИНКЕ?"
			var sender_name = str(prompt.get("author", "игрок"))
			var sender_ava = int(prompt.get("author_avatar", 0))
			$GuessPhase/VBox/SenderAvatar.texture = Network.get_avatar_texture(sender_ava)
			drawing_preview.texture = _base64_to_texture(prompt.get("content", ""))
			prompt_hint.text = "Прислал рисунок %s — что здесь происходит?" % sender_name
			word_input.text = ""
			guess_phase.visible = true
			_start_timer(float(settings.get("guess_time", 30)))

func _apply_modifiers(settings: Dictionary):
	canvas.mod_invisible_ink = settings.get("invisible_ink", false)
	canvas.mod_limited_ink = settings.get("limited_ink", false)
	canvas.mod_blind_mode = settings.get("blind_mode", false)

	var no_eraser = settings.get("no_eraser", false)
	eraser_btn.visible = not no_eraser
	undo_btn.visible = not no_eraser
	clear_btn.visible = not no_eraser

	ink_bar.visible = canvas.mod_limited_ink
	ink_bar.value = 100.0

func _start_timer(seconds: float):
	time_left = seconds
	timer_bar.max_value = seconds
	timer_bar.value = seconds
	is_timer_running = true

func _auto_submit_on_timeout():
	if has_submitted:
		return
	match current_phase:
		"CHOOSE_PHRASE":
			var fallback = current_choices[0] if current_choices.size() > 0 else "Скрипучая дверь"
			_submit_choice(fallback)
		"GUESS":
			_submit_word()
		"DRAW":
			_submit_drawing()

func _submit_choice(phrase: String):
	if has_submitted:
		return
	has_submitted = true
	is_timer_running = false
	Network.submit_turn("text", phrase)
	_show_waiting()

func _submit_word():
	if has_submitted:
		return
	has_submitted = true
	is_timer_running = false
	var text = word_input.text.strip_edges()
	if text == "":
		text = "Непонятная мазня"
	Network.submit_turn("text", text)
	_show_waiting()

func _submit_drawing():
	if has_submitted:
		return
	has_submitted = true
	is_timer_running = false
	var base64_img = await canvas.export_to_base64()
	Network.submit_turn("image", base64_img)
	_show_waiting()

func _show_waiting():
	choose_phase.visible = false
	guess_phase.visible = false
	draw_phase.visible = false
	waiting_phase.visible = true

func _on_submission_progress(submitted: int, total: int):
	progress_label.text = "Готовы: %d / %d" % [submitted, total]

# --- СИНХРОННЫЙ АЛЬБОМ И ГОЛОСОВАНИЕ (SHOWCASE) ---

func _on_game_over(data: Dictionary):
	is_timer_running = false
	choose_phase.visible = false
	guess_phase.visible = false
	draw_phase.visible = false
	waiting_phase.visible = false
	showcase_phase.visible = true

	all_chains = data.get("chains", [])
	host_next_btn.visible = (str(Network.user_id) == str(data.get("is_host_id", "")))
	_render_showcase_slide(int(data.get("chain_idx", 0)), int(data.get("step_idx", 2)), {}, int(data.get("total_players", 0)))

func _on_showcase_synced(chain_idx: int, step_idx: int, votes: Dictionary, _scores: Dictionary, total_players: int = 0):
	_render_showcase_slide(chain_idx, step_idx, votes, total_players)

func _render_showcase_slide(chain_idx: int, step_idx: int, votes: Dictionary, total_players: int = 0):
	if chain_idx >= all_chains.size():
		return
	current_chain_idx = chain_idx
	var chain: Array = all_chains[chain_idx]
	phase_title.text = "АЛЬБОМ %d ИЗ %d" % [chain_idx + 1, all_chains.size()]
	progress_label.text = ""

	# Экран голосования "Верно угадано?" (step_idx == -1)
	if step_idx == -1:
		slide_view.visible = false
		vote_view.visible = true
		var start_text = str(chain[0].get("content", ""))
		var end_text = start_text
		for i in range(chain.size() - 1, -1, -1):
			if chain[i].get("type") == "text":
				end_text = str(chain[i].get("content", ""))
				break
		comparison_label.text = "«%s»   --->   «%s»" % [start_text, end_text]
		var total = total_players if total_players > 0 else all_chains.size()
		votes_count_label.text = "Проголосовало: %d из %d" % [votes.size(), total]
		# Кнопка "Дальше ->" заблокирована, пока не проголосуют все!
		host_next_btn.disabled = (votes.size() < total)
		return

	# На остальных слайдах кнопка разблокирована
	host_next_btn.disabled = false

	# Экран листа альбома с верхним и нижним стикерами
	slide_view.visible = true
	vote_view.visible = false

	var prompt_step = chain[max(0, step_idx - 2)]
	var draw_step = chain[min(chain.size() - 1, step_idx - 1)]
	var guess_step = chain[min(chain.size() - 1, step_idx)]

	var top_sticker = $ShowcasePhase/AlbumSheet/SlideView/TopSticker
	drawer_avatar.texture = Network.get_avatar_texture(int(draw_step.get("author_avatar", 0)))
	drawer_name.text = str(draw_step.get("author", ""))
	prompt_text.text = str(prompt_step.get("content", ""))

	slide_image.texture = _base64_to_texture(draw_step.get("content", ""))

	var has_guess = (guess_step.get("type") == "text" and step_idx < chain.size())
	if has_guess:
		bottom_sticker.visible = true
		guesser_avatar.texture = Network.get_avatar_texture(int(guess_step.get("author_avatar", 0)))
		guesser_name.text = str(guess_step.get("author", ""))
		guess_text.text = str(guess_step.get("content", ""))
	else:
		bottom_sticker.visible = false

	# Прячем элементы перед резким появлением
	top_sticker.modulate.a = 0.0
	slide_image.modulate.a = 0.0
	bottom_sticker.modulate.a = 0.0

	await get_tree().process_frame
	top_sticker.pivot_offset = top_sticker.size / 2.0
	slide_image.pivot_offset = slide_image.size / 2.0
	bottom_sticker.pivot_offset = bottom_sticker.size / 2.0

	# 1. ПУФ! — Резкий удар верхнего стикера
	_slam_element(top_sticker, "ПУФ!", Vector2(180, 90), -12.0)

	# 2. БАМ! — Через 0.35 сек впечатывается рисунок по центру
	await get_tree().create_timer(0.35).timeout
	if not is_inside_tree(): return
	_slam_element(slide_image, "БАМ!", album_sheet.size * 0.5, 8.0)

	# 3.  ПАФ! — Медленное нагнетающее приближение к нижнему углу, затем резкий удар догадки
	if has_guess:
		await get_tree().create_timer(0.35).timeout
		if not is_inside_tree(): return

		# Наезжаем альбомом на нижний правый угол (где появится догадка)
		album_sheet.pivot_offset = Vector2(album_sheet.size.x * 0.85, album_sheet.size.y * 0.9)
		var zoom_tw = create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
		zoom_tw.tween_property(album_sheet, "scale", Vector2(1.22, 1.22), 0.55)

		# Интригующее многоточие перед появлением текста
		var suspense = Label.new()
		suspense.text = "..."
		suspense.add_theme_font_size_override("font_size", 52)
		suspense.add_theme_color_override("font_color", Color("#2D3142"))
		suspense.add_theme_color_override("font_outline_color", Color.WHITE)
		suspense.add_theme_constant_override("outline_size", 6)
		suspense.position = Vector2(album_sheet.size.x - 240, album_sheet.size.y - 110)
		suspense.z_index = 45
		album_sheet.add_child(suspense)

		await zoom_tw.finished
		if is_instance_valid(suspense):
			suspense.queue_free()
		if not is_inside_tree(): return

		# Резкий отскок камеры обратно + удар штампа "ПАФ!"
		var reset_tw = create_tween().set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
		reset_tw.tween_property(album_sheet, "scale", Vector2(1.0, 1.0), 0.14)
		_slam_element(bottom_sticker, "ПАФ!", Vector2(album_sheet.size.x - 180, album_sheet.size.y - 90), -10.0)

func _on_vote_result_received(matched: bool, yes_count: int, total_count: int):
	votes_count_label.text = "Голосов ЗА: %d из %d" % [yes_count, total_count]

	# Создаём всплывающий баннер поверх экрана
	var banner = Label.new()
	banner.text = "СОВПАЛО!" if matched else "НЕ СОВПАЛО!"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	banner.add_theme_font_size_override("font_size", 64)
	banner.add_theme_color_override("font_color", Color("#2B9348") if matched else Color("#E63946"))
	banner.add_theme_color_override("font_outline_color", Color.WHITE)
	banner.add_theme_constant_override("outline_size", 8)

	banner.set_anchors_preset(Control.PRESET_CENTER)
	banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	banner.grow_vertical = Control.GROW_DIRECTION_BOTH
	banner.scale = Vector2(0.1, 0.1)
	add_child(banner)

	await get_tree().process_frame
	banner.pivot_offset = banner.size / 2.0

	# Пружинистая анимация появления и плавного исчезновения
	var tw = create_tween()
	tw.tween_property(banner, "scale", Vector2(1.15, 1.15), 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(banner, "scale", Vector2(1.0, 1.0), 0.15)
	tw.tween_interval(1.4)
	tw.tween_property(banner, "modulate:a", 0.0, 0.4)
	tw.tween_callback(banner.queue_free)

	# Если совпало (>= 50%) — запускаем фейерверк из двух залпов слева и справа
	if matched:
		_spawn_firework(Vector2(size.x * 0.25, size.y * 0.45))
		_spawn_firework(Vector2(size.x * 0.75, size.y * 0.45))
	
	host_next_btn.disabled = false

func _spawn_firework(pos: Vector2):
	var colors = [
		Color("#FFBE0B"), Color("#FF006E"), Color("#3A86FF"),
		Color("#06D6A0"), Color("#FF6B6B"), Color("#8338EC")
	]
	for i in range(36):
		var spark = ColorRect.new()
		spark.size = Vector2(12, 12)
		spark.pivot_offset = spark.size / 2.0
		spark.color = colors[i % colors.size()]
		spark.position = pos
		spark.z_index = 100 # Поверх всех карточек и кнопок
		add_child(spark)

		var angle = (TAU / 36.0) * i + randf_range(-0.15, 0.15)
		var dist = randf_range(120.0, 320.0)
		var target_pos = pos + Vector2(cos(angle), sin(angle)) * dist + Vector2(0, 80.0)

		var tw = create_tween().set_parallel(true)
		tw.tween_property(spark, "position", target_pos, randf_range(0.7, 1.2)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(spark, "rotation", randf_range(-6.0, 6.0), 1.1)
		tw.tween_property(spark, "scale", Vector2(0.1, 0.1), 1.1).set_delay(0.2)
		tw.tween_property(spark, "modulate:a", 0.0, 0.4).set_delay(0.7)
		tw.chain().tween_callback(spark.queue_free)

func _base64_to_texture(base64_str: String) -> ImageTexture:
	if base64_str == "":
		return null
	var raw = Marshalls.base64_to_raw(base64_str)
	var img = Image.new()
	if img.load_jpg_from_buffer(raw) == OK:
		return ImageTexture.create_from_image(img)
	return null

# Эффект резкого "штампа" в стиле манги 
func _slam_element(target: Control, sfx_text: String, sfx_pos: Vector2, angle_deg: float):
	target.modulate.a = 1.0
	target.scale = Vector2(1.55, 1.55)
	target.rotation_degrees = randf_range(-4.0, 4.0)

	var tw = create_tween().set_parallel(true)
	tw.tween_property(target, "scale", Vector2(1.0, 1.0), 0.12).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	tw.tween_property(target, "rotation_degrees", 0.0, 0.12)

	# Лёгкая встряска всего листа альбома при ударе
	var orig_pos = album_sheet.position
	var shake = create_tween()
	shake.tween_property(album_sheet, "position", orig_pos + Vector2(randf_range(-8, 8), randf_range(-8, 8)), 0.04)
	shake.tween_property(album_sheet, "position", orig_pos + Vector2(randf_range(-5, 5), randf_range(-5, 5)), 0.04)
	shake.tween_property(album_sheet, "position", orig_pos, 0.04)

	# Манга-спецэффект ("ПУФ!", "БАМ!", "ПАФ!")
	var sfx = Label.new()
	sfx.text = sfx_text
	sfx.add_theme_font_size_override("font_size", 46)
	sfx.add_theme_color_override("font_color", Color("#FFBE0B"))
	sfx.add_theme_color_override("font_outline_color", Color("#1A1A1A"))
	sfx.add_theme_constant_override("outline_size", 8)
	sfx.position = sfx_pos
	sfx.rotation_degrees = angle_deg
	sfx.scale = Vector2(1.8, 1.8)
	sfx.z_index = 50
	album_sheet.add_child(sfx)

	await get_tree().process_frame
	if not is_instance_valid(sfx): return
	sfx.pivot_offset = sfx.size / 2.0

	var sfx_tw = create_tween()
	sfx_tw.tween_property(sfx, "scale", Vector2(1.0, 1.0), 0.1).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	sfx_tw.tween_interval(0.25)
	sfx_tw.tween_property(sfx, "modulate:a", 0.0, 0.12)
	sfx_tw.tween_callback(sfx.queue_free)
