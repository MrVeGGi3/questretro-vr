class_name PagInput
extends PagBase
## Mapa do controle Touch para o joypad libretro, mais o ajuste fino da
## conversão analógico → D-pad.
##
## O mapa muda com o sistema da ROM, e o **nome** de cada destino vem do core:
## o mesmo `JOYPAD_L2` é "Z Trigger" no N64 e não existe no SNES. Por isso a
## coluna da direita sai de `EmuCore.descritores_input()`
## (`SET_INPUT_DESCRIPTORS`) e não de tabela escrita aqui — foi o que já me
## salvou de mostrar "A" onde o core entende "B".
##
## Os **botões** são remapeáveis: tocar numa linha abre a lista de destinos ali
## mesmo, embaixo dela, e tocar num destino fecha. Escolher apontando, e não
## por um modo "aperte um botão", não é preguiça — é o que contorna o problema
## que segurava o remap: com o painel aberto o input do jogo fica congelado, e
## um modo de captura precisaria distinguir "apertei para escolher" de "apertei
## para jogar". Apontar é o que o laser já sabe fazer.
##
## Nada de PopupMenu ou OptionButton aqui: eles abrem em outra janela, e esta
## página vive dentro de um SubViewport colado num quad — a janela apareceria
## fora do painel, ou não apareceria.
##
## Também dá para mudar os ajustes contínuos: a zona morta do D-pad e o guidão
## de nave do N64, que troca o thumbstick pela pose das duas mãos.

## Linhas que **não** são remapeáveis, por sistema: os analógicos não são botões
## para o core. No SNES o esquerdo vira as quatro direções (mostrar o nome de
## uma só diria que as outras três não estão ligadas); no N64 os dois são eixos
## de verdade, cabeados direto em `xr_main._input_n64()` sem passar por chave de
## mapa nenhuma.
##
## O destino do analógico esquerdo do N64 diz **ANALÓGICO**, e não "MANCHE", e a
## troca é o conserto de um relato real: "manche" nomeia o **modo** guidão, e ler
## a palavra do modo numa linha que não responde ao toque — ainda por cima logo
## depois de desligar o modo — se lê como sobra travada. A linha nunca foi
## tocável em sistema nenhum; o que faltava era ela dizer isso.
##
## Chaves de tradução, e não texto pronto: `_linha_fixa` joga o que está aqui
## direto no `Label`, então literal em português apareceria em português também
## com `--language en`.
const EIXOS := {
	"snes": [["INPUT_EIXO_ESQ", "D-PAD"]],
	"megadrive": [["INPUT_EIXO_ESQ", "D-PAD"]],
	"nds": [["INPUT_EIXO_ESQ", "D-PAD"], ["INPUT_EIXO_LASER", "INPUT_DEST_CANETA"]],
	"n64": [["INPUT_EIXO_ESQ", "INPUT_DEST_ANALOGICO"], ["INPUT_EIXO_DIR", "C"]],
}

## Com o guidão ligado, o manche do N64 sai da pose das mãos e o analógico
## esquerdo passa a servir de recentro — então as linhas de eixo do N64 deixam
## de valer e estas as substituem. É aqui, e só aqui, que "MANCHE" aparece: com o
## modo ligado a palavra descreve o que está de fato acontecendo.
const EIXOS_GUIDAO := [
	["INPUT_EIXO_POSE", "INPUT_DEST_MANCHE"],
	["INPUT_EIXO_CLIQUE", "INPUT_DEST_CENTRAR"],
	["INPUT_EIXO_DIR", "C"],
]

## Cor do chip por nome de botão, onde o console tem uma. Casa com o rótulo que
## o core declara, então serve para os dois sistemas.
const CORES := {
	"A": TemaVR.BTN_A, "B": TemaVR.BTN_B, "X": TemaVR.BTN_X, "Y": TemaVR.BTN_Y,
}

## Nomes dos botões do SNES, para a página aberta sem jogo.
const NOMES_SNES := {
	LibretroHost.JOYPAD_B: "B", LibretroHost.JOYPAD_Y: "Y",
	LibretroHost.JOYPAD_SELECT: "Select", LibretroHost.JOYPAD_START: "Start",
	LibretroHost.JOYPAD_UP: "↑", LibretroHost.JOYPAD_DOWN: "↓",
	LibretroHost.JOYPAD_LEFT: "←", LibretroHost.JOYPAD_RIGHT: "→",
	LibretroHost.JOYPAD_A: "A", LibretroHost.JOYPAD_X: "X",
	LibretroHost.JOYPAD_L: "L", LibretroHost.JOYPAD_R: "R",
}

var _emu: EmuCore
var _cfg: ConfigEmu
var _linhas: VBoxContainer
var _mapa: MapaControle
var _botoes_linha := {}   ## origem → Button da linha, para acender junto com o mapa
var _estado := {}         ## último estado das mãos; ver mostrar_controles()
var _secao_dpad: VBoxContainer
var _secao_guidao: VBoxContainer
var _bt_perfil: Button
var _perfil_lab: Label
var _nomes: Dictionary = {}   ## nomes dos ids vindos do core; ver _nomes_do_core()


func _init(cfg: ConfigEmu, emu: EmuCore) -> void:
	super("MENU_INPUT")
	_emu = emu
	_cfg = cfg

	# Primeiro de tudo, e fora do bloco de perfil de propósito: ser canhoto é
	# propriedade da pessoa, não do cartucho, e a chave mora em `app/` justamente
	# para nenhum perfil de jogo sobrescrevê-la.
	conteudo.add_child(WidgetsVR.campo("INPUT_MAO", "INPUT_MAO_DESC",
			WidgetsVR.segmentado(cfg, "app/mao_aponta", ["INPUT_MAO_DIR", "INPUT_MAO_ESQ"])))
	conteudo.add_child(WidgetsVR.divisoria())

	var ajuda := WidgetsVR.mono("INPUT_MAPA_AJUDA")
	ajuda.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	conteudo.add_child(ajuda)
	_mapa = MapaControle.new()
	conteudo.add_child(_mapa)
	conteudo.add_child(WidgetsVR.divisoria())

	_linhas = VBoxContainer.new()
	conteudo.add_child(_linhas)

	# Antes dos ajustes, e não depois: tudo o que vem abaixo pertence ou ao jogo
	# ou ao geral, e quem mexe num slider precisa saber qual dos dois está
	# editando *antes* de mexer.
	conteudo.add_child(_montar_perfil())

	# As duas seções de ajuste são mutuamente exclusivas, e não por economia de
	# espaço: a zona morta do D-pad só alimenta `xr_main._dpad_do_stick()`, que
	# só o SNES usa, e o guidão só existe onde há eixo analógico de verdade.
	# Mostrar as duas sempre ofereceria um ajuste morto em cada sistema.
	_secao_dpad = _montar_dpad(cfg)
	conteudo.add_child(_secao_dpad)

	_secao_guidao = _montar_guidao(cfg)
	conteudo.add_child(_secao_guidao)

	# Ligar o guidão troca a linha do manche na lista acima. Sem isto a página
	# ficaria mentindo até o painel ser reaberto — e o interruptor está a dois
	# dedos da lista que ele contradiz.
	cfg.mudou.connect(func(chave: String, _v: Variant) -> void:
		if chave in ["input/n64_guidao", "app/mao_aponta"]:
			atualizar())

	cfg.perfil_mudou.connect(func(_ativo: bool) -> void: _atualizar_perfil())

	# Depois de montar as seções: atualizar() decide qual delas aparece.
	atualizar()

	rodape.add_child(WidgetsVR.mono("INPUT_AJUDA_MENU"))
	rodape.add_child(espacador())
	var bt := WidgetsVR.botao("COMUM_RESTAURAR")
	bt.pressed.connect(func() -> void: cfg.restaurar("input"))
	rodape.add_child(bt)


## Perfil do cartucho: com ele ligado, tudo o que esta página ajusta vale só
## para o jogo em execução. É o que o Star Fox 64 pede e o Super Mario 64 não —
## a pose das mãos no lugar do manche não faz sentido num jogo de plataforma, e
## até aqui ligar o guidão para um ligava para os dois.
##
## Botão, e não interruptor: apagar um perfil não tem desfazer, então precisa de
## confirmação, e um interruptor que pergunta antes de desligar passa a sessão
## inteira mostrando o estado errado enquanto espera resposta.
func _montar_perfil() -> Control:
	var caixa := VBoxContainer.new()
	caixa.add_child(WidgetsVR.divisoria(TemaVR.LINE))

	_perfil_lab = WidgetsVR.mono("")
	_bt_perfil = WidgetsVR.botao("")
	# Nomeado pelo mesmo motivo dos botões de apagar save: o teste precisa achar
	# este e não outro qualquer com o mesmo texto.
	_bt_perfil.name = "PerfilJogo"
	_bt_perfil.custom_minimum_size.x = 300
	_bt_perfil.pressed.connect(_ao_tocar_perfil)

	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 20)
	linha.custom_minimum_size.y = 88
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 300
	col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	var tit := Label.new()
	tit.text = "INPUT_AJUSTES_DO_JOGO"
	col.add_child(tit)
	col.add_child(_perfil_lab)
	linha.add_child(col)
	_bt_perfil.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	linha.add_child(_bt_perfil)

	caixa.add_child(linha)
	_atualizar_perfil()
	return caixa


## Primeira batida arma, segunda apaga — o mesmo contrato dos saves, pela mesma
## razão: no headset o clique sai de um laser apontado à distância, que erra o
## alvo com mais facilidade que um mouse. Sair da página desarma, porque o
## estado mora no próprio botão.
func _ao_tocar_perfil() -> void:
	if not _cfg.tem_perfil():
		_cfg.criar_perfil()
		return
	if not _bt_perfil.get_meta("armado", false):
		_bt_perfil.set_meta("armado", true)
		_bt_perfil.text = "INPUT_APAGAR_MESMO"
		_bt_perfil.add_theme_color_override("font_color", TemaVR.BTN_A)
		return
	_cfg.apagar_perfil()


func _atualizar_perfil() -> void:
	if _bt_perfil == null:
		return
	_bt_perfil.set_meta("armado", false)
	_bt_perfil.remove_theme_color_override("font_color")

	var sem_rom := _emu == null or _emu.rom_atual.is_empty()
	_bt_perfil.disabled = sem_rom
	if sem_rom:
		_bt_perfil.text = "INPUT_CRIAR_PERFIL"
		_perfil_lab.text = "INPUT_SEM_JOGO"
		return

	if _cfg.tem_perfil():
		_bt_perfil.text = "INPUT_APAGAR_PERFIL"
		_perfil_lab.text = tr("INPUT_PERFIL_ARQUIVO") % _cfg.perfil_id()
	else:
		_bt_perfil.text = "INPUT_CRIAR_PERFIL"
		_perfil_lab.text = "INPUT_SEGUINDO_GERAL"


## Conversão analógico → D-pad, que só o SNES faz. No N64 o stick é eixo de
## verdade e estes três sliders não teriam a quem responder.
func _montar_dpad(cfg: ConfigEmu) -> VBoxContainer:
	var caixa := VBoxContainer.new()
	caixa.add_child(WidgetsVR.divisoria(TemaVR.LINE))

	var titulo := Label.new()
	titulo.text = "INPUT_ZONA_MORTA_DPAD"
	titulo.add_theme_color_override("font_color", TemaVR.DIM)
	caixa.add_child(titulo)

	caixa.add_child(WidgetsVR.campo("INPUT_ENGATAR", "INPUT_ENGATAR_DESC",
			WidgetsVR.slider(cfg, "input/dpad_engaja", 0.2, 0.9, 0.01,
					func(v: float) -> String: return "%.2f" % v)))
	caixa.add_child(WidgetsVR.campo("INPUT_SOLTAR", "INPUT_SOLTAR_DESC",
			WidgetsVR.slider(cfg, "input/dpad_solta", 0.1, 0.8, 0.01,
					func(v: float) -> String: return "%.2f" % v)))
	caixa.add_child(WidgetsVR.campo("INPUT_SETOR_CARDEAL", "INPUT_SETOR_CARDEAL_DESC",
			WidgetsVR.slider(cfg, "input/dpad_meia_cardeal", 45.0, 75.0, 1.0,
					func(v: float) -> String: return "%d°" % roundi(v))))
	return caixa


## Ajustes do guidão de nave. Só faz sentido no N64, então `atualizar()` esconde
## a seção inteira nos outros sistemas.
##
## Ângulo e curso são chute educado: ninguém sabe qual inclinação é confortável
## sem pilotar. Ficam como slider justamente porque a resposta vem do corpo, e
## corrigi-los aqui custa segundos contra os dez minutos de um export.
func _montar_guidao(cfg: ConfigEmu) -> VBoxContainer:
	var caixa := VBoxContainer.new()
	caixa.add_child(WidgetsVR.divisoria(TemaVR.LINE))

	var titulo := Label.new()
	titulo.text = "INPUT_GUIDAO"
	titulo.add_theme_color_override("font_color", TemaVR.DIM)
	caixa.add_child(titulo)

	caixa.add_child(WidgetsVR.campo("INPUT_LIGAR", "INPUT_LIGAR_DESC",
			WidgetsVR.interruptor(cfg, "input/n64_guidao")))
	caixa.add_child(WidgetsVR.campo("INPUT_INCLINACAO_CHEIA", "INPUT_INCLINACAO_CHEIA_DESC",
			WidgetsVR.slider(cfg, "input/guidao_angulo_max", 15.0, 60.0, 1.0,
					func(v: float) -> String: return "%d°" % roundi(v))))
	# O mínimo desce a 4 cm porque 10 cm ainda era lerdo para quem pilotou; o
	# máximo antigo (50 cm) ninguém alcança sem sair da cadeira.
	caixa.add_child(WidgetsVR.campo("INPUT_CURSO_CHEIO", "INPUT_CURSO_CHEIO_DESC",
			WidgetsVR.slider(cfg, "input/guidao_curso", 0.04, 0.30, 0.01,
					func(v: float) -> String: return "%d cm" % roundi(v * 100.0))))
	caixa.add_child(WidgetsVR.campo("INPUT_ZONA_MORTA", "INPUT_ZONA_MORTA_DESC",
			WidgetsVR.slider(cfg, "input/guidao_zona_morta", 0.0, 0.3, 0.01,
					func(v: float) -> String: return "%.2f" % v)))
	# Acima de 1 o começo do movimento rende mais; abaixo, controle fino perto
	# do centro. Os extremos não mudam — o eixo cheio continua alcançável em
	# qualquer curva, então mexer aqui nunca custa manobra.
	caixa.add_child(WidgetsVR.campo("INPUT_CURVA", "INPUT_CURVA_DESC",
			WidgetsVR.slider(cfg, "input/guidao_curva", 0.5, 3.0, 0.1,
					func(v: float) -> String:
						return "linear" if is_equal_approx(v, 1.0) else "%.1f" % v)))
	# O Star Fox 64 já nasce invertido, e a preferência varia de pessoa para
	# pessoa: não é escolha que dê para acertar por padrão.
	caixa.add_child(WidgetsVR.campo("INPUT_INVERTER", "INPUT_INVERTER_DESC",
			WidgetsVR.interruptor(cfg, "input/guidao_inverter_y")))
	caixa.add_child(WidgetsVR.campo("INPUT_MOSTRAR_LEITURA", "INPUT_MOSTRAR_LEITURA_DESC",
			WidgetsVR.interruptor(cfg, "input/guidao_diag")))
	caixa.add_child(WidgetsVR.mono("INPUT_CENTRALIZAR_AJUDA"))
	return caixa


## Remonta a lista para o sistema da ROM em execução. Chamada pelo MenuRaiz ao
## abrir o painel, porque a ROM pode ter trocado desde a última vez.
func atualizar() -> void:
	for filho in _linhas.get_children():
		filho.queue_free()
	# A ROM pode ter trocado, e com ela o core: os nomes dos ids são de outro
	# console agora.
	_nomes = {}
	_botoes_linha = {}

	# A ROM pode ter trocado desde a última abertura do painel, e com ela o
	# perfil — o botão precisa falar do cartucho que está rodando agora.
	_atualizar_perfil()

	var sistema := _sistema()
	var eixos: Array = EIXOS.get(sistema, EIXOS["snes"])
	if sistema == "n64" and _cfg.obter("input/n64_guidao"):
		eixos = EIXOS_GUIDAO

	# `tr()` explícito, e não a chave crua: concatenar depois transformaria
	# "INPUT_DISPOSITIVO · SNES" numa string que o motor não reconhece como chave e
	# desenharia literalmente. É a armadilha do auto-translate — ele traduz o
	# `.text` inteiro, ou nada.
	caminho_lab.text = tr("INPUT_DISPOSITIVO")
	if not sistema.is_empty():
		caminho_lab.text += " · " + NavegadorRoms.nome_sistema(sistema)

	var e_n64 := sistema == "n64"
	_secao_guidao.visible = e_n64
	_secao_dpad.visible = not e_n64

	# Primeiro o que não se remapeia, depois o que se remapeia: as duas metades
	# ficam separadas em vez de intercaladas, para não parecer que uma linha de
	# eixo não respondeu ao toque.
	for entrada in eixos:
		_linhas.add_child(_linha_fixa(entrada[0], entrada[1]))

	for entrada in MapaInput.ORIGENS:
		_linhas.add_child(_linha_botao(sistema, entrada[0], entrada[1]))

	_mapa.rotular(_destinos_do_mapa(sistema))
	# As linhas são novas: quem estava apertado precisa acender de novo.
	for origem: String in _botoes_linha:
		_acender_linha(origem, bool(_estado.get(origem, false)))


## O que as mãos estão fazendo agora. O `xr_main` chama a cada frame com o painel
## aberto; com ele aberto o jogo não recebe input, então dá para apertar à vontade.
func mostrar_controles(estado: Dictionary) -> void:
	_mapa.refletir(estado)
	for origem: String in _botoes_linha:
		var on := bool(estado.get(origem, false))
		if on != bool(_estado.get(origem, false)):
			_acender_linha(origem, on)
	_estado = estado.duplicate()


## A linha acende junto porque o mapa some quando a página rola.
func _acender_linha(origem: String, on: bool) -> void:
	var fundo: StyleBox = StyleBoxEmpty.new()
	if on:
		fundo = TemaVR.caixa(TemaVR.RAISED, TemaVR.RAIO, TemaVR.ACCENT)
		# O texto da linha começa na borda; sem isto o contorno passa por cima dele.
		(fundo as StyleBoxFlat).set_expand_margin(SIDE_LEFT, 14)
		(fundo as StyleBoxFlat).set_expand_margin(SIDE_RIGHT, 14)
	_botoes_linha[origem].add_theme_stylebox_override("normal", fundo)


## Rótulos do mapa: os botões saem do remap, e o resto é o que o `xr_main` faz com
## cada analógico em cada console.
func _destinos_do_mapa(sistema: String) -> Dictionary:
	var fora := {"esq_menu": "START"}
	for entrada in MapaInput.ORIGENS:
		fora[entrada[0]] = _nome_destino(int(_cfg.obter(_chave(sistema, entrada[0]))))

	if sistema == "n64":
		fora["esq_stick"] = "INPUT_DEST_CENTRAR" if _cfg.obter("input/n64_guidao") \
				else "INPUT_DEST_ANALOGICO"
		fora["dir_stick"] = "C"
	else:
		fora["esq_stick"] = "D-PAD"
		fora["dir_stick"] = "INPUT_DEST_TELA"

	if NavegadorRoms.tem_duas_telas(sistema):
		# O gatilho da mão que aponta é a caneta encostando, além do que estiver no mapa.
		var gatilho := "esq_trigger" if int(_cfg.obter("app/mao_aponta")) == 1 else "dir_trigger"
		if int(_cfg.obter(_chave(sistema, gatilho))) == MapaInput.NADA:
			fora[gatilho] = "INPUT_DEST_CANETA"
	return fora


## A chave que esta origem usa de verdade: apontando com a esquerda, os gatilhos do
## DS trocam de papel, e a página tem de mostrar e gravar o mesmo que o jogo lê.
func _chave(sistema: String, origem: String) -> String:
	return MapaInput.chave_da_mao(sistema, origem, int(_cfg.obter("app/mao_aponta")) == 1)


## Sistema da ROM em execução, ou "snes" quando não há ROM: a página precisa
## mostrar *algum* mapa, e é o do sistema que sempre está no APK.
func _sistema() -> String:
	var s := _emu.sistema if _emu != null else ""
	return s if EIXOS.has(s) else "snes"


## Nome de cada id do joypad, como o core declarou. Vazio se o core não declarou
## nada — aí a coluna cai no id cru, que é feio mas honesto.
##
## Guardado por remontagem: cada linha e cada destino do seletor pergunta o nome
## de um id, e sem o cache isso viraria uma varredura dos descritores por chip.
func _nomes_do_core() -> Dictionary:
	if not _nomes.is_empty():
		return _nomes
	var fora := {}
	if _emu == null:
		return fora
	for d: Dictionary in _emu.descritores_input():
		# Porta 0 e device joypad: é o que o nosso mapa cobre.
		if d["port"] == 0 and d["device"] == LibretroHost.DEVICE_JOYPAD:
			var desc: String = d["desc"]
			if not desc.is_empty():
				fora[d["id"]] = desc
	_nomes = fora
	return fora


## Linha de eixo: informação, sem toque. Os analógicos não são botões para o
## core, então não há destino para escolher.
##
## A marca de "não remapeável" não é enfeite. Até ela existir, a única diferença
## entre esta linha e uma tocável era o `hover` do tema — que só aparece para
## quem **já** apontou —, e a leitura óbvia de uma linha que não responde ao
## toque é que ela travou. Dizer a limitação custa uma palavra e evita o relato.
##
## Nomeada para o teste achar esta linha e este chip sem depender do idioma: os
## rótulos traduzem, os nomes de nó não.
func _linha_fixa(origem: String, destino: String) -> Control:
	var caixa := HBoxContainer.new()
	caixa.name = "Eixo_" + origem
	caixa.add_theme_constant_override("separation", 20)
	caixa.custom_minimum_size.y = 66

	var lab := Label.new()
	lab.text = origem
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caixa.add_child(lab)

	var fixa := WidgetsVR.mono("INPUT_EIXO_FIXO")
	fixa.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caixa.add_child(fixa)

	var seta := WidgetsVR.mono("→")
	seta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caixa.add_child(seta)

	var chip := _chip(destino)
	chip.name = "Chip_" + origem
	caixa.add_child(chip)
	return caixa


## Linha remapeável: a linha inteira é o alvo do laser, e não só o chip. Mirar
## um chip de 120 px a dois metros de distância com a mão no ar é bem mais
## difícil do que mirar a faixa inteira.
func _linha_botao(sistema: String, origem: String, rotulo: String) -> Control:
	var caixa := VBoxContainer.new()

	var bt := Button.new()
	# Nomeado para o teste achar esta origem e não outra: os rótulos mudam com o
	# idioma do console, o nome da origem não.
	bt.name = "Origem_" + origem
	_botoes_linha[origem] = bt
	bt.custom_minimum_size.y = 66
	bt.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# Só o estado normal fica invisível: hover e pressed continuam vindo do tema,
	# e são eles que dizem que a linha é tocável antes de alguém tocar.
	bt.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	caixa.add_child(bt)

	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 20)
	linha.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# O conteúdo é enfeite dentro do botão: quem recebe o clique é o botão, e um
	# filho que capturasse o mouse abriria buracos no alvo.
	linha.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bt.add_child(linha)

	var lab := Label.new()
	lab.text = rotulo
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	linha.add_child(lab)

	var seta := WidgetsVR.mono("→")
	seta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	linha.add_child(seta)

	var id := int(_cfg.obter(_chave(sistema, origem)))
	linha.add_child(_chip(_nome_destino(id)))

	var escolhas := VBoxContainer.new()
	escolhas.visible = false
	caixa.add_child(escolhas)

	bt.pressed.connect(func() -> void:
		if escolhas.visible:
			escolhas.visible = false
			return
		_fechar_escolhas()
		for filho in escolhas.get_children():
			filho.queue_free()
		escolhas.add_child(_grade_destinos(sistema, origem))
		escolhas.visible = true
	)
	return caixa


## Fecha qualquer seletor aberto. Dois abertos ao mesmo tempo empurrariam a
## página para baixo duas vezes, e o segundo nasceria fora da tela.
func _fechar_escolhas() -> void:
	for linha in _linhas.get_children():
		if linha is VBoxContainer and linha.get_child_count() > 1:
			linha.get_child(1).visible = false


## Os destinos possíveis, em grade, com o nome que o **core** dá a cada um. A
## lista sai de `SET_INPUT_DESCRIPTORS`: é o core que sabe que `JOYPAD_L2` é o
## "Z Trigger" do N64 e não existe no SNES.
func _grade_destinos(sistema: String, origem: String) -> Control:
	var grade := GridContainer.new()
	grade.columns = 4
	grade.add_theme_constant_override("h_separation", 8)
	grade.add_theme_constant_override("v_separation", 8)

	var ids := _destinos_do_core()
	# "Nada" primeiro: desligar uma origem é uma escolha tão válida quanto
	# trocá-la, e é a única forma de tirar um botão do caminho sem perdê-lo.
	var opcoes: Array = [MapaInput.NADA] + ids
	var atual := int(_cfg.obter(_chave(sistema, origem)))

	for id: int in opcoes:
		var bt := Button.new()
		bt.name = "Destino_%s_%d" % [origem, id]
		bt.text = _nome_destino(id)
		bt.custom_minimum_size = Vector2(0, 52)
		bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bt.toggle_mode = true
		bt.button_pressed = (id == atual)
		bt.focus_mode = Control.FOCUS_NONE
		var escolhido := id
		bt.pressed.connect(func() -> void:
			_cfg.definir(_chave(sistema, origem), escolhido)
			atualizar()
		)
		grade.add_child(bt)
	return grade


## Ids que o core declara para a porta 1, em ordem. Cai na lista de reserva
## quando o core não declarou nada — sem ela a página não ofereceria destino
## nenhum, que é pior que oferecer ids crus.
func _destinos_do_core() -> Array:
	var ids: Array = _nomes_do_core().keys()
	ids.sort()
	return ids if not ids.is_empty() else MapaInput.DESTINOS_RESERVA.duplicate()


## Nome de um destino como o core o chama; o id cru se ele não declarou, e
## a chave de "Nada" para a origem desligada.
func _nome_destino(id: int) -> String:
	if id == MapaInput.NADA:
		return "INPUT_DEST_NADA"
	var nomes := _nomes_do_core()
	if nomes.is_empty() and (_emu == null or _emu.rom_atual.is_empty()):
		# Sem jogo não há core a quem perguntar, e a página mostra o mapa do SNES.
		return NOMES_SNES.get(id, "id %d" % id)
	return nomes.get(id, "id %d" % id)


func _chip(destino: String) -> Control:
	# O core rotula com frase ("A Button (C3)"), não com letra; a cor sai da
	# primeira palavra, que é onde o nome do botão está nos dois sistemas.
	var chave := destino.split(" ")[0].to_upper()
	var c := WidgetsVR.chip(destino, CORES.get(chave, TemaVR.LINE))
	c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return c
