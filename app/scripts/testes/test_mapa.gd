extends Node
## O mapa dos controles com a cena de VR inteira em volta: um rastreador falso faz o
## papel do Touch, o laser do painel toca de verdade, e um emulador falso anota o que o
## jogo recebeu.
##
## O que só este teste pega: a página mostrar uma coisa e o jogo ler outra. O `test_ui`
## confere a página sozinha, e o `xr_main` lê o mapa por outro caminho. Aqui cada troca
## feita com o laser é conferida apertando o botão depois, com o painel fechado.
##
##   xvfb-run -a godot --xr-mode off --path app res://cenas/test_mapa.tscn
##
## Não precisa de core, de ROM nem de headset. Precisa de renderizador só para as
## capturas (`user://mapa_*.png`).

## Igualdade, como no `test_sala`: um SCRIPT ERROR no meio não pode passar por verde.
const CONFERENCIAS := 55

## Os nomes que o mupen64plus_next traz no binário, na ordem dos 16 ids. A combinação é
## deste teste; o que importa aqui é o comprimento, que é o maior dos cinco consoles.
const NOMES_N64 := ["CA Button (C3)", "B Button (C2)", "C Buttons Mode", "START Button",
	"D-Pad Up", "D-Pad Down", "D-Pad Left", "D-Pad Right", "CA Button (C3)", "B Button (C2)",
	"L Shoulder", "R Shoulder", "Z Trigger", "C Buttons Mode", "R Shoulder", "Z Trigger"]
const NOMES_DS := ["B", "Y", "Select", "Start", "Up", "Down", "Left", "Right", "A", "X",
	"L", "R", "Make microphone noise", "Swap screens", "Close lid", "Touch joystick"]

## Entrada do OpenXR de cada peça: [mão, ação, é analógica].
const FISICO := {
	"dir_ax": ["dir", "ax_button", false], "dir_by": ["dir", "by_button", false],
	"esq_ax": ["esq", "ax_button", false], "esq_by": ["esq", "by_button", false],
	"esq_trigger": ["esq", "trigger", true], "dir_trigger": ["dir", "trigger", true],
	"dir_grip": ["dir", "grip", true], "esq_grip": ["esq", "grip", true],
}


## Emulador sem core: diz os nomes que mandarem e guarda o que recebeu.
class EmuFalso extends EmuCore:
	var nomes: Array = []
	var botoes := {}

	func descritores_input() -> Array:
		var fora: Array = []
		for id in nomes.size():
			fora.append({"port": 0, "device": LibretroHost.DEVICE_JOYPAD, "index": 0,
					"id": id, "desc": nomes[id]})
		return fora

	func set_button(_porta: int, id: int, apertado: bool) -> void:
		botoes[id] = apertado

	func limpar_input() -> void:
		botoes.clear()

	## Como a de verdade quando a ROM não abre: o jogo anterior já saiu.
	func trocar_rom(_caminho: String) -> bool:
		sistema = ""
		rom_atual = ""
		nomes = []
		return false

	func apertados() -> Array:
		var fora: Array = []
		for id: int in botoes:
			if botoes[id]:
				fora.append(id)
		fora.sort()
		return fora


var _falhas := 0
var _feitas := 0
var _cena: Node3D
var _emu: EmuFalso
var _cfg: ConfigEmu
var _painel: PainelMenu
var _pag: PagInput
var _maos := {}
var _guardado := {}


func _ready() -> void:
	for mao: Array in [["esq", &"left_hand"], ["dir", &"right_hand"]]:
		var t := XRControllerTracker.new()
		t.name = mao[1]
		XRServer.add_tracker(t)
		_maos[mao[0]] = t

	_cena = (load("res://cenas/vr_main.tscn") as PackedScene).instantiate()
	add_child(_cena)
	await get_tree().process_frame
	# Quem dá o passo é o teste: assim o frame em que o painel fecha é um só.
	_cena.set_process(false)
	_cfg = _cena._cfg
	_painel = _cena._painel
	_pag = _painel.menu._paginas["MENU_INPUT"]
	_emu = EmuFalso.new()
	_emu.set_process(false)
	add_child(_emu)
	_cena._emu = _emu
	_pag._emu = _emu
	_cena._xr_ativo = true
	_painel.conectar_xr(_cena._camera, _cena._ctrl_aponta())

	# O que já estava configurado volta no fim.
	for chave: String in ConfigEmu.PADROES:
		if chave.begins_with("input/") or chave == "app/mao_aponta":
			_guardado[chave] = _cfg.obter(chave)
	_cfg.restaurar("input")
	_cfg.definir("app/mao_aponta", 0)

	await _primeira_abertura_com_jogo()
	await _troca_chega_ao_jogo("nds", NOMES_DS, 0)
	await _troca_chega_ao_jogo("nds", NOMES_DS, 1)
	await _troca_chega_ao_jogo("n64", NOMES_N64, 1)
	await _troca_com_perfil()
	await _opcoes_nao_sobrevivem()
	await _nomes_compridos()
	await _alvos_do_desenho()
	await _roda_sobre_o_mapa()
	await _apertado_ao_fechar()
	await _menu_no_painel_nao_vira_start()
	await _restaurar_atualiza_o_mapa()
	await _apagar_perfil_atualiza_o_mapa()
	await _rom_que_falha()

	for chave: String in _guardado:
		_cfg.definir(chave, _guardado[chave])
	_cfg.salvar()
	for t: XRControllerTracker in _maos.values():
		XRServer.remove_tracker(t)
	if _feitas != CONFERENCIAS:
		print("  FALHA rodaram %d conferências, esperava %d" % [_feitas, CONFERENCIAS])
		_falhas += 1
	print("=== %s ===" % ("TUDO OK" if _falhas == 0 else "%d FALHA(S)" % _falhas))
	get_tree().quit(1 if _falhas > 0 else 0)


# ---------------------------------------------------------------------------
# O caminho de quem acabou de abrir o app
# ---------------------------------------------------------------------------

## Escolher o jogo antes de visitar a página Input pela primeira vez. Tem de vir antes dos
## outros casos: depois que a página é desenhada uma vez, o problema não aparece mais. Os
## nomes chegam com a página ainda sem largura, e um rótulo que cresceu ali não encolhe.
func _primeira_abertura_com_jogo() -> void:
	_painel.abrir()
	await get_tree().create_timer(0.3).timeout
	_por_jogo("n64", NOMES_N64)
	_fechar()
	await get_tree().create_timer(0.3).timeout
	_painel.abrir()
	await get_tree().create_timer(0.3).timeout
	await _clicar_em(_painel.menu._botoes["MENU_INPUT"])
	await get_tree().create_timer(0.2).timeout
	await _salvar("mapa_primeira_abertura")
	var fora := _sobrepostos()
	_conferir(_pag.visible and fora.is_empty(),
			"primeira visita à página com N64: nenhum rótulo cobre o outro%s" % _lista(fora))
	_fechar()


# ---------------------------------------------------------------------------
# Trocar pelo laser e jogar
# ---------------------------------------------------------------------------

## Troca as oito peças, uma a uma, e depois aperta cada uma com o painel fechado.
func _troca_chega_ao_jogo(sistema: String, nomes: Array, mao: int) -> void:
	var onde := "%s, mão %s" % [sistema, "esquerda" if mao == 1 else "direita"]
	_por_jogo(sistema, nomes)
	_cfg.restaurar("input")
	_cfg.definir("app/mao_aponta", mao)
	await _abrir()

	# Um destino diferente para cada peça, e nenhum igual ao de fábrica dela.
	var destino := {}
	var id := 4
	for peca: String in FISICO:
		destino[peca] = id
		id += 1
	for peca: String in FISICO:
		await _tocar_no("Origem_" + peca)
		await _tocar_no("Destino_%s_%d" % [peca, destino[peca]])

	var rotulos: Array[String] = []
	for peca: String in FISICO:
		if _pag._mapa.rotulo(peca) != nomes[destino[peca]]:
			rotulos.append("%s diz %s" % [peca, _pag._mapa.rotulo(peca)])
	_conferir(rotulos.is_empty(), "%s: o mapa mostra as oito trocas%s" % [onde, _lista(rotulos)])

	_fechar()
	var erradas: Array[String] = []
	for peca: String in FISICO:
		_apertar(peca, true)
		_passo()
		if _emu.apertados() != [destino[peca]]:
			erradas.append("%s deu %s, esperava %d" % [peca, _emu.apertados(), destino[peca]])
		_apertar(peca, false)
		_passo()
	_conferir(erradas.is_empty(), "%s: e o jogo recebe o que o mapa mostra%s" % [
			onde, _lista(erradas)])
	_conferir(_emu.apertados().is_empty(), "%s: soltando, nada fica preso" % onde)
	_cfg.restaurar("input")


## Com perfil ligado e a mão esquerda no DS, que são os dois desvios de uma vez.
func _troca_com_perfil() -> void:
	_por_jogo("nds", NOMES_DS)
	_cfg.definir("app/mao_aponta", 1)
	_cfg.usar_perfil("teste_mapa")
	_cfg.criar_perfil()
	await _abrir()
	await _tocar_no("Origem_esq_trigger")
	await _tocar_no("Destino_esq_trigger_9")
	_conferir(int(_cfg.obter("input/mapa_nds_dir_trigger")) == 9,
			"perfil: a esquerda grava na chave que o jogo lê")
	_conferir(int(_cfg._valores["input/mapa_nds_dir_trigger"]) == MapaInput.NADA,
			"perfil: o mapa geral não muda")
	_fechar()
	_apertar("esq_trigger", true)
	_passo()
	_conferir(_emu.apertados() == [9], "perfil: o jogo recebe a troca (%s)" % [_emu.apertados()])
	_apertar("esq_trigger", false)
	_passo()

	_cfg.usar_perfil("teste_mapa_outro")
	await _abrir()
	_conferir(_pag._mapa.rotulo("esq_trigger") == "INPUT_DEST_CANETA",
			"perfil: outro jogo abre com o mapa geral (%s)" % _pag._mapa.rotulo("esq_trigger"))
	_fechar()
	_cfg.usar_perfil("teste_mapa")
	_cfg.apagar_perfil()
	_cfg.usar_perfil("")
	_cfg.definir("app/mao_aponta", 0)


## Nada do que muda o significado do mapa pode deixar as opções do estado anterior
## abertas: o toque seguinte gravaria na chave errada.
func _opcoes_nao_sobrevivem() -> void:
	_por_jogo("nds", NOMES_DS)
	await _abrir()
	await _tocar_no("Origem_esq_trigger")
	_conferir(_aberta() == "esq_trigger", "as opções abrem pelo laser")
	_cfg.definir("app/mao_aponta", 1)
	_conferir(_aberta() == "", "trocar a mão fecha as opções")
	_conferir(_pag._mapa.rotulo("esq_trigger") == "INPUT_DEST_CANETA",
			"e a caneta passa para o gatilho esquerdo")
	_cfg.definir("app/mao_aponta", 0)

	await _tocar_no("Origem_dir_ax")
	_fechar()
	await _abrir()
	_conferir(_aberta() == "", "fechar e reabrir o painel fecha as opções")

	await _tocar_no("Origem_dir_ax")
	_fechar()
	_por_jogo("n64", NOMES_N64)
	await _abrir()
	_conferir(_aberta() == "" and _pag._mapa.rotulo("dir_ax") == NOMES_N64[0],
			"trocar de console refaz o mapa (%s)" % _pag._mapa.rotulo("dir_ax"))

	await _tocar_no("Origem_dir_ax")
	_cfg.definir("input/n64_guidao", true)
	_conferir(_aberta() == "" and _pag._mapa.rotulo("esq_stick") == "INPUT_DEST_CENTRAR",
			"ligar o guidão fecha as opções e muda o analógico")
	_cfg.definir("input/n64_guidao", false)

	await _tocar_no("Origem_dir_ax")
	await _tocar_no("Origem_esq_by")
	_conferir(_aberta() == "esq_by" and _pag._escolhas.get_child_count() == 1,
			"tocar em outro botão troca as opções, sem empilhar")
	await _tocar_no("Origem_esq_by")
	_conferir(_aberta() == "", "e tocar no mesmo fecha")
	_fechar()


# ---------------------------------------------------------------------------
# Desenho e alvos
# ---------------------------------------------------------------------------

## Cada nome em cada rótulo, medido com a fonte dele: `clip_text` corta em silêncio.
func _nomes_compridos() -> void:
	for caso: Array in [["n64", NOMES_N64], ["nds", NOMES_DS]]:
		_por_jogo(caso[0], caso[1])
		await _abrir()
		var cortados: Array[String] = []
		var cobertos: Array[String] = []
		var rot := _pag._mapa._rotulos["dir_ax"] as Button
		var chave := MapaInput.chave(caso[0], "dir_ax")
		for id in caso[1].size():
			_cfg.definir(chave, id)
			_pag.atualizar()
			await get_tree().process_frame
			if not _cabe(rot, caso[1][id]):
				cortados.append(caso[1][id])
			for par in _sobrepostos():
				cobertos.append("%s: %s" % [caso[1][id], par])
		_conferir(cortados.is_empty(), "%s: todo nome cabe no rótulo do mapa%s" % [
				caso[0], _lista(cortados)])
		_conferir(cobertos.is_empty(), "%s: e nenhum rótulo cobre o vizinho%s" % [
				caso[0], _lista(cobertos)])
		_cfg.definir(chave, ConfigEmu.PADROES[chave])
		_pag.atualizar()

		await _tocar_no("Origem_dir_by")
		var grade := _pag._escolhas.get_child(0) as GridContainer
		cortados.clear()
		for bt: Button in grade.get_children():
			if not _cabe(bt, tr(bt.text)):
				cortados.append(bt.text)
		_conferir(cortados.is_empty(), "%s: e na grade de opções%s" % [caso[0], _lista(cortados)])
		var rolagem := _rolagem()
		_conferir(grade.get_global_rect().end.y <= rolagem.get_global_rect().end.y
				and grade.get_global_rect().end.x <= rolagem.get_global_rect().end.x,
				"%s: a grade cabe sem rolar" % caso[0])
		await _salvar("mapa_" + caso[0])
		_fechar()


func _cabe(bt: Button, texto: String) -> bool:
	var sb := bt.get_theme_stylebox("normal")
	var largura := bt.size.x - sb.get_minimum_size().x
	var fonte := bt.get_theme_font("font")
	var tam := bt.get_theme_font_size("font_size")
	for palavra in texto.split(" "):
		if fonte.get_string_size(palavra, HORIZONTAL_ALIGNMENT_LEFT, -1, tam).x > largura:
			return false
	return fonte.get_multiline_string_size(texto, HORIZONTAL_ALIGNMENT_CENTER, largura, tam).y \
			<= (MapaControle.ALT_ROTULO if bt.name.begins_with("Origem_") else bt.size.y)


func _sobrepostos() -> Array[String]:
	var fora: Array[String] = []
	var rotulos: Dictionary = _pag._mapa._rotulos
	var pecas := rotulos.keys()
	for i in pecas.size():
		for j in range(i + 1, pecas.size()):
			if rotulos[pecas[i]].get_rect().intersects(rotulos[pecas[j]].get_rect()):
				fora.append("%s sobre %s" % [pecas[i], pecas[j]])
	return fora


## Varre o mapa de 4 em 4 px com cliques de verdade. Cada ponto dá no máximo uma peça, a
## peça é a que está desenhada ali, e o desenho inteiro do disco responde.
func _alvos_do_desenho() -> void:
	_por_jogo("snes", [])
	await _abrir()
	var mapa := _pag._mapa
	mapa.tocado.disconnect(_pag._ao_tocar_peca)
	var tocadas: Array[String] = []
	var anotar := func(peca: String) -> void: tocadas.append(peca)
	mapa.tocado.connect(anotar)

	var duplas := 0
	var trocadas: Array[String] = []
	var mudos := {}
	var y := 2.0
	while y < mapa.size.y:
		var x := 2.0
		while x < mapa.size.x:
			var p := Vector2(x, y)
			tocadas.clear()
			_clicar(mapa.global_position + p)
			if tocadas.size() > 1:
				duplas += 1
			var esperada := _desenhada_em(mapa, p)
			var deu := tocadas[0] if tocadas.size() > 0 else ""
			if not esperada.is_empty() and deu != esperada:
				if deu.is_empty():
					mudos[esperada] = mudos.get(esperada, 0) + 1
				else:
					trocadas.append("%s em %s deu %s" % [esperada, p, deu])
			x += 4.0
		y += 4.0
	_conferir(duplas == 0, "nenhum ponto do mapa toca em duas peças")
	_conferir(trocadas.is_empty(), "nenhum ponto abre a peça vizinha%s" % _lista(trocadas))
	for tipo: String in ["ax", "by", "trigger", "grip"]:
		var n: int = mudos.get("esq_" + tipo, 0) + mudos.get("dir_" + tipo, 0)
		_conferir(n == 0, "o desenho de %s responde inteiro (%d pontos mudos)" % [tipo, n])

	# O vão entre dois nomes vizinhos não é de ninguém, e um pixel para dentro já é.
	var a: Rect2 = mapa._rotulos["dir_by"].get_rect()
	var b: Rect2 = mapa._rotulos["dir_ax"].get_rect()
	var meio := a.get_center().x
	for caso: Array in [[a.end.y - 1.0, "dir_by"], [(a.end.y + b.position.y) * 0.5, ""],
			[b.position.y + 1.0, "dir_ax"]]:
		tocadas.clear()
		_clicar(mapa.global_position + Vector2(meio, caso[0]))
		_conferir(tocadas == ([] if caso[1] == "" else [caso[1]]),
				"na divisa entre B e A, y=%.0f dá %s" % [caso[0], str(tocadas)])

	mapa.tocado.disconnect(anotar)
	mapa.tocado.connect(_pag._ao_tocar_peca)
	_fechar()


## O que o `_draw` pinta neste ponto, sem a borda: disco, ou a parte do gatilho e do grip
## que não fica embaixo do corpo.
func _desenhada_em(mapa: MapaControle, p: Vector2) -> String:
	for peca: String in FISICO:
		var c := mapa._pos(peca)
		if peca.ends_with("ax") or peca.ends_with("by"):
			if c.distance_to(p) < 18.0:
				return peca
			continue
		var tam := Vector2(84, 52) if peca.ends_with("trigger") else Vector2(36, 66)
		if not Rect2(c - tam * 0.5, tam).grow(-3.0).has_point(p):
			continue
		var lado := -1 if peca.begins_with("esq") else 1
		var topo := mapa._centro(lado)
		var perto := Geometry2D.get_closest_point_to_segment(p, topo,
				topo + Vector2(lado * 11.0, 156.0))
		if topo.distance_to(p) > MapaControle.RAIO_FACE + 2.0 and perto.distance_to(p) > 36.0:
			return peca
	return ""


## A roda vem na posição do laser, e o mapa ocupa o meio da página: se ele a engolisse,
## a página pararia de rolar justo onde a pessoa aponta.
func _roda_sobre_o_mapa() -> void:
	_por_jogo("n64", NOMES_N64)
	await _abrir()
	var mapa := _pag._mapa
	for caso: Array in [["o desenho", mapa._pos("dir_ax")], ["um nome", mapa._rotulos["dir_ax"].get_rect().get_center()],
			["um nome fixo", mapa._rotulos["esq_stick"].get_rect().get_center()]]:
		var rolagem := _rolagem()
		rolagem.scroll_vertical = 0
		await get_tree().process_frame
		var pos: Vector2 = mapa.global_position + caso[1]
		for ap: bool in [true, false]:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_WHEEL_DOWN
			ev.pressed = ap
			ev.position = pos
			ev.global_position = pos
			_painel.entrada_desktop(ev)
		await get_tree().process_frame
		_conferir(rolagem.scroll_vertical > 0 and _aberta() == "",
				"a roda sobre %s rola a página e não abre nada" % caso[0])
		rolagem.scroll_vertical = 0
	_fechar()


# ---------------------------------------------------------------------------
# Fechar o painel com a mão ocupada
# ---------------------------------------------------------------------------

func _apertado_ao_fechar() -> void:
	_por_jogo("snes", [])
	await _abrir()
	_apertar("dir_ax", true)
	_passo()
	_conferir(_pag._mapa.aceso("dir_ax") and not _pag._mapa.aceso("esq_ax"),
			"o mapa acende o botão lido do controle")
	_conferir(_emu.apertados().is_empty(), "e o jogo não recebe nada com o painel aberto")
	_fechar()
	_passo()
	_apertar("dir_ax", false)
	_passo()
	_conferir(_emu.apertados().is_empty(), "botão segurado ao fechar não fica preso no jogo")
	await _abrir()
	_passo()
	_conferir(not _pag._mapa.aceso("dir_ax"), "e o mapa reabre apagado")
	_fechar()

	# Gatilho apertado num botão do mapa quando o painel fecha: ao reabrir, com o laser
	# ainda ali, soltar não pode contar como clique.
	await _abrir()
	await _mirar("Origem_dir_ax")
	_apertar("dir_trigger", true)
	await get_tree().process_frame
	await get_tree().process_frame
	_fechar()
	_apertar("dir_trigger", false)
	await get_tree().process_frame
	await _abrir()
	await _mirar("Origem_dir_ax")
	_conferir(_aberta() == "", "gatilho segurado ao fechar não clica ao reabrir")
	_fechar()


## O mapa pede "aperte um botão para ver", e o botão de menu está nele. O toque curto
## vale como Start, mas com o painel aberto o jogo não recebe nada, nem depois.
func _menu_no_painel_nao_vira_start() -> void:
	_por_jogo("snes", [])
	await _abrir()
	_maos["esq"].set_input("menu_button", true)
	_passo()
	_conferir(_pag._mapa.aceso("esq_menu"), "o botão de menu acende no mapa")
	_maos["esq"].set_input("menu_button", false)
	for i in 30:
		_passo()
	# Fecha como a pessoa fecha, segurando o botão. Qualquer frame com Start conta.
	_maos["esq"].set_input("menu_button", true)
	var com_start := 0
	for i in 60:
		_passo()
		if LibretroHost.JOYPAD_START in _emu.apertados():
			com_start += 1
	_maos["esq"].set_input("menu_button", false)
	_passo()
	_conferir(not _painel.esta_aberto(), "segurar o botão de menu fecha o painel")
	_conferir(com_start == 0, "e testá-lo antes não aperta Start no jogo (%d frames)" % com_start)


# ---------------------------------------------------------------------------
# O mapa depois de mudar tudo de uma vez
# ---------------------------------------------------------------------------

func _restaurar_atualiza_o_mapa() -> void:
	_por_jogo("snes", [])
	_cfg.restaurar("input")
	await _abrir()
	await _tocar_no("Origem_dir_ax")
	await _tocar_no("Destino_dir_ax_%d" % LibretroHost.JOYPAD_SELECT)
	await _tocar_no("Origem_dir_ax")
	await _clicar_em(_botao_com_texto(_pag.rodape, "COMUM_RESTAURAR"))
	_conferir(int(_cfg.obter("input/mapa_snes_dir_ax")) == LibretroHost.JOYPAD_A,
			"restaurar devolve o botão de fábrica")
	_conferir(_pag._mapa.rotulo("dir_ax") == "A",
			"e o mapa mostra o botão restaurado (diz %s)" % _pag._mapa.rotulo("dir_ax"))
	_conferir(_marcado("dir_ax") in ["", "A"],
			"e as opções abertas não marcam o antigo (marcam %s)" % _marcado("dir_ax"))
	_fechar()


func _apagar_perfil_atualiza_o_mapa() -> void:
	_por_jogo("snes", [])
	_cfg.usar_perfil("teste_mapa")
	_cfg.criar_perfil()
	await _abrir()
	await _tocar_no("Origem_dir_ax")
	await _tocar_no("Destino_dir_ax_%d" % LibretroHost.JOYPAD_SELECT)
	_cfg.apagar_perfil()
	await get_tree().process_frame
	_conferir(int(_cfg.obter("input/mapa_snes_dir_ax")) == LibretroHost.JOYPAD_A
			and _pag._mapa.rotulo("dir_ax") == "A",
			"apagar o perfil devolve o mapa geral à página (diz %s)" % _pag._mapa.rotulo("dir_ax"))
	_fechar()
	_cfg.usar_perfil("")


## O painel continua aberto quando a ROM não abre, e a página não pode seguir mostrando
## o console que saiu: tocar ali gravaria no mapa de outro.
func _rom_que_falha() -> void:
	_por_jogo("n64", NOMES_N64)
	await _abrir()
	_cena._trocar_rom("user://nao_abre.z64")
	_conferir(_pag._mapa.rotulo("dir_ax") == "A",
			"ROM que não abre tira o console antigo do mapa (diz %s)" % _pag._mapa.rotulo("dir_ax"))
	_fechar()


# ---------------------------------------------------------------------------
# Ferramentas
# ---------------------------------------------------------------------------

func _por_jogo(sistema: String, nomes: Array) -> void:
	_emu.sistema = sistema
	_emu.nomes = nomes
	_emu.rom_atual = "" if nomes.is_empty() else "user://jogo_falso"
	_cena._duas_telas = false


func _abrir() -> void:
	_painel.abrir()
	_painel.menu.mostrar("MENU_INPUT")
	_rolagem().scroll_vertical = 0
	_passo()
	# O painel abre crescendo, e o laser só acerta a caixa depois de ela ter tamanho.
	await get_tree().create_timer(PainelMenu.ABERTURA + 0.1).timeout
	await get_tree().physics_frame
	await get_tree().physics_frame


func _fechar() -> void:
	_painel.fechar()


func _passo() -> void:
	_cena._ler_input_vr(1.0 / 72.0)


func _apertar(peca: String, on: bool) -> void:
	var f: Array = FISICO[peca]
	_maos[f[0]].set_input(f[1], (1.0 if on else 0.0) if f[2] else on)


func _aberta() -> String:
	return _pag._origem_aberta


## Aponta o controle da mão escolhida para o centro do botão e espera o laser chegar.
func _mirar(nome: String) -> bool:
	var bt := _pag.find_child(nome, true, false) as Control
	if bt == null:
		_conferir(false, "achei %s na página" % nome)
		return false
	return await _mirar_em(bt)


func _mirar_em(alvo: Control) -> bool:
	var pixel := alvo.get_global_rect().get_center()
	var quad: Vector2 = (_painel._tela.mesh as QuadMesh).size
	var local := Vector3((pixel.x / TemaVR.PAINEL.x - 0.5) * quad.x,
			(0.5 - pixel.y / TemaVR.PAINEL.y) * quad.y, 0.0)
	var mao: XRController3D = _cena._ctrl_aponta()
	mao.global_position = _painel.global_position + _painel.global_transform.basis.z * 1.0
	mao.look_at(_painel._tela.to_global(local))
	await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame
	return true


func _tocar_no(nome: String) -> void:
	if await _mirar(nome):
		await _gatilho_da_mao()


func _clicar_em(alvo: Control) -> void:
	await _mirar_em(alvo)
	await _gatilho_da_mao()


func _gatilho_da_mao() -> void:
	var peca := "esq_trigger" if int(_cfg.obter("app/mao_aponta")) == 1 else "dir_trigger"
	for on: bool in [true, false]:
		_apertar(peca, on)
		await get_tree().process_frame
		await get_tree().process_frame


func _clicar(pos: Vector2) -> void:
	var mover := InputEventMouseMotion.new()
	mover.position = pos
	mover.global_position = pos
	_painel.entrada_desktop(mover)
	for ap: bool in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = ap
		ev.position = pos
		ev.global_position = pos
		_painel.entrada_desktop(ev)


func _marcado(peca: String) -> String:
	for bt in _pag.find_children("Destino_%s_*" % peca, "Button", true, false):
		if (bt as Button).button_pressed:
			return (bt as Button).text
	return ""


func _botao_com_texto(raiz: Node, texto: String) -> Button:
	for bt in raiz.find_children("*", "Button", true, false):
		if (bt as Button).text == texto:
			return bt
	return null


func _rolagem() -> ScrollContainer:
	return _pag.find_children("*", "ScrollContainer", true, false)[0]


func _salvar(nome: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	_painel._viewport.get_texture().get_image().save_png("user://%s.png" % nome)
	print("SALVO user://%s.png" % nome)


func _lista(itens: Array) -> String:
	return "" if itens.is_empty() else ": " + ", ".join(itens.slice(0, 6))


func _conferir(condicao: bool, descricao: String) -> void:
	_feitas += 1
	print("  ok   " if condicao else "  FALHA ", descricao)
	if not condicao:
		_falhas += 1
