class_name PagInput
extends PagBase
## Mapa do controle Touch para o joypad libretro, mais o ajuste fino da
## conversão analógico → D-pad.
##
## O mapa muda com o sistema da ROM, e o **nome** de cada destino vem do core:
## o mesmo `JOYPAD_L2` é "Z Trigger" no N64 e não existe no SNES. Por isso o
## rótulo de cada botão sai de `EmuCore.descritores_input()`
## (`SET_INPUT_DESCRIPTORS`) e não de tabela escrita aqui — foi o que já me
## salvou de mostrar "A" onde o core entende "B".
##
## Os **botões** se trocam no próprio mapa: tocar num deles abre a lista de destinos
## logo abaixo, e tocar num destino fecha. Escolher apontando, e não por um modo
## "aperte um botão", contorna o problema que segurava o remap: com o painel aberto o
## input do jogo fica congelado, e um modo de captura precisaria distinguir "apertei
## para escolher" de "apertei para jogar". Apontar é o que o laser já sabe fazer.
##
## Nada de PopupMenu ou OptionButton aqui: eles abrem em outra janela, e esta
## página vive dentro de um SubViewport colado num quad — a janela apareceria
## fora do painel, ou não apareceria.
##
## Também dá para mudar os ajustes contínuos: a zona morta do D-pad e o guidão
## de nave do N64, que troca o thumbstick pela pose das duas mãos.

## O que os analógicos fazem em cada sistema. **Não** são remapeáveis: não são botões
## para o core. No SNES o esquerdo vira as quatro direções; no N64 os dois são eixos de
## verdade, cabeados direto em `xr_main._input_n64()`.
##
## O esquerdo do N64 diz **ANALÓGICO**, e não "MANCHE": essa palavra é o nome do modo
## guidão, e com o modo desligado ela se lia como sobra travada.
##
## Chaves de tradução, e não texto pronto: vão direto para o `text` de um `Label`.
const ANALOGICOS := {
	"snes": ["D-PAD", "INPUT_DEST_TELA"],
	"megadrive": ["D-PAD", "INPUT_DEST_TELA"],
	"nds": ["D-PAD", "INPUT_DEST_TELA"],
	"n64": ["INPUT_DEST_ANALOGICO", "C"],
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
var _ajuda: Label
var _mapa: MapaControle
var _escolhas: VBoxContainer   ## destinos da peça tocada, embaixo do mapa
var _origem_aberta := ""
var _refazer_pendente := false
var _secao_dpad: VBoxContainer
var _secao_guidao: VBoxContainer
var _bt_perfil: Button
var _perfil_lab: Label
var _nomes: Dictionary = {}   ## nomes dos ids vindos do core; ver _nomes_do_core()


func _init(cfg: ConfigEmu, emu: EmuCore) -> void:
	super("MENU_INPUT")
	_emu = emu
	_cfg = cfg

	_ajuda = WidgetsVR.mono("INPUT_MAPA_AJUDA")
	_ajuda.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	conteudo.add_child(_ajuda)
	_mapa = MapaControle.new()
	_mapa.tocado.connect(_ao_tocar_peca)
	conteudo.add_child(_mapa)
	_escolhas = VBoxContainer.new()
	conteudo.add_child(_escolhas)
	conteudo.add_child(WidgetsVR.divisoria())

	# Fora do bloco de perfil de propósito: ser canhoto é propriedade da pessoa, não do
	# cartucho, e a chave mora em `app/` para nenhum perfil de jogo sobrescrevê-la.
	conteudo.add_child(WidgetsVR.campo("INPUT_MAO", "INPUT_MAO_DESC",
			WidgetsVR.segmentado(cfg, "app/mao_aponta", ["INPUT_MAO_DIR", "INPUT_MAO_ESQ"])))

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

	# Tudo isto muda o mapa. Sem ouvir, a página ficaria mentindo até o painel ser
	# reaberto. Restaurar mexe em dezenas de chaves de uma vez, daí juntar as do remap.
	cfg.mudou.connect(func(chave: String, _v: Variant) -> void:
		if chave in ["input/n64_guidao", "app/mao_aponta"]:
			atualizar()
		elif chave == "input/dpad_engaja":
			_ajustar_limiar()
		elif chave.begins_with("input/mapa_") and not _refazer_pendente:
			_refazer_pendente = true
			_refazer.call_deferred())

	cfg.perfil_mudou.connect(func(_ativo: bool) -> void: atualizar())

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


## Refaz o mapa para o sistema da ROM em execução. Chamada pelo MenuRaiz ao
## abrir o painel, porque a ROM pode ter trocado desde a última vez.
func atualizar() -> void:
	# A ROM pode ter trocado, e com ela o core: os nomes dos ids são de outro
	# console agora.
	_nomes = {}
	_fechar_escolhas()

	# A ROM pode ter trocado desde a última abertura do painel, e com ela o
	# perfil — o botão precisa falar do cartucho que está rodando agora.
	_atualizar_perfil()

	var sistema := _sistema()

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

	_mapa.rotular(_destinos_do_mapa(sistema))
	_ajustar_limiar()


func _refazer() -> void:
	_refazer_pendente = false
	atualizar()


func _ajustar_limiar() -> void:
	_mapa.limiar_esq = 0.2 if _sistema() == "n64" else float(_cfg.obter("input/dpad_engaja"))


## O que as mãos estão fazendo agora. O `xr_main` chama a cada frame com o painel
## aberto; com ele aberto o jogo não recebe input, então dá para apertar à vontade.
func mostrar_controles(estado: Dictionary) -> void:
	_mapa.refletir(estado)


## Rótulos do mapa: os botões saem do remap, e o resto é o que o `xr_main` faz com
## cada analógico em cada console.
func _destinos_do_mapa(sistema: String) -> Dictionary:
	var fora := {"esq_menu": "START"}
	for entrada in MapaInput.ORIGENS:
		fora[entrada[0]] = _nome_destino(int(_cfg.obter(_chave(sistema, entrada[0]))))

	fora["esq_stick"] = ANALOGICOS[sistema][0]
	fora["dir_stick"] = ANALOGICOS[sistema][1]
	if _guidao_ligado():
		# O manche passa a ser a pose das mãos, e o analógico só recentra.
		fora["esq_stick"] = "INPUT_DEST_CENTRAR"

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
	return s if ANALOGICOS.has(s) else "snes"


## Nome de cada id do joypad, como o core declarou. Vazio se o core não declarou
## nada — aí a coluna cai no id cru, que é feio mas honesto.
##
## Guardado por remontagem: cada peça e cada destino do seletor pergunta o nome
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


func _guidao_ligado() -> bool:
	return _sistema() == "n64" and bool(_cfg.obter("input/n64_guidao"))


## Abre os destinos da peça tocada, ou fecha se ela já estava aberta. O título entra
## no lugar da ajuda, para a grade caber na tela sem rolar.
func _ao_tocar_peca(origem: String) -> void:
	var repetido := origem == _origem_aberta
	_fechar_escolhas()
	if repetido:
		return
	_origem_aberta = origem
	_mapa.escolher(origem)
	_ajuda.text = tr("INPUT_ESCOLHER") % tr(MapaInput.rotulo(origem))
	_ajuda.add_theme_color_override("font_color", TemaVR.INK)
	_escolhas.add_child(_grade_destinos(_sistema(), origem))


func _fechar_escolhas() -> void:
	_origem_aberta = ""
	_mapa.escolher("")
	_ajuda.text = "INPUT_MAPA_AJUDA"
	if _guidao_ligado():
		_ajuda.text = tr("INPUT_EIXO_POSE") + " → " + tr("INPUT_DEST_MANCHE") \
				+ ". " + tr("INPUT_MAPA_TROCAR")
	_ajuda.add_theme_color_override("font_color", TemaVR.DIM)
	for filho in _escolhas.get_children():
		_escolhas.remove_child(filho)
		filho.queue_free()


## Os destinos possíveis, em grade, com o nome que o **core** dá a cada um. A
## lista sai de `SET_INPUT_DESCRIPTORS`: é o core que sabe que `JOYPAD_L2` é o
## "Z Trigger" do N64 e não existe no SNES.
func _grade_destinos(sistema: String, origem: String) -> Control:
	var grade := GridContainer.new()
	grade.columns = 6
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
		bt.custom_minimum_size = Vector2(0, 60)
		bt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bt.add_theme_font_size_override("font_size", TemaVR.TXT_DESC)
		for modo: String in ["normal", "hover", "pressed"]:
			var sb := TemaVR.caixa(TemaVR.ACCENT if modo == "pressed" else TemaVR.RAISED,
					TemaVR.RAIO, TemaVR.LINE if modo == "normal" else TemaVR.ACCENT)
			sb.content_margin_left = 6
			sb.content_margin_right = 6
			bt.add_theme_stylebox_override(modo, sb)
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
	if not ids.is_empty():
		return ids
	if _emu == null or _emu.rom_atual.is_empty():
		return NOMES_SNES.keys()
	return MapaInput.DESTINOS_RESERVA.duplicate()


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
