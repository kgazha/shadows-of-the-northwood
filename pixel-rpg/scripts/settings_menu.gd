class_name SettingsMenu
extends CanvasLayer
## Меню настроек «Теней Северного Леса»: открывать/закрывать клавишей Esc
## (физический KEY_ESCAPE — клавиша в игре была свободна: в скриптах нет ни
## одного KEY_*, диалоги листаются E/ЛКМ/ui_accept, не Esc). Узел создаёт
## world._ready (интеграционный запрос — отдельным хунком); стартует СКРЫТЫМ,
## в скрытом виде mouse_filter=IGNORE — «невидимое стекло» над игрой не остаётся.
##
## Громкости: три слайдера «Общая»/«Музыка»/«Эффекты» (HSlider, 0..1, шаг 0.05),
## инициализация ИЗ ФАКТИЧЕСКИ ПРИМЕНЁННОГО к аудио-шинам (t37 V-03): шины — это то,
## что реально слышно, поэтому меню не может показать одно, а играть другое. Раньше
## UI читал GameAudio.I (user://audio_cfg.json), а звук диктовала meta audio.* (Sfx),
## и при рассогласовании (испорченный/устаревший cfg) цифры расходились. Нет живого
## аудио-узла -> Sfx.get_volume -> GameAudio.I -> DEF_VOL (прежний фолбэк).
## Live-применение на слух при каждом шаге: set_volumes(..., save=false) — шины
## мгновенно, без IO; запись user://audio_cfg.json — по отпусканию слайдера
## (drag_ended) и по «Сброс». GameAudio сам читает/пишет audio_cfg.json в
## _ready/_save_cfg — своего user://settings.json здесь нет.
##
## Тумблер «Ход по правому клику» написан СТРОГО против внешнего контракта
## параллельной фичи: ClickMove.is_on() -> bool, ClickMove.set_on(v: bool).
## Файла может не быть — preload запрещён (несуществующий preload ломает
## компиляцию всего скрипта), только ResourceLoader.exists + load в момент
## открытия. Порядок поиска: автозагрузка /root/ClickMove -> скрипт с
## class_name ClickMove и статическими методами. Ничего не найдено — строка
## скрыта (никаких падений и SCRIPT ERROR).
##
## Перехват ввода пока меню открыто — осознанно модалный режим, как штатные
## диалоги/модалка выбора класса (меню НЕ на весь экран, но мир за ним
## замирает). Причина: WASD/кувырок/атака в player.gd полляются
## (Input.get_vector / is_action_pressed в _physics_process), поэтому
## set_input_as_handled над ними бессилен — событие «съедено», а опрос всё
## равно читает зажатую клавишу. Единственный штатный рычаг в игре —
## GameState.input_locked (ранний return в player.gd гейтит ход, кувырок,
## атаку; world.gd гейтит E/F5/F9/Q/1-4; мобов паузит). Надёжность возврата:
## * поверх чужих окон не открываемся (_busy): диалог, модалка класса, фейд
##   перехода или любой внешний input_locked -> Esc молча отказывает (ui_deny),
##   lock нам «чужой» не достаётся и close() всегда снимает ровно свой;
## * все нажатия клавиш меню проглатывает в _input (он раньше GUI и
##   _unhandled_input), мышь вне панели гасит полноэкранная затемняющая вуаль
##   MOUSE_FILTER_STOP — до world._unhandled_input не доходит ничего, его
##   софтлок-страховка (снимает lock при закрытых окнах) наше меню не разлокает;
## * _process() добирает lock, если экзотическое событие (например, курсор
##   закрай окна) всё же просочился и страховка его сняла;
## * close() и _exit_tree() возвращает lock гарантированно.
## Побочный эффект (как у диалогов): мобы замирают — меню = пауза. Это и есть
## ответ на «WASD/атака за меню не должны проходить»: полностью выполнить его
## без GameState.input_locked при polled-вводе невозможно, а блокировать вовсе
## ничего — означало бы стрелять себя по слайдерам и уходить из-под меню в бой.
##
## Клавиатурная навигация по меню отключена (фокус FOCUS_NONE, клавиши
## глотаются) — меню мышиное, как модалка создания героя; Esc и клик мимо
## панели — закрыть.
##
## Секция «Управление» — статичная двухколоночная таблица «действие — клавиша»
## для первопроходца (удержание VK Play: игрок не должен гадать про ПКМ/J/M).
## Клавиши взяты ИЗ КОДА, а не из головы: project.godot [input] (move_* —
## WASD+стрелки, roll — SPACE, attack — ЛКМ, interact — E, potion — Q,
## skill_1..4 — 1..4, quicksave F5 / quickload F9), click_move.gd (ход по
## ПКМ), journal.gd (J, закрытие J/Tab/Esc), minimap.gd (M), Esc — это меню.
## Только Label'ы (IGNORE) — модалка-лок и мышиный контракт не затронуты;
## плотность шрифта 7 и зазор 1 — панель целиком влезает в 640×360 (мерки qa8).

const CM_PATH := "res://scripts/click_move.gd"
const CM_CLASS := "ClickMove"
const MM_PATH := "res://scripts/minimap.gd"
const MM_CLASS := "Minimap"
const FRAME_PATH := "res://assets/ui/panel_frame.png"  # та же Kenney 9-slice рамка, что у окон hud
## т37 V-03: слайдер -> аудио-шина, чей уровень он двигает (и из которой читается).
const VOL_BUS := {"master": "Master", "music": "Music", "sfx": "SFX"}

## «Управление»: действие — клавиша. Порядок чтения = частота применения.
## Ключевые слова клавиш (WASD/SPACE/E/Q/J/M/F5/F9/Esc/ЛКМ/ПКМ) — эталон для
## qa8; менять можно только ВМЕСТЕ с фактическими обработчиками кода.
const CONTROLS_TABLE: Array = [
	["Ход", "WASD / стрелки"],
	["Ход по клику", "ПКМ"],
	["Атака", "ЛКМ"],
	["Кувырок", "SPACE"],
	["Трогать / диалог", "E"],
	["Скиллы", "1  2  3  4"],
	["Зелье из трав", "Q"],
	["Журнал заданий", "J"],
	["Миникарта", "M"],
	["Сохранить / загрузить", "F5 / F9"],
	["Меню (пауза)", "Esc"],
]

var dim: ColorRect             # полноэкранная вуаль: открыта -> STOP, скрыта -> IGNORE
var panel: PanelContainer
var master_slider: HSlider
var mus_slider: HSlider
var sfx_slider: HSlider
var master_pct: Label
var mus_pct: Label
var sfx_pct: Label
var cm_row: HBoxContainer      # строка тумблера ПКМ-хода; нет ClickMove -> скрыта
var cm_btn: Button
var _cm_api                    # ClickMove: автозагрузка-узел либо GDScript со статиками
var mm_row: HBoxContainer      # строка тумблера миникарты; нет Minimap -> скрыта
var bf_row: HBoxContainer      # t23: строка «Смелые эффекты» (ядро, виден всегда)
var bf_btn: Button
var i2ev_btn: Button           # t35 I2: «События в пути» (второй в bf_row, мерка c37)
var fog_btn: Button            # t50 (30.11): «Туман в подземельях» (третий в bf_row)
var mm_btn: Button
var _mm_api                    # Minimap: GDScript со статиками (паттерн _cm_api)
var sv_export: LineEdit        # «Сейв»: readonly-строка экспорта (выделение+копия)
var sv_import: LineEdit        # «Сейв»: поле вставки строки импорта
var sv_apply_btn: Button
var sv_msg: Label              # тост результата прямо в секции
var ct_col: VBoxContainer      # правая колонка «Управление» (в _build переставляется в HBox)
var gm_row: HBoxContainer      # c37: секция «Игра» — выход из залипшего забега
var btn_new_game: Button       # «Новая игра»: двухступенчатое подтверждение
var btn_load_game: Button      # «Загрузить»: тот же do_quickload, что F9
var _ng_armed := false         # «Новая игра» в вооружённом состоянии («Точно?…»)
var _ng_token := 0             # гаситель старых таймеров: disarm/перезаряд обнуляет смысл
var _open := false
var _holds_lock := false   # t29 B-07: input_locked сейчас поставлен НАМИ (паттерн Shop)

func _ready() -> void:
	layer = 20                   # выше hud (1) и фейда переходов (10)
	_build()
	_set_open(false)             # контракт: старт скрытым + мышь насквозь

# --- открытие / закрытие ---

func open() -> void:
	if _open:
		return
	if _busy():                  # чужой диалог/модалка/фейд/lock — не открываемся
		GameAudio.sfx("ui_deny")
		return
	_sync_audio()
	_refresh_click_move()        # фича могла «прилететь» между открытиями — перепроверка
	_refresh_minimap()           # фича могла «прилететь» между открытиями — перепроверка
	_refresh_bold_fx()           # t23: тумблер ядра — синхронизация с сейвом/флагом
	_refresh_enroute()           # t35 I2: «События в пути» — та же синхронизация
	_refresh_dgfog()             # t50 (30.11): «Туман в подземельях»
	# t29 B-07 (реестр t28): open/close теперь АТОМАРНЫ по владению — lock ставится
	# ДО показа панели и с пометкой «он наш», close() снимает ровно свой lock.
	# Двойное Esc в один кадр (открыться-и-закрыться) не может оставить висячий
	# lock: ни один кадр не существует «меню закрыто, а lock наш и непонятно чей».
	GameState.input_locked = true
	_holds_lock = true
	_ng_disarm()  # c37: «Точно?» живёт внутри одного открытия; повторное Esc — сброс
	btn_load_game.disabled = not FileAccess.file_exists(SaveVault.SAVE_PATH)  # c37: «Загрузить» — только при сейве
	get_viewport().gui_release_focus()  # свежее открытие — без чужого фокуса (Tab наведёт с нуля)
	_set_open(true)
	GameAudio.sfx("ui_click")

func close() -> void:
	if not _open:
		return
	_ng_disarm()  # c37: закрыли меню — неостывшая «Новая игра» не доживает до нового открытия
	_set_open(false)
	_release_lock()
	GameAudio.sfx("ui_click")

func is_open() -> bool:
	return _open

func _set_open(o: bool) -> void:
	_open = o
	visible = o
	# Скрыто: мышь насквозь (self.visible и так глушит поддерево в GUI-хит-тесте,
	# но фильтры ставим явно — по контракту «mouse_filter=IGNORE когда скрыт»,
	# и узел, оставленный видимым по чужой прихоти, не должен остаться стеклом).
	dim.mouse_filter = Control.MOUSE_FILTER_STOP if o else Control.MOUSE_FILTER_IGNORE
	panel.mouse_filter = Control.MOUSE_FILTER_STOP if o else Control.MOUSE_FILTER_IGNORE

## Вернуть lock, который поставило меню. Если поверх успел открыться диалог
## (отложенный колбэк) и lock перешёл к нему — не трогаем: снимет сам advance().
## t29 B-07: плюс явное владение — чужой lock (поставленный не нами) меню не снимает
## никогда, даже если `_open` по какой-то причине был true поверх него.
func _release_lock() -> void:
	if _holds_lock and GameState.input_locked and not _ui_windows_open():
		GameState.input_locked = false
	_holds_lock = false

## Страховка: world._unhandled_input при первом же просочившемся событии снимает
## lock (софтлок-страховка game-кода). Возвращаем, пока меню открыто и окна чисты.
func _process(_delta: float) -> void:
	if _open and not GameState.input_locked and not _ui_windows_open():
		GameState.input_locked = true
		_holds_lock = true  # t29 B-07: перелок — тоже наше владение (close снимет его)

func _exit_tree() -> void:
	if _open:
		_open = false
		visible = false
		_release_lock()

# --- ввод ---

func _input(event: InputEvent) -> void:
	# _input идёт раньше GUI и _unhandled_input: Esc перехватываем первыми.
	if not (event is InputEventKey) or event.echo:
		return
	if _open:
		# Меню мышиное: глотаем ВСЕ клавиатурные события, включая release:
		# дошедшее до world-страховки release-событие снимало бы наш
		# input_locked до перелока в _process (мигание блокировки).
		# Исключение №1 — редакторы текста секции «Сейв»: пока LineEdit в фокусе,
		# пропускаем клавиши к GUI (набор/Ctrl+V/Ctrl+C). Просочившееся release
		# безопасно: lock держит перелок в _process (страховка уже в контракте).
		# Исключение №2 (c37) — клавиатурная навигация секции «Игра»: Tab
		# наводит фокус (и перенаводит между двумя кнопками), Enter/Space/
		# стрелки доходят до фокусной кнопки. Без фокуса на нашей кнопке
		# пропускаем РОВНО Tab — остальной мир по-прежнему не видит ни Q, ни J,
		# ни WASD (матрица qa_s2 «swallowed while open» не затронута).
		var fo := get_viewport().gui_get_focus_owner()
		if fo is LineEdit and is_ancestor_of(fo):
			if event.pressed and event.physical_keycode == KEY_ESCAPE:
				close()  # Esc из поля — закрыть меню (по контракту Esc всегда закрывает)
				get_viewport().set_input_as_handled()
				return
			return
		var ev := event as InputEventKey
		if _nav_key(ev):
			if fo is Button and is_ancestor_of(fo):
				if ev.pressed and ev.physical_keycode == KEY_TAB:
					# Явная пересадка фокуса (шаг между двумя кнопками): не зависит
					# от цепочки фокуса вьюпорта — клавиатура работает и на
					# headless/экзотах, где GUI-фокус-машина молчит (probe c37).
					if fo == btn_load_game:
						btn_new_game.grab_focus()
					else:
						btn_load_game.grab_focus()
					get_viewport().set_input_as_handled()
					return
				return  # Enter/Space — фокусная кнопка сама отжмёт в GUI-фазе
			if ev.pressed and ev.physical_keycode == KEY_TAB:
				# первый Tab: на «Загрузить» (если активна), иначе сразу «Новая игра»
				(btn_new_game if btn_load_game.disabled else btn_load_game).grab_focus()
				get_viewport().set_input_as_handled()
				return
		if ev.pressed and ev.physical_keycode == KEY_ESCAPE:
			close()
		get_viewport().set_input_as_handled()
		return
	if event.pressed and event.physical_keycode == KEY_ESCAPE:
		if not _busy():
			open()
			get_viewport().set_input_as_handled()
		return

## c37: клавиши навигации меню (набор узкий специально — навигация «Игры»,
## не планшеть всего GUI).
func _nav_key(ev: InputEventKey) -> bool:
	match ev.physical_keycode:
		KEY_TAB, KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, \
		KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN:
			return true
	return false

## Клик мимо панели — закрыть (вуаль под панелью, по панели клики не проходят).
func _on_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and event.button_index == MOUSE_BUTTON_LEFT:
		close()

# --- сборка панели (стиль как у окон hud: тема 8 px, Kenney-рамка 9-slice) ---

func _build() -> void:
	var th := Theme.new()
	UIFont.apply(th, 9)  # t27 P1-1: пиксельный шрифт с кириллицей, базовая ступень 8 -> 9
	dim = ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.gui_input.connect(_on_dim_input)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	panel = PanelContainer.new()
	panel.theme = th
	var frame_tex: Texture2D = null
	if ResourceLoader.exists(FRAME_PATH):
		frame_tex = load(FRAME_PATH)
	else:
		push_warning("Нет ассета: assets/ui/panel_frame.png — панель настроек без рамки")
	if frame_tex != null:
		var sb := StyleBoxTexture.new()
		sb.texture = frame_tex
		sb.region_rect = Rect2(0, 0, 32, 32)
		sb.texture_margin_left = 4
		sb.texture_margin_top = 4
		sb.texture_margin_right = 4
		sb.texture_margin_bottom = 4
		sb.content_margin_left = 10
		sb.content_margin_top = 8
		sb.content_margin_right = 10
		sb.content_margin_bottom = 8
		panel.add_theme_stylebox_override("panel", sb)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vb)
	center.add_child(panel)

	var title := Label.new()
	title.text = "Настройки"
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", Color(1, 0.9, 0.55))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(title)

	# --- «Игра» (c37 P0): выход из залипшего забега. Первым блоком левой колонки:
	# когда забег сломан (авторезюме в стену), эти две кнопки важнее громкостей.
	# Мышь + клавиатура: это первые FOCUS_ALL-кнопки меню (прочие — мышиные),
	# Tab наводит, Enter/Space жмут; эскалация Esc не затронута (_input ниже).
	var gm_title := Label.new()
	gm_title.text = "Игра"
	gm_title.add_theme_font_size_override("font_size", 9)
	gm_title.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	gm_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(gm_title)
	gm_row = HBoxContainer.new()
	gm_row.add_theme_constant_override("separation", 6)
	gm_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn_load_game = Button.new()
	btn_load_game.text = "Загрузить"
	btn_load_game.add_theme_font_size_override("font_size", 8)
	btn_load_game.tooltip_text = "Тот же путь, что F9: последний сохранённый забег. Кнопка активна, только если сейв есть на диске."
	btn_load_game.pressed.connect(_on_load_game)
	btn_new_game = Button.new()
	btn_new_game.text = "Новая игра"
	btn_new_game.add_theme_font_size_override("font_size", 8)
	btn_new_game.tooltip_text = "Конец круга решением, а не смертью: забег сгорает (пепел круга — по канону §4), вечный мета-прогресс и Амулет остаются. Требует подтверждения."
	btn_new_game.pressed.connect(_on_new_game_pressed)
	gm_row.add_child(btn_load_game)
	gm_row.add_child(btn_new_game)
	vb.add_child(gm_row)

	# три строки громкости: подпись — слайдер 0..1 (шаг 0.05) — проценты
	master_slider = HSlider.new()
	mus_slider = HSlider.new()
	sfx_slider = HSlider.new()
	master_pct = _row_label("")
	mus_pct = _row_label("")
	sfx_pct = _row_label("")
	_vol_row(vb, "Общая", master_slider, master_pct)
	_vol_row(vb, "Музыка", mus_slider, mus_pct)
	_vol_row(vb, "Эффекты", sfx_slider, sfx_pct)

	# тумблер ПКМ-хода — виден, только когда фича ClickMove реально в проекте
	cm_row = HBoxContainer.new()
	cm_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cm_btn = Button.new()
	cm_btn.toggle_mode = true
	cm_btn.focus_mode = Control.FOCUS_NONE
	cm_btn.add_theme_font_size_override("font_size", 8)
	cm_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	cm_btn.toggled.connect(_on_cm_toggled)
	cm_row.add_child(cm_btn)
	cm_row.visible = false
	vb.add_child(cm_row)

	# тумблер миникарты — виден, только когда фича Minimap реально в проекте
	mm_row = HBoxContainer.new()
	mm_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mm_btn = Button.new()
	mm_btn.toggle_mode = true
	mm_btn.focus_mode = Control.FOCUS_NONE
	mm_btn.add_theme_font_size_override("font_size", 8)
	mm_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	mm_btn.toggled.connect(_on_mm_toggled)
	mm_row.add_child(mm_btn)
	mm_row.visible = false
	vb.add_child(mm_row)

	# t23 «VFX смело» (лист W5B, вердикт 25.11): «Смелые эффекты» — тумблер
	# ядра (не опциональной фичи), потому виден всегда. Дефолт ВКЛ.
	bf_row = HBoxContainer.new()
	bf_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bf_btn = Button.new()
	bf_btn.toggle_mode = true
	bf_btn.focus_mode = Control.FOCUS_NONE
	bf_btn.add_theme_font_size_override("font_size", 8)
	bf_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	bf_btn.tooltip_text = "Волна удара, брызги, рамка-виньетка, добивание, след стрелы, свист промаха, тень-лужа смерти. Выкл — только прежние эффекты."
	bf_btn.toggled.connect(_on_bf_toggled)
	bf_row.add_child(bf_btn)
	vb.add_child(bf_row)

	# I2 «Ритм в пути» (t35, 26.11, волна «Интерес v1»): «События в пути» —
	# ночные патрули на дорогах локаций и ответка на шум убийств. Дефолт ВКЛ
	# (вердикт «мир не коридор»); OFF — ни одного события I2, числа целые.
	# ВТОРЫМ BUTTON'ом в строку bold_fx, а не новой строкой: мерка c37
	# (панель влезает в 640×360) — продуктовая, высота не растёт.
	i2ev_btn = Button.new()
	i2ev_btn.toggle_mode = true
	i2ev_btn.focus_mode = Control.FOCUS_NONE
	i2ev_btn.add_theme_font_size_override("font_size", 8)
	i2ev_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	i2ev_btn.tooltip_text = "Ночные патрули на дорогах и ответка на шум убийств. Выкл — дороги спокойны."
	i2ev_btn.toggled.connect(_on_i2ev_toggled)
	bf_row.add_child(i2ev_btn)

	# t50 (30.11, вердикт пользователя «туман войны в закрытых пространствах»):
	# «Туман в подземельях» — третьим BUTTON'ом в ту же bf_row (мерка c37 —
	# высота панели не растёт). Дефолт ВКЛ; OFF = вуаль не надевается вовсе
	# (прежнее поведение, путь слабых машин и QA).
	fog_btn = Button.new()
	fog_btn.toggle_mode = true
	fog_btn.focus_mode = Control.FOCUS_NONE
	fog_btn.add_theme_font_size_override("font_size", 8)
	fog_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	fog_btn.tooltip_text = "Пещера, Пепелище и ходы: за обзором героя карта скрыта до исследования. Выкл — вся зона видна сразу."
	fog_btn.toggled.connect(_on_fog_toggled)
	bf_row.add_child(fog_btn)

	# --- «Управление»: двухколоночная шпаргалка (действие | клавиша) ---
	# Не в общий список, а в ПРАВУЮ колонку (перестановка в конце _build):
	# 11 строк вертикально раздували панель до 424 px — за пределы 360.
	ct_col = VBoxContainer.new()
	ct_col.add_theme_constant_override("separation", 2)
	ct_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ct_col.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var ct_title := Label.new()
	ct_title.text = "Управление"
	ct_title.add_theme_font_size_override("font_size", 9)
	ct_title.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	ct_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ct_col.add_child(ct_title)
	var ct_box := VBoxContainer.new()
	ct_box.add_theme_constant_override("separation", 1)  # плотная таблица
	ct_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for r in CONTROLS_TABLE:
		_key_row(ct_box, String(r[0]), String(r[1]))
	ct_col.add_child(ct_box)

	# --- «Сейв»: переносной бэкап (SaveVault; RETENTION_NG_PLUS §5.2) ---
	var sv_title := Label.new()
	sv_title.text = "Сейв"
	sv_title.add_theme_font_size_override("font_size", 9)
	sv_title.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
	sv_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(sv_title)

	var row_e := HBoxContainer.new()
	row_e.add_theme_constant_override("separation", 6)
	row_e.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var exp_btn := Button.new()
	exp_btn.text = "Экспорт"
	exp_btn.focus_mode = Control.FOCUS_NONE
	exp_btn.add_theme_font_size_override("font_size", 8)
	exp_btn.tooltip_text = "Строка сейва в это поле и в буфер обмена (если площадка отдаёт буфер)."
	exp_btn.pressed.connect(_on_sv_export)
	sv_export = LineEdit.new()
	sv_export.editable = false           # readonly: мышь выделяет, Ctrl+C копирует
	sv_export.custom_minimum_size = Vector2(150, 0)
	sv_export.add_theme_font_size_override("font_size", 8)
	row_e.add_child(exp_btn)
	row_e.add_child(sv_export)
	vb.add_child(row_e)

	var row_i := HBoxContainer.new()
	row_i.add_theme_constant_override("separation", 6)
	row_i.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sv_import = LineEdit.new()
	sv_import.placeholder_text = "Вставь сейв..."
	sv_import.custom_minimum_size = Vector2(150, 0)
	sv_import.add_theme_font_size_override("font_size", 8)
	sv_apply_btn = Button.new()
	sv_apply_btn.text = "Применить"
	sv_apply_btn.focus_mode = Control.FOCUS_NONE
	sv_apply_btn.add_theme_font_size_override("font_size", 8)
	sv_apply_btn.pressed.connect(_on_sv_import)
	row_i.add_child(sv_import)
	row_i.add_child(sv_apply_btn)
	vb.add_child(row_i)

	sv_msg = Label.new()
	sv_msg.add_theme_font_size_override("font_size", 8)  # t27 P1-1: 7 -> 8
	sv_msg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(sv_msg)

	var reset_btn := Button.new()
	reset_btn.text = "Сброс"
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.add_theme_font_size_override("font_size", 8)
	reset_btn.tooltip_text = "Громкости по умолчанию (%d %%). Ход по ПКМ не трогаем — его умолчание принадлежит ClickMove." % int(GameAudio.DEF_VOL * 100.0)
	reset_btn.pressed.connect(_on_reset)
	vb.add_child(reset_btn)

	var hint := Label.new()
	hint.text = "Esc или клик мимо — закрыть"
	hint.add_theme_font_size_override("font_size", 8)  # t27 P1-1: 7 -> 8
	hint.add_theme_color_override("font_color", Color(1, 1, 1, 0.45))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(hint)

	# Перестановка в конце сборки: панель = ДВЕ КОЛОНКИ — слева привычные
	# громкости/тумблеры/сейв, справа шпаргалка «Управление». Соотношение
	# 231x424 (одной колонкой) не влезало в канву 640x360; двумя — высота
	# остаётся базовой, ширина ~400 (мерки qa8).
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 14)
	cols.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.remove_child(vb)
	cols.add_child(vb)
	vb.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cols.add_child(ct_col)
	panel.add_child(cols)

func _row_label(t: String) -> Label:
	var l := Label.new()
	l.text = t
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

## Строка таблицы «Управление»: действие слева (шрифт 7), клавиша справа тёплым
## цветом. Оба — Label IGNORE: в секции нет ни фокусируемых, ни кликабельных
## элементов — модалка-лок настроек (ввод глотается _input, мышь держит вуаль)
## остаётся ровно тем, что описано в шапке файла.
func _key_row(box: VBoxContainer, act: String, key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var la := Label.new()
	la.text = act
	la.add_theme_font_size_override("font_size", 8)  # t27 P1-1: 7 -> 8
	la.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	la.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lk := Label.new()
	lk.text = key
	lk.add_theme_font_size_override("font_size", 8)  # t27 P1-1: 7 -> 8
	lk.add_theme_color_override("font_color", Color(1, 0.93, 0.65))
	lk.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lk.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(la)
	row.add_child(lk)
	box.add_child(row)

## Строка громкости: подпись — HSlider 0..1 шаг 0.05 — процент.
## FOCUS_NONE (меню мышиное); IGNORE только у подписей — сам слайдер остаётся
## STOP: перетаскивание не выпускает клик в мир/вуаль, лок модального контракта
## при драге незыблем (эмуляция драга покрыта QA).
## value_changed — live-звук без IO; drag_ended — сохранение audio_cfg.json.
func _vol_row(vb: VBoxContainer, t: String, sl: HSlider, pct: Label) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	# ВАЖНО: page>0 в Godot 4.7 Range ограничивает value сверху величиной max-page
	# (при page=0.25 громкость 0.8 читалась как 0.75, 100% была недостижима).
	# Постраничный ход клавишами этому слайдеру не нужен — он FOCUS_NONE.
	sl.page = 0.0
	sl.custom_minimum_size = Vector2(120, 10)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.focus_mode = Control.FOCUS_NONE
	sl.value_changed.connect(func(_v: float) -> void: _apply())
	sl.drag_ended.connect(func(_v: float) -> void: _save_now())
	pct.custom_minimum_size = Vector2(26, 0)
	row.add_child(_row_label(t))
	row.add_child(sl)
	row.add_child(pct)
	vb.add_child(row)

# --- громкости ---

## Жив ли вообще хоть один владелец звука: без него шины висят на заводских 0 дБ
## (1.0), и читать с них было бы нечестно — тогда прежний фолбэк DEF_VOL.
func _audio_alive() -> bool:
	return (GameAudio.I != null and is_instance_valid(GameAudio.I)) \
		or (Sfx.I != null and is_instance_valid(Sfx.I))

## т37 V-03: единый источник истины громкости = ФАКТИЧЕСКИ применённое к шинам.
## Шины пишут ровно два места, и оба через linear_to_db(v): GameAudio
## ._apply_bus_volumes() и Sfx._apply_buses() — значит обратное чтение dB (и мьют
## как 0) даёт слышимое значение БЕЗ второго хранилища, с которым UI может разойтись
## (находка t36 V-03: UI — cfg, звук — meta audio.*). Откат по порядку: шина ->
## Sfx -> GameAudio.I -> DEF_VOL (аудио ещё не родилось).
func _applied_volume(kind: String) -> float:
	var idx := AudioServer.get_bus_index(String(VOL_BUS.get(kind, "Master")))
	if idx >= 0 and _audio_alive():
		if AudioServer.is_bus_mute(idx):
			return 0.0
		return clampf(db_to_linear(AudioServer.get_bus_volume_db(idx)), 0.0, 1.0)
	if Sfx.I != null and is_instance_valid(Sfx.I):
		return Sfx.get_volume(kind)
	if GameAudio.I != null and is_instance_valid(GameAudio.I):
		match kind:
			"master":
				return GameAudio.I.master_vol
			"music":
				return GameAudio.I.music_vol
			"sfx":
				return GameAudio.I.sfx_vol
	return GameAudio.DEF_VOL

## Инициализация слайдеров тем, что звучит (см. _applied_volume). Открытие меню не
## должно писать audio_cfg.json «на ровном месте» — только set_value_no_signal.
## Значения вне сетки шага (сейв старой версии/чужой конфиг) округляются к 0.05.
func _sync_audio() -> void:
	master_slider.set_value_no_signal(snappedf(_applied_volume("master"), 0.05))
	mus_slider.set_value_no_signal(snappedf(_applied_volume("music"), 0.05))
	sfx_slider.set_value_no_signal(snappedf(_applied_volume("sfx"), 0.05))
	_sync_pct_labels()

func _sync_pct_labels() -> void:
	master_pct.text = "%d%%" % int(round(master_slider.value * 100.0))
	mus_pct.text = "%d%%" % int(round(mus_slider.value * 100.0))
	sfx_pct.text = "%d%%" % int(round(sfx_slider.value * 100.0))

## Live-применение на слух: шины мгновенно, БЕЗ записи файла (перетаскивание
## даёт десятки value_changed — IO на отпускание, см. drag_ended/_save_now).
func _apply() -> void:
	_sync_pct_labels()
	if GameAudio.I != null:
		GameAudio.I.set_volumes(mus_slider.value, sfx_slider.value, master_slider.value, false)

## Сохранение по отпусканию слайдера: одна запись user://audio_cfg.json на драг.
func _save_now() -> void:
	if GameAudio.I != null:
		GameAudio.I.set_volumes(mus_slider.value, sfx_slider.value, master_slider.value, true)
	else:
		_sync_pct_labels()
	# t31: зеркало в meta-хранилище (audio.*) — переживает зачистку круга и
	# даёт Sfx единственный источник истины на старте, даже без GameAudio-конфига.
	Sfx.persist_volumes(master_slider.value, mus_slider.value, sfx_slider.value)

func _on_reset() -> void:
	var d := snappedf(GameAudio.DEF_VOL, 0.05)
	master_slider.set_value_no_signal(d)   # сетка шага: сигнал бы всё равно сделал _apply
	mus_slider.set_value_no_signal(d)
	sfx_slider.set_value_no_signal(d)
	_sync_pct_labels()
	if GameAudio.I != null:
		GameAudio.I.set_volumes(d, d, d, true)  # «Сброс» — жмём один раз, пишем сразу
	Sfx.persist_volumes(d, d, d)  # t31: сброс обязан уехать и в meta (audio.*)
	GameAudio.sfx("ui_confirm")

# --- тумблер «Ход по правому клику» (внешний контракт ClickMove) ---

## Резолв против контракта по порядку: автозагрузка-узел -> скрипт по пути
## со статиками (preload отсутствующего файла = мёртвый скрипт, потому только
## ResourceLoader.exists + load в момент открытия). QA на 4.7.2.stable: классы
## class_name в рантаймовом ClassDB ОТСУТСТВУЮТ (ClassDB.class_exists("ClickMove")
## == false при живом скрипте со статиками), поэтому ClassDB здесь не приврата.
## Ничего -> null -> строка скрыта.
func _resolve_click_move():
	var node := get_tree().root.get_node_or_null(NodePath(CM_CLASS))
	if node != null and node.has_method("is_on") and node.has_method("set_on"):
		return node
	if not ResourceLoader.exists(CM_PATH):
		return null
	var sc := load(CM_PATH) as GDScript
	if sc == null:
		return null
	var names: Array = []
	for m in sc.get_script_method_list():
		names.append(String((m as Dictionary).get("name", "")))
	if names.has("is_on") and names.has("set_on"):
		return sc
	push_warning("ClickMove без is_on/set_on — контракт не выполнен, тумблер скрыт")
	return null

## Вызывается при каждом открытии: фича появляется позже этой задачи.
func _refresh_click_move() -> void:
	_cm_api = _resolve_click_move()
	if _cm_api == null:
		cm_row.visible = false
		return
	var on := false
	if _cm_api is Node:
		on = bool(_cm_api.call("is_on"))
	else:
		on = bool((_cm_api as GDScript).call("is_on"))
	cm_btn.set_pressed_no_signal(on)  # программная установка — без сигнала toggled
	_cm_refresh_text(on)
	cm_row.visible = true

func _cm_refresh_text(on: bool) -> void:
	cm_btn.text = "Ход по правому клику — %s" % ("вкл" if on else "выкл")

func _on_cm_toggled(on: bool) -> void:
	GameAudio.sfx("ui_click")
	_cm_refresh_text(on)
	if _cm_api != null:
		_cm_api.call("set_on", on)   # персист — ответственность ClickMove

# --- тумблер миникарты (тот же контракт is_on/set_on, что у ClickMove) ---

## Резолв против контракта: узел-автозагрузка -> скрипт class_name Minimap из
## ГЛОБАЛЬНОГО СПИСКА КЛАССОВ ProjectSettings (ClassDB.class_exists НЕ видит
## скриптовые классы — проба на 4.7.2) -> проверка файла и статик is_on/set_on.
## Ничего -> null -> строка скрыта.
func _resolve_minimap():
	var node := get_tree().root.get_node_or_null(NodePath(MM_CLASS))
	if node != null and node.has_method("is_on") and node.has_method("set_on"):
		return node
	var known := false
	for g in ProjectSettings.get_global_class_list():
		if String((g as Dictionary).get("class", "")) == MM_CLASS:
			known = true
			break
	if not known:
		return null
	if not ResourceLoader.exists(MM_PATH):
		push_warning("Minimap зарегистрирован, но %s отсутствует — тумблер скрыт" % MM_PATH)
		return null
	var sc := load(MM_PATH) as GDScript
	if sc == null:
		return null
	var names: Array = []
	for m in sc.get_script_method_list():
		names.append(String((m as Dictionary).get("name", "")))
	if names.has("is_on") and names.has("set_on"):
		return sc
	push_warning("Minimap без is_on/set_on — контракт не выполнен, тумблер скрыт")
	return null

## Вызывается при каждом открытии: фича появляется позже этого хунка.
func _refresh_minimap() -> void:
	_mm_api = _resolve_minimap()
	if _mm_api == null:
		mm_row.visible = false
		return
	var on := false
	if _mm_api is Node:
		on = bool(_mm_api.call("is_on"))
	else:
		on = bool((_mm_api as GDScript).call("is_on"))
	mm_btn.set_pressed_no_signal(on)
	_mm_refresh_text(on)
	mm_row.visible = true

func _mm_refresh_text(on: bool) -> void:
	mm_btn.text = "Миникарта (M) — %s" % ("вкл" if on else "выкл")

func _on_mm_toggled(on: bool) -> void:
	GameAudio.sfx("ui_click")
	_mm_refresh_text(on)
	if _mm_api != null:
		_mm_api.call("set_on", on)   # персист — ответственность Minimap

# --- t23 «Смелые эффекты»: состояние живёт в GameState.bold_fx (сейв аддитивен) ---

func _refresh_bold_fx() -> void:
	bf_btn.set_pressed_no_signal(GameState.bold_fx)
	_bf_refresh_text(GameState.bold_fx)

func _bf_refresh_text(on: bool) -> void:
	bf_btn.text = "Смелые эффекты — %s" % ("вкл" if on else "выкл")

func _on_bf_toggled(on: bool) -> void:
	GameAudio.sfx("ui_click")
	_bf_refresh_text(on)
	GameState.bold_fx = on

# --- I2 «Ритм в пути»: состояние живёт в GameState.enroute_events (сейв аддитивен) ---

func _refresh_enroute() -> void:
	i2ev_btn.set_pressed_no_signal(GameState.enroute_events)
	_i2ev_refresh_text(GameState.enroute_events)

func _i2ev_refresh_text(on: bool) -> void:
	i2ev_btn.text = "События в пути — %s" % ("вкл" if on else "выкл")

func _on_i2ev_toggled(on: bool) -> void:
	GameAudio.sfx("ui_click")
	_i2ev_refresh_text(on)
	GameState.enroute_events = on

# --- t50 «Туман в подземельях» (30.11): состояние в GameState.fog_dungeons ---

func _refresh_dgfog() -> void:
	fog_btn.set_pressed_no_signal(GameState.fog_dungeons)
	_fog_refresh_text(GameState.fog_dungeons)

func _fog_refresh_text(on: bool) -> void:
	fog_btn.text = "Туман в подземельях — %s" % ("вкл" if on else "выкл")

func _on_fog_toggled(on: bool) -> void:
	GameAudio.sfx("ui_click")
	_fog_refresh_text(on)
	GameState.fog_dungeons = on
	# мир применим сразу (active-зону перекинуть без выхода; паттерн этой
	# панели — get_parent() = world, см. do_quickload ниже)
	var w = get_parent()
	if w != null and w.has_method("on_dg_setting_changed"):
		w.on_dg_setting_changed()

# --- «Сейв»: экспорт/импорт строкового бэкапа (вся логика — в SaveVault) ---

func _on_sv_export() -> void:
	var t := SaveVault.export_text()
	if t == "":
		_sv_msg("Сейва ещё нет — экспортировать нечего", false)
		GameAudio.sfx("ui_deny")
		return
	sv_export.text = t
	sv_export.select(0, t.length())  # предвыделение: сразу видно, что копируем
	# Буфер — best-effort: на десктопе/WebGL есть, на headless/экзотах тихий
	# фолбэк — readonly-строка с предвыделением и Ctrl+C всегда остаются.
	var copied := false
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(t)
		copied = DisplayServer.clipboard_has()
	_sv_msg("Скопировано в буфер" if copied else "Выделено: Ctrl+C", true)
	GameAudio.sfx("ui_confirm")

func _on_sv_import() -> void:
	var s := sv_import.text.strip_edges()
	if s == "":
		# Пустой ввод — только мерцание отказа: без тоста, без crash, файл не тронут.
		GameAudio.sfx("ui_deny")
		_sv_blink(sv_apply_btn)
		return
	if SaveVault.import_text(s) == OK:
		sv_import.text = ""
		sv_export.text = ""
		_sv_msg("Сейв восстановлен. Перезайдите (F9) или перезапустите", true)
		# В реестре GameAudio нет ui_purchase — канонное «успех» имя ui_confirm.
		GameAudio.sfx("ui_confirm")
	else:
		_sv_msg("Не похоже на наш сейв", false)
		GameAudio.sfx("ui_deny")
		_sv_blink(sv_apply_btn)

func _sv_msg(text: String, ok: bool) -> void:
	sv_msg.text = text
	sv_msg.add_theme_color_override("font_color",
		Color(0.6, 0.9, 0.6) if ok else Color(0.85, 0.65, 0.4))  # t18: отказ — пыльный амбер, не «кровяной»

## Мерцание отказа: тройное падение modulate (Tween, без оверхеда в _process).
func _sv_blink(btn: Button) -> void:
	var tw := create_tween()
	tw.set_loops(3)
	tw.tween_property(btn, "modulate", Color(1.0, 0.72, 0.3), 0.07)  # t18: отказ UI — амбер-вспышка (красный = только смертельное)
	tw.tween_property(btn, "modulate", Color.WHITE, 0.07)

# --- «Игра» (c37 P0): «Загрузить» и «Новая игра» ---

## «Загрузить» = ровно F9: зовём world.do_quickload() (тот же путь load_game+
## apply_zone+страховка позиции — расхождение физически невозможно). Меню
## закрываем до загрузки: тост «Игра загружена» виден, а не спрятан под панелью.
## Повторное нажатие безопасно — сам do_quickload идемпотентен (паттерн F9),
## а при промахе позиции работает фейлсейф входа.
func _on_load_game() -> void:
	var w = get_parent()
	close()
	if w != null and w.has_method("do_quickload"):
		w.do_quickload()

## «Новая игра» в два касания (мышь и Enter/Space по фокусу — одинаковый путь,
## т.к. кнопка одна). Касание №1: надпись становится честным предупреждением,
## таймер 3 с без второго касания отменяет (сигнал по токену — старый таймер
## не имеет права тронуть перезаряженное/закрытое меню). Касание №2: конец
## круга по канону смерти (§4) + удаление сейва + перезагрузка сцены.
func _on_new_game_pressed() -> void:
	if not _ng_armed:
		_ng_armed = true
		_ng_token += 1
		var tok := _ng_token
		btn_new_game.text = "Точно? — прогресс круга сгорит"
		btn_new_game.modulate = Color(1.0, 0.72, 0.3)  # т18-канон: тревога — амбер, красный только смертельный
		var t := get_tree().create_timer(3.0)
		t.timeout.connect(func() -> void:
			if _ng_armed and _ng_token == tok:
				_ng_disarm())
		GameAudio.sfx("ui_deny")
		return
	_ng_disarm()
	GameState.start_fresh_game()  # вечный слой (§0/§4) жив; герой/мир/сейв-состояние — чистый лист
	var dir := DirAccess.open("user://")
	if dir != null:
		dir.remove("save_morkheim.json")  # acceptance: сейв удаляется (не перезаписывается)
	GameAudio.sfx("ui_confirm")
	get_tree().reload_current_scene.call_deferred()  # новый мир: модалка выбора класса (class_id == "")

## Снять вооружённое состояние «Точно?» (текст/цвет/смысл всех висящих таймеров).
func _ng_disarm() -> void:
	_ng_armed = false
	_ng_token += 1
	if btn_new_game != null:
		btn_new_game.text = "Новая игра"
		btn_new_game.modulate = Color.WHITE

# --- занятость мира (по чужим окнам не открываемся) ---

## Диалог / модалка выбора класса у родителя-world (слабая типизация: узел hud
## ищет через get(), без предположений о порядке создания).
func _ui_windows_open() -> bool:
	var p := get_parent()
	if p == null:
		return false
	var h = p.get("hud")
	if h == null or not is_instance_valid(h):
		return false
	if h.has_method("is_dialog_open") and h.is_dialog_open():
		return true
	if h.has_method("is_modal_open") and h.is_modal_open():
		return true
	# Открытые лавка/журнал: Esc принадлежит им. Наш _input опережает их
	# _unhandled-фазы — без этого гейта Esc «воровался» у лавки/журнала:
	# окно под меню не закрывалось, а Esc открывал меню поверх него.
	if Shop.is_open():
		return true
	for c in p.get_children():
		if c is Journal and c.is_open():
			return true
	return false

## Открытию мешает любой чужой владелец ввода: наш lock ставится только поверх
## свободной игры — тогда close()/_exit_tree снимают именно его.
func _busy() -> bool:
	return GameState.input_locked or _ui_windows_open()
