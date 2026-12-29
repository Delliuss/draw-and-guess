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

# Финальный альбом (SHOWCASE)
@onready var showcase_phase = $ShowcasePhase
@onready var showcase_header = $ShowcasePhase/ShowcaseHeader
@onready var chain_list = $ShowcasePhase/ChainScroll/ChainList
@onready var next_chain_btn = $ShowcasePhase/NavButtons/NextChainBtn
@onready var back_to_lobby_btn = $ShowcasePhase/NavButtons/BackToLobbyBtn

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
	Network.submission_progress.connect(_on_submission_progress)
	Network.game_over.connect(_on_game_over)

func _build_palette():
	for col in PALETTE_COLORS:
		var btn = Button.new()
		btn.custom_minimum_size = Vector2(36, 36)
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

	next_chain_btn.pressed.connect(_show_next_chain)
	back_to_lobby_btn.pressed.connect(func():
		get_parent()._show_screen(get_parent().menu_screen)
	)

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

# --- ФИНАЛЬНЫЙ АЛЬБОМ (SHOWCASE) ---

@onready var chain_scroll = $ShowcasePhase/ChainScroll
@onready var summary_box = $ShowcasePhase/SummaryBox
@onready var summary_label = $ShowcasePhase/SummaryBox/SummaryLabel

var visible_steps_count: int = 1 # Сколько шагов текущей цепочки уже открыто
var is_showing_summary: bool = false # Показываем ли финальное сравнение "Было -> Стало"

func _on_game_over(chains_dict: Dictionary):
	is_timer_running = false
	choose_phase.visible = false
	guess_phase.visible = false
	draw_phase.visible = false
	waiting_phase.visible = false
	showcase_phase.visible = true
	phase_title.text = "РАЗБОР ЦЕПОЧЕК"
	progress_label.text = ""

	all_chains.clear()
	for owner_id in chains_dict.keys():
		all_chains.append(chains_dict[owner_id])

	current_chain_idx = 0
	visible_steps_count = 1
	is_showing_summary = false
	_render_current_chain()

func _show_next_chain():
	if all_chains.size() == 0:
		return

	var chain: Array = all_chains[current_chain_idx]

	# 1. Если открыты ещё не все шаги цепочки — открываем следующий рисунок или подпись
	if visible_steps_count < chain.size():
		visible_steps_count += 1
		_render_current_chain()
		# Автопрокрутка списка вниз к новому элементу
		await get_tree().process_frame
		chain_scroll.scroll_vertical = int(chain_scroll.get_v_scroll_bar().max_value)

	# 2. Если цепочка открыта полностью, но итог "От чего к чему" ещё не показан — показываем его
	elif not is_showing_summary:
		is_showing_summary = true
		_render_current_chain()

	# 3. Если итог уже посмотрели — переходим к следующей цепочке
	else:
		current_chain_idx = (current_chain_idx + 1) % all_chains.size()
		visible_steps_count = 1
		is_showing_summary = false
		_render_current_chain()

func _render_current_chain():
	for child in chain_list.get_children():
		child.queue_free()

	if all_chains.size() == 0:
		return

	var chain: Array = all_chains[current_chain_idx]
	var first_author = chain[0].get("author", "Игрок") if chain.size() > 0 else "Игрок"
	showcase_header.text = "Цепочка %d из %d (Начал: %s)" % [current_chain_idx + 1, all_chains.size(), first_author]

	# Режим итогового сравнения: "Исходная фраза --> Финальная фраза"
	if is_showing_summary:
		chain_scroll.visible = false
		summary_box.visible = true

		var start_phrase = str(chain[0].get("content", ""))
		var end_phrase = start_phrase
		# Ищем последнюю текстовую догадку в цепочке
		for i in range(chain.size() - 1, -1, -1):
			if chain[i].get("type") == "text":
				end_phrase = str(chain[i].get("content", ""))
				break

		summary_label.text = "Было:\n«%s»\n\n||\n\nСтало:\n«%s»" % [start_phrase, end_phrase]

		if current_chain_idx + 1 < all_chains.size():
			next_chain_btn.text = "Следующая цепочка ->"
		else:
			next_chain_btn.text = "К первой цепочке <"
		return

	# Режим пошагового показа рисунков и подписей
	chain_scroll.visible = true
	summary_box.visible = false

	for i in range(min(visible_steps_count, chain.size())):
		var step = chain[i]
		var card = VBoxContainer.new()
		var author_lbl = Label.new()
		author_lbl.add_theme_color_override("font_color", Color("#4A4A4A"))

		if i == 0:
			author_lbl.text = "Исходная фраза (%s):" % str(step.get("author", ""))
		elif step.get("type") == "image":
			author_lbl.text = "Рисунок (%s):" % str(step.get("author", ""))
		else:
			author_lbl.text = "Догадка (%s):" % str(step.get("author", ""))

		card.add_child(author_lbl)

		if step.get("type") == "text":
			var text_lbl = Label.new()
			text_lbl.add_theme_color_override("font_color", Color("#1A1A1A"))
			text_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			text_lbl.text = "«%s»" % str(step.get("content", ""))
			card.add_child(text_lbl)
		elif step.get("type") == "image":
			var tex_rect = TextureRect.new()
			tex_rect.custom_minimum_size = Vector2(420, 315)
			tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			tex_rect.texture = _base64_to_texture(step.get("content", ""))
			card.add_child(tex_rect)

		var sep = HSeparator.new()
		card.add_child(sep)
		chain_list.add_child(card)

	# Обновляем текст на кнопке внизу
	if visible_steps_count < chain.size():
		next_chain_btn.text = "Показать дальше (%d/%d) ->" % [visible_steps_count, chain.size()]
	else:
		next_chain_btn.text = "Показать итог: Было -> Стало ✨"

func _base64_to_texture(base64_str: String) -> ImageTexture:
	if base64_str == "":
		return null
	var raw = Marshalls.base64_to_raw(base64_str)
	var img = Image.new()
	if img.load_jpg_from_buffer(raw) == OK:
		return ImageTexture.create_from_image(img)
	return null
