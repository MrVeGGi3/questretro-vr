class_name MapaControle
extends Control
## Os dois controles do Quest vistos de cima: cada botão diz o que faz no jogo e
## acende enquanto está apertado.
##
## Só desenha. Quem lê o OpenXR é o `xr_main`, quem sabe os destinos é a `PagInput`:
## assim o teste acende um botão sem headset.
##
## As posições seguem o modelo do Touch Plus: analógico do lado de fora, Y/B e X/A do
## lado de dentro, grip do lado dos dedos.

const ALTURA := 292.0
const RAIO_FACE := 66.0
const ALT_ROTULO := 36.0

## Peça → [letra, controle, posição a partir do centro da face, rótulo do lado de fora].
## Controle: -1 é o esquerdo, 1 o direito. O x é medido para fora e espelha sozinho.
const PECAS := {
	"esq_trigger": ["", -1, Vector2(-10, -72), true],
	"esq_stick": ["", -1, Vector2(24, -16), true],
	"esq_menu": ["", -1, Vector2(22, 36), true],
	"esq_by": ["Y", -1, Vector2(-32, -20), false],
	"esq_ax": ["X", -1, Vector2(-14, 22), false],
	"esq_grip": ["", -1, Vector2(-46, 80), false],
	"dir_trigger": ["", 1, Vector2(-10, -72), true],
	"dir_stick": ["", 1, Vector2(24, -16), true],
	"dir_by": ["B", 1, Vector2(-32, -20), false],
	"dir_ax": ["A", 1, Vector2(-14, 22), false],
	"dir_grip": ["", 1, Vector2(-46, 80), false],
}

var _estado := {}
var _rotulos := {}   ## peça → Label com o destino


func _init() -> void:
	custom_minimum_size.y = ALTURA
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for peca: String in PECAS:
		var lab := Label.new()
		lab.name = "Mapa_" + peca
		lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lab.clip_text = true
		lab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lab.add_theme_font_size_override("font_size", TemaVR.TXT_DESC)
		add_child(lab)
		_rotulos[peca] = lab
		_vestir(peca)
	resized.connect(_arrumar)


## O que cada peça faz no jogo. Peça sem destino fica sem rótulo.
func rotular(destinos: Dictionary) -> void:
	for peca: String in _rotulos:
		var lab: Label = _rotulos[peca]
		lab.text = destinos.get(peca, "")
		lab.visible = not lab.text.is_empty()
	queue_redraw()


## Estado das mãos: bool por peça, e Vector2 nos analógicos.
func refletir(estado: Dictionary) -> void:
	if estado == _estado:
		return
	var antes := _estado
	_estado = estado.duplicate()
	for peca: String in PECAS:
		if _aceso(peca, antes) != _aceso(peca, _estado):
			_vestir(peca)
	queue_redraw()


func aceso(peca: String) -> bool:
	return _aceso(peca, _estado)


static func _aceso(peca: String, estado: Dictionary) -> bool:
	var v: Variant = estado.get(peca, false)
	if v is Vector2:
		# Folga pequena: analógico solto nunca para exatamente no zero.
		return v.length() > 0.2 or bool(estado.get(peca + "_clique", false))
	return bool(v)


func _vestir(peca: String) -> void:
	var lab: Label = _rotulos[peca]
	var on := aceso(peca)
	lab.add_theme_color_override("font_color", TemaVR.GROUND if on else TemaVR.INK)
	lab.add_theme_stylebox_override("normal", TemaVR.caixa(
			TemaVR.ACCENT if on else TemaVR.SURFACE, TemaVR.RAIO_CHIP,
			TemaVR.ACCENT if on else TemaVR.LINE))


func _centro(lado: int) -> Vector2:
	return Vector2(size.x * (0.25 if lado < 0 else 0.75), 112.0)


func _pos(peca: String) -> Vector2:
	var p: Array = PECAS[peca]
	return _centro(p[1]) + Vector2(p[2].x * p[1], p[2].y)


## Rótulo na altura da peça, para a linha que liga os dois ser reta.
func _arrumar() -> void:
	var folga := RAIO_FACE + 22.0
	var largura := size.x * 0.25 - folga - 6.0
	for peca: String in PECAS:
		var p: Array = PECAS[peca]
		var para_direita: bool = (p[1] > 0) == p[3]
		var lab: Label = _rotulos[peca]
		lab.size = Vector2(largura, ALT_ROTULO)
		lab.position = Vector2(
				_centro(p[1]).x + (folga if para_direita else -folga - largura),
				_pos(peca).y - ALT_ROTULO * 0.5)
	queue_redraw()


func _draw() -> void:
	for peca: String in PECAS:
		var lab: Label = _rotulos[peca]
		if lab.visible:
			var de := _pos(peca)
			var ate := lab.position.x if lab.position.x > de.x else lab.position.x + lab.size.x
			draw_line(de, Vector2(ate, de.y), _cor_borda(peca), 2.0, true)
	for lado: int in [-1, 1]:
		_desenhar_controle(lado, "esq" if lado < 0 else "dir")


func _desenhar_controle(lado: int, mao: String) -> void:
	var c := _centro(lado)

	# Gatilho e grip por baixo do corpo: só a parte que o dedo alcança aparece.
	_bloco(_pos(mao + "_trigger"), Vector2(76, 48), mao + "_trigger")
	_bloco(_pos(mao + "_grip"), Vector2(34, 60), mao + "_grip")

	# Corpo em duas passadas, a de fora maior: o contorno sai sem emenda.
	var ponta := c + Vector2(lado * 10.0, 142.0)
	for passada: Array in [[TemaVR.LINE, 2.0], [TemaVR.RAISED, 0.0]]:
		var extra: float = passada[1]
		draw_line(c, ponta, passada[0], 62.0 + extra * 2.0, true)
		draw_circle(ponta, 31.0 + extra, passada[0], true, -1.0, true)
		draw_circle(c, RAIO_FACE + extra, passada[0], true, -1.0, true)

	# As linhas de dentro da face, por cima do corpo.
	for peca: String in PECAS:
		var p: Array = PECAS[peca]
		if p[1] == lado and _rotulos[peca].visible \
				and not (peca.ends_with("trigger") or peca.ends_with("grip")):
			var de := _pos(peca)
			var para_direita: bool = (p[1] > 0) == p[3]
			draw_line(de, Vector2(c.x + (RAIO_FACE if para_direita else -RAIO_FACE), de.y),
					_cor_borda(peca), 2.0, true)

	var stick := mao + "_stick"
	var ps := _pos(stick)
	_disco(ps, 25.0, stick, TemaVR.GROUND)
	var v: Vector2 = _estado.get(stick, Vector2.ZERO)
	# O y do analógico cresce para cima; o da tela, para baixo.
	var pino := ps + Vector2(v.x, -v.y) * 11.0
	var clique := bool(_estado.get(stick + "_clique", false))
	draw_circle(pino, 14.0, TemaVR.INK if clique else TemaVR.DIM, true, -1.0, true)

	_disco(_pos(mao + "_by"), 17.0, mao + "_by", TemaVR.GROUND)
	_disco(_pos(mao + "_ax"), 17.0, mao + "_ax", TemaVR.GROUND)
	if lado < 0:
		_disco(_pos("esq_menu"), 10.0, "esq_menu", TemaVR.GROUND)


func _cor_borda(peca: String) -> Color:
	return TemaVR.ACCENT if aceso(peca) else TemaVR.DIM


func _disco(p: Vector2, raio: float, peca: String, apagado: Color) -> void:
	var on := aceso(peca)
	draw_circle(p, raio, TemaVR.ACCENT if on else apagado, true, -1.0, true)
	draw_circle(p, raio, _cor_borda(peca), false, 2.0, true)
	var letra: String = PECAS[peca][0]
	if letra.is_empty():
		return
	var fonte := get_theme_default_font()
	var tam := TemaVR.TXT_DESC
	var meio := (fonte.get_ascent(tam) - fonte.get_descent(tam)) * 0.5
	draw_string(fonte, p + Vector2(-raio, meio), letra, HORIZONTAL_ALIGNMENT_CENTER,
			raio * 2.0, tam, TemaVR.GROUND if on else TemaVR.INK)


func _bloco(p: Vector2, tam: Vector2, peca: String) -> void:
	draw_style_box(TemaVR.caixa(TemaVR.ACCENT if aceso(peca) else TemaVR.GROUND, 14,
			_cor_borda(peca)), Rect2(p - tam * 0.5, tam))
