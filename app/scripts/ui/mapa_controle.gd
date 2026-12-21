class_name MapaControle
extends Control
## Os dois controles do Quest vistos de cima: cada botão diz o que faz no jogo, acende
## enquanto está apertado e, tocado com o laser, pede para trocar de função.
##
## Só desenha e avisa. Quem lê o OpenXR é o `xr_main`, quem sabe os destinos é a
## `PagInput`: assim o teste acende e toca um botão sem headset.
##
## As posições seguem o modelo do Touch Plus: analógico do lado de fora, Y/B e X/A do
## lado de dentro, grip do lado dos dedos.

## A pessoa tocou numa peça que dá para trocar.
signal tocado(peca: String)

const ALTURA := 312.0
const CENTRO_Y := 118.0
const RAIO_FACE := 74.0
## Alvo do laser: perto do piso de 64 px do `TemaVR`, com 8 px entre um e outro.
const ALT_ROTULO := 58.0

## Peça → [letra, controle, posição a partir do centro da face, rótulo do lado de fora,
## altura do rótulo]. Controle: -1 é o esquerdo, 1 o direito. O x é medido para fora e
## espelha sozinho.
const PECAS := {
	"esq_trigger": ["", -1, Vector2(-10, -80), true, 34.0],
	"esq_stick": ["", -1, Vector2(27, -18), true, 100.0],
	"esq_menu": ["", -1, Vector2(25, 41), true, 166.0],
	"esq_by": ["Y", -1, Vector2(-36, -23), false, 82.0],
	"esq_ax": ["X", -1, Vector2(-15, 25), false, 148.0],
	"esq_grip": ["", -1, Vector2(-51, 94), false, 214.0],
	"dir_trigger": ["", 1, Vector2(-10, -80), true, 34.0],
	"dir_stick": ["", 1, Vector2(27, -18), true, 100.0],
	"dir_by": ["B", 1, Vector2(-36, -23), false, 82.0],
	"dir_ax": ["A", 1, Vector2(-15, 25), false, 148.0],
	"dir_grip": ["", 1, Vector2(-51, 94), false, 214.0],
}

## Peças que o jogador troca. As outras ficam sem moldura, para não parecerem um botão
## que travou.
const FIXAS := ["esq_stick", "dir_stick", "esq_menu"]

## Tamanho desenhado do gatilho e do grip, que também é o alvo deles.
const TAM_GATILHO := Vector2(84, 52)
const TAM_GRIP := Vector2(36, 66)

## Quanto o analógico esquerdo precisa andar para acender. Onde ele vira D-pad, é o
## mesmo limiar do jogo: acender antes ensinaria a zona morta errada.
var limiar_esq := 0.2:
	set(v):
		limiar_esq = v
		_vestir("esq_stick")
		queue_redraw()

var _estado := {}
var _rotulos := {}   ## peça → Button (trocável) ou Label (fixa) com o destino
var _escolhida := ""


func _init() -> void:
	custom_minimum_size.y = ALTURA
	mouse_filter = Control.MOUSE_FILTER_PASS
	for peca: String in PECAS:
		var rot: Control
		if peca in FIXAS:
			var lab := Label.new()
			lab.name = "Fixa_" + peca
			lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			rot = lab
		else:
			var bt := Button.new()
			bt.name = "Origem_" + peca
			bt.focus_mode = Control.FOCUS_NONE
			bt.pressed.connect(func() -> void: tocado.emit(peca))
			rot = bt
		# Dois andares em vez de cortar: no N64 os nomes são "CA Button (C3)".
		rot.set("autowrap_mode", TextServer.AUTOWRAP_WORD_SMART)
		rot.set("clip_text", true)
		rot.set("text_overrun_behavior", TextServer.OVERRUN_TRIM_ELLIPSIS)
		rot.add_theme_font_size_override("font_size", TemaVR.TXT_DESC)
		add_child(rot)
		_rotulos[peca] = rot
		# O mínimo de um texto que quebra depende da largura e só é refeito depois. Sem
		# isto, um nome recebido com a página ainda sem largura deixava o rótulo alto
		# para sempre, por cima do vizinho.
		rot.minimum_size_changed.connect(func() -> void: _arrumar.call_deferred())
		_vestir(peca)
	resized.connect(_arrumar)


## O que cada peça faz no jogo.
func rotular(destinos: Dictionary) -> void:
	for peca: String in _rotulos:
		_rotulos[peca].set("text", destinos.get(peca, ""))
	_arrumar()


func rotulo(peca: String) -> String:
	return _rotulos[peca].get("text")


## Marca a peça cuja função está sendo escolhida; "" desmarca.
func escolher(peca: String) -> void:
	var antes := _escolhida
	_escolhida = peca
	for p: String in [antes, peca]:
		if not p.is_empty():
			_vestir(p)
	queue_redraw()


## Estado das mãos: bool por peça, e Vector2 nos analógicos.
func refletir(estado: Dictionary) -> void:
	var novo := estado.duplicate()
	for stick: String in ["esq_stick", "dir_stick"]:
		if novo.has(stick):
			# O analógico treme parado; sem arredondar, o mapa se redesenharia a cada frame.
			novo[stick] = (novo[stick] as Vector2).snappedf(0.02)
	if novo == _estado:
		return
	var antes := _estado
	_estado = novo
	for peca: String in PECAS:
		if _aceso(peca, antes) != _aceso(peca, _estado):
			_vestir(peca)
	queue_redraw()


func aceso(peca: String) -> bool:
	return _aceso(peca, _estado)


func _aceso(peca: String, estado: Dictionary) -> bool:
	var v: Variant = estado.get(peca, false)
	if v is Vector2:
		# Nunca zero: analógico solto não para exatamente no centro.
		var limiar := limiar_esq if peca == "esq_stick" else 0.2
		return v.length() >= limiar or bool(estado.get(peca + "_clique", false))
	return bool(v)


## O desenho do botão também é alvo, e não só o nome ao lado.
func _gui_input(evento: InputEvent) -> void:
	var clique := evento as InputEventMouseButton
	if clique == null or not clique.pressed or clique.button_index != MOUSE_BUTTON_LEFT:
		return
	for peca: String in PECAS:
		if not peca in FIXAS and _pega(peca, clique.position):
			accept_event()
			tocado.emit(peca)
			return


func _pega(peca: String, p: Vector2) -> bool:
	var tam := Vector2.ZERO
	if peca.ends_with("trigger"):
		tam = TAM_GATILHO
	elif peca.ends_with("grip"):
		tam = TAM_GRIP
	else:
		return _pos(peca).distance_to(p) < 24.0
	return Rect2(_pos(peca) - tam * 0.5, tam).has_point(p)


func _vestir(peca: String) -> void:
	var rot: Control = _rotulos[peca]
	var on := aceso(peca)
	if peca in FIXAS:
		rot.add_theme_color_override("font_color", TemaVR.GROUND if on else TemaVR.DIM)
		rot.add_theme_stylebox_override("normal", TemaVR.caixa(
				TemaVR.ACCENT, TemaVR.RAIO_CHIP) if on else TemaVR.vazio())
		return
	var borda := TemaVR.INK if peca == _escolhida else (TemaVR.ACCENT if on else TemaVR.LINE)
	for modo: String in ["normal", "hover", "pressed"]:
		var fundo := TemaVR.ACCENT if on or modo == "pressed" else TemaVR.RAISED
		var contorno := TemaVR.ACCENT if modo == "hover" and peca != _escolhida else borda
		var sb := TemaVR.caixa(fundo, TemaVR.RAIO_CHIP, contorno)
		sb.content_margin_left = 6
		sb.content_margin_right = 6
		rot.add_theme_stylebox_override(modo, sb)
	for cor: String in ["font_color", "font_hover_color"]:
		rot.add_theme_color_override(cor, TemaVR.GROUND if on else TemaVR.INK)


func _centro(lado: int) -> Vector2:
	return Vector2(size.x * (0.25 if lado < 0 else 0.75), CENTRO_Y)


func _pos(peca: String) -> Vector2:
	var p: Array = PECAS[peca]
	return _centro(p[1]) + Vector2(p[2].x * p[1], p[2].y)


func _para_direita(peca: String) -> bool:
	return (PECAS[peca][1] > 0) == PECAS[peca][3]


func _arrumar() -> void:
	var folga := RAIO_FACE + 18.0
	var largura := size.x * 0.25 - folga - 5.0
	if largura <= 0.0:
		return
	for peca: String in PECAS:
		var rot: Control = _rotulos[peca]
		_ajustar_letra(rot, largura)
		rot.size = Vector2(largura, ALT_ROTULO)
		rot.position = Vector2(
				_centro(PECAS[peca][1]).x + (folga if _para_direita(peca) else -folga - largura),
				PECAS[peca][4] - ALT_ROTULO * 0.5)
	queue_redraw()


## Diminui a letra só do nome que não cabe ("Make microphone noise", no DS).
func _ajustar_letra(rot: Control, largura: float) -> void:
	var fonte := rot.get_theme_font("font")
	var util := largura - 12.0
	var texto := tr(rot.get("text"))
	var tam := TemaVR.TXT_DESC
	while tam > 13 and fonte.get_multiline_string_size(texto, HORIZONTAL_ALIGNMENT_CENTER,
			util, tam).y > ALT_ROTULO - 6.0:
		tam -= 1
	if rot.get_theme_font_size("font_size") != tam:
		rot.add_theme_font_size_override("font_size", tam)


func _draw() -> void:
	# Gatilho e grip por baixo do corpo: só a parte que o dedo alcança aparece.
	for mao: String in ["esq", "dir"]:
		_ligar(mao + "_trigger")
		_ligar(mao + "_grip")
		_bloco(_pos(mao + "_trigger"), TAM_GATILHO, mao + "_trigger")
		_bloco(_pos(mao + "_grip"), TAM_GRIP, mao + "_grip")
	_desenhar_corpo(-1)
	_desenhar_corpo(1)

	for peca: String in PECAS:
		if not (peca.ends_with("trigger") or peca.ends_with("grip")):
			_ligar(peca)
	for mao: String in ["esq", "dir"]:
		_desenhar_stick(mao + "_stick")
		_disco(_pos(mao + "_by"), 19.0, mao + "_by")
		_disco(_pos(mao + "_ax"), 19.0, mao + "_ax")
	_disco(_pos("esq_menu"), 11.0, "esq_menu")


## Linha da peça até a borda do rótulo dela.
func _ligar(peca: String) -> void:
	var rot: Control = _rotulos[peca]
	var x := rot.position.x if _para_direita(peca) else rot.position.x + rot.size.x
	draw_line(_pos(peca), Vector2(x, PECAS[peca][4]), _cor_borda(peca), 2.0, true)


## Duas passadas, a de fora maior: o contorno sai sem emenda.
func _desenhar_corpo(lado: int) -> void:
	var c := _centro(lado)
	var ponta := c + Vector2(lado * 11.0, 156.0)
	for passada: Array in [[TemaVR.LINE, 2.0], [TemaVR.RAISED, 0.0]]:
		var extra: float = passada[1]
		draw_line(c, ponta, passada[0], 68.0 + extra * 2.0, true)
		draw_circle(ponta, 34.0 + extra, passada[0], true, -1.0, true)
		draw_circle(c, RAIO_FACE + extra, passada[0], true, -1.0, true)


func _desenhar_stick(peca: String) -> void:
	var p := _pos(peca)
	_disco(p, 28.0, peca)
	var v: Vector2 = _estado.get(peca, Vector2.ZERO)
	var clique := bool(_estado.get(peca + "_clique", false))
	# O y do analógico cresce para cima; o da tela, para baixo.
	draw_circle(p + Vector2(v.x, -v.y) * 12.0, 15.0, TemaVR.INK if clique else TemaVR.DIM,
			true, -1.0, true)


func _cor_borda(peca: String) -> Color:
	if peca == _escolhida:
		return TemaVR.INK
	return TemaVR.ACCENT if aceso(peca) else TemaVR.DIM


func _disco(p: Vector2, raio: float, peca: String) -> void:
	var on := aceso(peca)
	draw_circle(p, raio, TemaVR.ACCENT if on else TemaVR.GROUND, true, -1.0, true)
	draw_circle(p, raio, _cor_borda(peca), false, 2.0, true)
	var letra: String = PECAS[peca][0]
	if letra.is_empty():
		return
	var fonte := get_theme_default_font()
	var tam := TemaVR.TXT_MONO
	var meio := (fonte.get_ascent(tam) - fonte.get_descent(tam)) * 0.5
	draw_string(fonte, p + Vector2(-raio, meio), letra, HORIZONTAL_ALIGNMENT_CENTER,
			raio * 2.0, tam, TemaVR.GROUND if on else TemaVR.INK)


func _bloco(p: Vector2, tam: Vector2, peca: String) -> void:
	draw_style_box(TemaVR.caixa(TemaVR.ACCENT if aceso(peca) else TemaVR.GROUND, 14,
			_cor_borda(peca)), Rect2(p - tam * 0.5, tam))
