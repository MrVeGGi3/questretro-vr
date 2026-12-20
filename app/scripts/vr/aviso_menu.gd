class_name AvisoMenu
extends Node3D
## Mostra que o botão de menu é de **segurar**: uma barra que enche enquanto ele
## está apertado.
##
## Sem isto um toque curto não dava sinal nenhum, e o botão parecia quebrado —
## foi o que aconteceu num teste no Quest com quem já conhecia o gesto.
##
## Fica preso à câmera, e não à tela do jogo: o painel pode ser chamado olhando
## para qualquer lado.

## Só aparece depois disto, para o Start do jogo (toque curto) não piscar a barra.
const ATRASO := 0.15
## Quanto a dica do toque curto fica na tela.
const DICA_SEGUNDOS := 2.5

const POSICAO := Vector3(0, -0.22, -1.2)
const LARGURA := 0.32
const ALTURA := 0.014

var _texto: Label3D
var _trilho: MeshInstance3D
var _barra: MeshInstance3D
var _resta := 0.0


func _init() -> void:
	position = POSICAO
	visible = false

	_texto = Label3D.new()
	_texto.pixel_size = 0.0011
	_texto.outline_size = 12
	_texto.position.y = 0.045
	_texto.no_depth_test = true
	_texto.render_priority = 22
	_texto.outline_render_priority = 21
	add_child(_texto)

	_trilho = _faixa(TemaVR.RAISED, 20)
	_barra = _faixa(TemaVR.ACCENT, 21)


## `progresso` de 0 a 1; `aberto` diz se segurar vai fechar o painel.
func segurando(progresso: float, aberto: bool) -> void:
	var p := clampf(progresso, 0.0, 1.0)
	_resta = 0.0
	_texto.text = tr("XR_SEGURE_FECHAR" if aberto else "XR_SEGURE_ABRIR")
	_trilho.visible = true
	_barra.visible = p > 0.0
	_barra.scale.x = maxf(p, 0.001)
	# Cresce da esquerda: o quad escala pelo centro.
	_barra.position.x = -LARGURA * 0.5 * (1.0 - p)
	visible = true


## Toque curto sem jogo: não há Start para mandar, então vale explicar o gesto.
func dica() -> void:
	_texto.text = tr("XR_SEGURE_DICA")
	_trilho.visible = false
	_barra.visible = false
	_resta = DICA_SEGUNDOS
	visible = true


func esconder() -> void:
	_resta = 0.0
	visible = false


func _process(delta: float) -> void:
	if _resta > 0.0:
		_resta -= delta
		if _resta <= 0.0:
			esconder()


func _faixa(cor: Color, prioridade: int) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = cor
	# Transparente só para respeitar a prioridade e sair por cima do painel.
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = prioridade
	var quad := QuadMesh.new()
	quad.size = Vector2(LARGURA, ALTURA)
	quad.material = mat
	var no := MeshInstance3D.new()
	no.mesh = quad
	add_child(no)
	return no
