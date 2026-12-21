extends Node
## Prova do menu sem headset: renderiza cada página em PNG, exercita o caminho
## de clique do laser e testa o round-trip de save state.
##
## Precisa de um renderizador de verdade (o headless não desenha em textura),
## mas não precisa de janela visível:
##
##   xvfb-run -a godot --xr-mode off --path app res://cenas/test_ui.tscn
##   # -> user://ui_<pagina>.png
##
## O `--xr-mode off` não é opcional: o projeto liga OpenXR, e sem um runtime
## ativo na máquina o Godot trava no arranque sob Xvfb, sem imprimir nada.
##
## Roda como cena, e não com `-s`, porque scripts de MainLoop travam na
## inicialização nesta versão do Godot com a GDExtension carregada.

## Sai de `MenuRaiz.ABAS` em vez de repetir os nomes: uma página nova passa a ter
## PNG e a ser exercitada sem ninguém lembrar de acrescentá-la aqui. Uma lista
## paralela a mais foi justamente o que deixou "Cores" quebrada e o teste verde.
const PAGINAS := MenuRaiz.ABAS

## Piso de conferências quando roda **sem ROM**, que é como o CI roda. Existe pelo
## mesmo motivo do `CONFERENCIAS` do `test_sala`: zero falha não significa nada
## sozinho. Um erro de compilação numa página derruba as asserções dela sem
## derrubar o teste, e o final imprimiria "TUDO OK" tendo conferido menos.
##
## É **piso**, e não igualdade como no `test_sala`, porque aqui o número sobe de
## forma legítima: com `-- --rom` os dois blocos que hoje saem PULADO passam a
## conferir de verdade. Igualdade reprovaria justamente a execução mais completa.
const CONFERENCIAS_MIN := 208

## Onde moram as strings da interface. O teste lê o **CSV**, e não os
## `.translation` gerados: é o arquivo que uma pessoa edita, e é nele que uma
## coluna vazia aparece.
const CSV_TRADUCAO := "res://traducoes/ui.csv"

var _falhas := 0
var _feitas := 0


func _ready() -> void:
	var cfg := ConfigEmu.new()
	add_child(cfg)

	var emu := EmuCore.new()
	add_child(emu)
	# Uma ROM de verdade deixa a página de Saves e o cabeçalho de Vídeo com
	# conteúdo real em vez de estado vazio.
	# `-- --rom /caminho/jogo.sfc` troca a ROM: útil para ver a página de Saves
	# com um cartucho que tem bateria — a demo não tem.
	# Core vazio: sai da extensão da ROM. Com o caminho do snes9x fixo aqui,
	# passar uma .z64 renderizava a página de Input do N64 com o core errado —
	# e é justamente essa página que muda mais com o sistema.
	# Sem ROM por padrão: nenhuma vai no repo nem no APK. Os blocos que exigem
	# cartucho se anunciam como PULADO, e o contador de conferências no fim é o que
	# impede essa perda de cobertura de passar batida.
	emu.iniciar("", _arg("--rom", ""))

	_semear_biblioteca(cfg)
	await _renderizar_paginas(cfg, emu)
	await _testar_clique(cfg, emu)
	await _testar_gatilho_segurado(cfg, emu)
	await _testar_rolagem(cfg, emu)
	await _testar_arrasto_alem_da_borda(cfg, emu)
	await _testar_oclusao(cfg, emu)
	_testar_save_state(emu)
	await _testar_apagar_estado(cfg, emu)
	_testar_persistencia(cfg)
	_testar_perfil()
	await _testar_botao_perfil(cfg, emu)
	_testar_combinar()
	_testar_gatilhos_do_canhoto()
	await _testar_remap(cfg, emu)
	await _testar_eixo_fixo(cfg, emu)
	await _testar_mapa_controle(cfg, emu)
	await _testar_biblioteca(cfg, emu)
	await _testar_permissao_chega_depois(cfg, emu)
	_testar_sistemas_completos()
	_testar_primeira_carga_pelo_menu()
	_testar_diretorio_de_sistema()
	_testar_abas_completas(cfg, emu)
	_testar_baixador_de_cores()
	await _testar_pagina_cores()
	_testar_csv_de_traducao()
	_testar_sem_chave_na_tela(cfg, emu)
	await _testar_alcance_com_barreira(cfg, emu)
	await _testar_vidro(cfg, emu)
	_devolver_biblioteca()

	if _feitas < CONFERENCIAS_MIN:
		print("  FALHA rodaram %d conferências, esperava ao menos %d — veja se algum "
				% [_feitas, CONFERENCIAS_MIN] + "SCRIPT ERROR passou acima")
		_falhas += 1

	print("=== %s ===" % ("TUDO OK" if _falhas == 0 else "%d FALHA(S)" % _falhas))
	get_tree().quit(1 if _falhas > 0 else 0)


## Cada página vira um PNG — é o que pega texto estourando, alvo pequeno demais
## ou container que não expande, sem precisar de build + sideload.
func _renderizar_paginas(cfg: ConfigEmu, emu: EmuCore) -> void:
	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)

	for pagina in PAGINAS:
		menu.mostrar(pagina)
		await get_tree().process_frame
		await RenderingServer.frame_post_draw
		_conferir_rodape_visivel(menu, pagina)
		_salvar(vp, _sem_acento(pagina))

		# Página que não cabe também precisa ser vista por baixo: é lá que mora
		# o que foi acrescentado por último, e um PNG só do topo não mostraria
		# texto estourando no fim da página.
		var rolagem := _achar_scroll(menu)
		if rolagem != null and rolagem.get_v_scroll_bar().max_value > rolagem.size.y:
			rolagem.scroll_vertical = int(rolagem.get_v_scroll_bar().max_value)
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			_salvar(vp, _sem_acento(pagina) + "_fim")
			rolagem.scroll_vertical = 0

	vp.queue_free()


func _salvar(vp: SubViewport, nome: String) -> void:
	var img := vp.get_texture().get_image()
	var arquivo := "user://ui_%s.png" % nome
	img.save_png(arquivo)
	print("SALVO ", arquivo, " ", img.get_width(), "x", img.get_height())


## O laser em VR vira exatamente isto: mouse motion + clique empurrados no
## SubViewport. Se um botão não responde aqui, também não responde no headset.
func _testar_clique(cfg: ConfigEmu, emu: EmuCore) -> void:
	var painel := PainelMenu.new(cfg, emu)
	add_child(painel)
	painel.abrir()
	await get_tree().process_frame
	await get_tree().process_frame

	# Pergunta ao próprio botão onde ele está, em vez de recalcular o layout:
	# assim o teste confere o mapeamento de coordenadas, não a minha aritmética.
	for alvo_nome in ["MENU_AUDIO", "MENU_SAVES", "MENU_ROMS"]:
		var bt: Button = painel.menu._botoes[alvo_nome]
		_clicar(painel, bt.get_global_rect().get_center())
		await get_tree().process_frame
		var ativa := _pagina_visivel(painel.menu)
		_conferir(ativa == alvo_nome,
				"clique em '%s' na sidebar abre a página (deu '%s')" % [alvo_nome, ativa])

	painel.queue_free()


## Com o gatilho seguro, só um botão do seletor pode parecer marcado. O novo acende ao
## apertar e o antigo solta ao soltar: no headset, os dois ficavam acesos meio segundo.
func _testar_gatilho_segurado(cfg: ConfigEmu, emu: EmuCore) -> void:
	var antes := int(cfg.obter("app/mao_aponta"))
	cfg.definir("app/mao_aponta", 0)
	var painel := PainelMenu.new(cfg, emu)
	add_child(painel)
	painel.abrir()
	painel.menu.mostrar("MENU_INPUT")
	await get_tree().process_frame
	await get_tree().process_frame

	var dir: Button = null
	var esq: Button = null
	for bt: Button in painel.menu.find_children("*", "Button", true, false):
		if bt.text == "INPUT_MAO_DIR":
			dir = bt
		elif bt.text == "INPUT_MAO_ESQ":
			esq = bt
	var pos := esq.get_global_rect().get_center()
	_apertar(painel, pos, true)
	_conferir(dir.get_theme_stylebox("pressed") == dir.get_theme_stylebox("normal"),
			"segurando o gatilho num botão, o antigo já aparece desmarcado")
	_apertar(painel, pos, false)
	_conferir(esq.button_pressed and not dir.button_pressed
			and dir.get_theme_stylebox("pressed") != dir.get_theme_stylebox("normal"),
			"ao soltar, a escolha vale e o seletor volta ao desenho normal")

	painel.queue_free()
	cfg.definir("app/mao_aponta", antes)


## O conteúdo abaixo da dobra tem que ser alcançável. No headset o laser só
## emitia movimento e clique, então nada que passasse da altura da tela dava
## para ler — e a página de Input do N64 não cabe inteira em tela nenhuma.
## Este teste confere o outro lado do conserto: que a roda chega ao
## ScrollContainer do PagBase. O lado do thumbstick (`PainelMenu._rolar`) só o
## headset exercita.
func _testar_rolagem(cfg: ConfigEmu, emu: EmuCore) -> void:
	var painel := PainelMenu.new(cfg, emu)
	add_child(painel)
	painel.abrir()
	painel.menu.mostrar("MENU_INPUT")
	await get_tree().process_frame
	await get_tree().process_frame

	var rolagem := _achar_scroll(painel.menu)
	if rolagem == null:
		_conferir(false, "achei o ScrollContainer da página")
		painel.queue_free()
		return

	_conferir(rolagem.get_v_scroll_bar().max_value > rolagem.size.y,
			"a página de Input tem mais conteúdo do que cabe (é o caso que importa)")

	var antes := rolagem.scroll_vertical
	for i in 5:
		_rodar(painel, MOUSE_BUTTON_WHEEL_DOWN)
		await get_tree().process_frame
	_conferir(rolagem.scroll_vertical > antes,
			"roda para baixo rola a página (%d -> %d)" % [antes, rolagem.scroll_vertical])

	var desceu := rolagem.scroll_vertical
	for i in 10:
		_rodar(painel, MOUSE_BUTTON_WHEEL_UP)
		await get_tree().process_frame
	_conferir(rolagem.scroll_vertical < desceu, "roda para cima volta")

	painel.queue_free()


## O laser saindo pela borda **durante um arrasto**.
##
## Arrastar o pegador da barra de rolagem para baixo leva o raio para fora do
## quad antes de a lista acabar. Enquanto isso largava o arrasto, descer uma
## lista longa exigia soltar, voltar para dentro e pegar de novo — foi assim que
## apareceu no headset, na biblioteca, que é a primeira lista longa o bastante.
##
## Aqui se mede a peça que conserta: o raio continua encontrando o **plano** do
## painel depois da borda, e a posição sai grampeada na borda em vez de sumir.
## Sem headset dá para conferir porque é geometria pura — o `XRController3D` é
## um Node3D como outro qualquer, e apontar é escolher a transform dele.
func _testar_arrasto_alem_da_borda(cfg: ConfigEmu, emu: EmuCore) -> void:
	var painel := PainelMenu.new(cfg, emu)
	add_child(painel)
	painel.abrir()
	await get_tree().process_frame
	await get_tree().process_frame
	var controle := XRController3D.new()
	add_child(controle)
	painel.conectar_xr(null, controle)
	# Sem câmera o painel nasce em (0, 1,4, -DIST) olhando para +Z, então mirar é
	# escolher para onde o controle olha a partir da altura dos olhos.
	controle.global_position = Vector3(0.0, 1.4, 0.0)
	var centro := painel.global_position

	controle.look_at(centro)
	await get_tree().process_frame
	var no_centro: Variant = painel._cruzar_plano()
	if no_centro == null:
		_conferir(false, "o raio cruza o plano do painel apontado para o centro")
		painel.queue_free()
		controle.queue_free()
		return
	var pixel_centro: Vector2 = painel._para_viewport(
			painel._tela.global_transform.affine_inverse() * (no_centro as Vector3))
	_conferir(pixel_centro.distance_to(Vector2(TemaVR.PAINEL) * 0.5) < 2.0,
			"mirando no centro, o pixel é o centro (deu %s)" % str(pixel_centro))

	# Bem abaixo da borda de baixo: é para onde a mão vai ao arrastar o pegador
	# até o fim da lista.
	controle.look_at(centro - Vector3(0.0, 1.0, 0.0))
	await get_tree().process_frame
	var abaixo: Variant = painel._cruzar_plano()
	_conferir(abaixo != null, "além da borda o raio ainda cruza o plano")
	if abaixo != null:
		var pixel: Vector2 = painel._para_viewport(
				painel._tela.global_transform.affine_inverse() * (abaixo as Vector3))
		_conferir(is_equal_approx(pixel.y, float(TemaVR.PAINEL.y)),
				"e a posição sai grampeada na borda de baixo (y=%.0f de %d)"
						% [pixel.y, TemaVR.PAINEL.y])

	# De costas para o painel o arrasto tem de acabar, e não continuar ao contrário.
	controle.look_at(centro + Vector3(0.0, 0.0, 4.0))
	await get_tree().process_frame
	_conferir(painel._cruzar_plano() == null,
			"virando de costas, o raio não cruza mais — o arrasto larga")

	painel.queue_free()
	controle.queue_free()
	await get_tree().process_frame


func _rodar(painel: PainelMenu, botao: int) -> void:
	for apertado in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = botao
		ev.pressed = apertado
		ev.position = TemaVR.PAINEL * 0.5
		ev.global_position = ev.position
		painel.entrada_desktop(ev)


func _achar_scroll(no: Node) -> ScrollContainer:
	if no is ScrollContainer and (no as Control).is_visible_in_tree():
		return no
	for filho in no.get_children():
		var achou := _achar_scroll(filho)
		if achou != null:
			return achou
	return null




func _clicar(painel: PainelMenu, pos: Vector2) -> void:
	var mover := InputEventMouseMotion.new()
	mover.position = pos
	mover.global_position = pos
	painel.entrada_desktop(mover)
	_apertar(painel, pos, true)
	_apertar(painel, pos, false)


func _apertar(painel: PainelMenu, pos: Vector2, apertado: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = apertado
	ev.position = pos
	ev.global_position = pos
	painel.entrada_desktop(ev)


func _pagina_visivel(menu: MenuRaiz) -> String:
	for nome in PAGINAS:
		if menu._paginas[nome].visible:
			return nome
	return "<nenhuma>"


## Reproduz a predefinição "Portátil": a tela do emulador a 1,0 m e o painel a
## 1,6 m, ou seja, a tela fisicamente na frente do menu. O painel tem que
## continuar visível — é o que o no_depth_test garante.
func _testar_oclusao(cfg: ConfigEmu, emu: EmuCore) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(640, 400)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 1.4, 0)
	vp.add_child(cam)

	# A "tela do emulador": quad opaco e bem maior que o painel, mais perto.
	var barreira := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(4, 3)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color.RED
	quad.material = mat
	barreira.mesh = quad
	barreira.position = Vector3(0, 1.4, -1.0)
	vp.add_child(barreira)

	var painel := PainelMenu.new(cfg, emu)
	vp.add_child(painel)
	painel.abrir()
	painel.global_position = Vector3(0, 1.4, -1.6)

	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw

	var img := vp.get_texture().get_image()
	img.save_png("user://ui_oclusao.png")

	# No centro da imagem, o painel cobre a barreira. Se o vermelho dominar, a
	# tela venceu o teste de profundidade e o menu está invisível.
	#
	# O limiar é apertado de propósito: a barreira é `Color.RED` pura e unshaded,
	# então ela chega aqui em (1, 0, 0) exatos. Um limiar frouxo confunde a
	# barreira com vermelho que o **próprio painel** desenha — a logo tem pixels
	# `a43032` e `de000b`, e os chips A/B da página de Input são `c4514a`. Com
	# `r > 0.5` bastava a logo andar alguns pixels para um deles cair na grade de
	# amostragem e o teste reprovar um painel perfeitamente opaco (conferido:
	# alpha 1.0 no pixel acusado).
	var vermelhos := 0
	var total := 0
	for y in range(150, 250, 5):
		for x in range(250, 390, 5):
			var c := img.get_pixel(x, y)
			total += 1
			if c.r > 0.95 and c.g < 0.05 and c.b < 0.05:
				vermelhos += 1
	_conferir(vermelhos == 0,
			"painel visível com a tela na frente (%d/%d pixels tapados)" % [vermelhos, total])

	vp.queue_free()


## Round-trip do retro_serialize recém-bindado: gravar, avançar o jogo, voltar
## e conferir que o estado bate byte a byte com o original.
func _testar_save_state(emu: EmuCore) -> void:
	if not emu.suporta_estado():
		print("PULADO: o core não implementa save states")
		return

	for i in 60:
		emu.step()
	var antes := emu._host.save_state()
	_conferir(not antes.is_empty(), "save_state devolve dados (%d bytes)" % antes.size())

	for i in 120:
		emu.step()
	var divergiu := emu._host.save_state()
	_conferir(divergiu != antes, "o jogo realmente avançou depois de gravar")

	_conferir(emu._host.load_state(antes), "load_state aceita o estado gravado")

	# Comparar estados byte a byte só diz alguma coisa se o core for
	# determinístico sob o nosso step(). O mupen64plus não é: ele roda uma
	# EmuThread própria, e refazer o mesmo trecho a partir do mesmo estado
	# restaurado produz bytes diferentes. Aí a comparação não distingue uma
	# restauração ruim de um core que simplesmente não repete — medido, não
	# suposto (ver docs/EXPORT.md).
	var deterministico := emu.sistema != "n64"
	if not deterministico:
		print("PULADO: %s não repete byte a byte; quem confere o N64 é o test_estado, "
				% emu.sistema + "que compara a imagem em vez dos bytes")
	if deterministico:
		var depois := emu._host.save_state()
		_conferir(depois == antes, "estado restaurado bate byte a byte com o original")

	# E o caminho completo pelo disco, que é o que a página de Saves usa.
	_conferir(emu.gravar_estado(1), "gravar_estado escreve o slot 1")
	_conferir(FileAccess.file_exists(emu.caminho_estado(1)), "arquivo .state existe")
	_conferir(FileAccess.file_exists(emu.caminho_miniatura(1)), "miniatura .png existe")
	for i in 120:
		emu.step()
	_conferir(emu.carregar_estado(1), "carregar_estado lê o slot 1")
	if deterministico:
		_conferir(emu._host.save_state() == antes, "slot 1 restaura o mesmo estado")


## Apagar um slot pede duas batidas, e é a **primeira** que este teste protege:
## ela não pode apagar nada. É a única defesa contra um laser que escorregou para
## o botão errado, e um save state apagado não tem desfazer. Uma regressão aqui
## não apareceria em PNG nenhum — só na primeira vez que alguém perdesse um save.
func _testar_apagar_estado(cfg: ConfigEmu, emu: EmuCore) -> void:
	if not emu.suporta_estado():
		print("PULADO: o core não implementa save states")
		return

	_conferir(emu.gravar_estado(2), "gravou o slot 2 para ter o que apagar")
	var estado := emu.caminho_estado(2)
	var png := emu.caminho_miniatura(2)
	# Guardado antes de apagar: o desfazer só vale alguma coisa se devolver
	# **estes** bytes. Um desfazer que recria um arquivo vazio passaria em
	# qualquer asserção de existência.
	var antes := FileAccess.get_file_as_bytes(estado)

	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	add_child(vp)
	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)
	menu.mostrar("MENU_SAVES")
	await get_tree().process_frame

	# Pelo nome, e não pelo texto: os quatro botões dizem "Apagar", e procurar por
	# texto acha o do slot 1 — foi assim que este teste nasceu errado, armando um
	# slot e conferindo os arquivos de outro.
	var bt := menu.find_child("ApagarSlot2", true, false) as Button
	if bt == null:
		_conferir(false, "achei o botão Apagar do slot 2")
		vp.queue_free()
		return

	bt.pressed.emit()
	await get_tree().process_frame
	_conferir(FileAccess.file_exists(estado), "uma batida só NÃO apaga")
	_conferir(bt.text == "SAVES_CONFIRMAR", "e o botão passa a perguntar")

	bt.pressed.emit()
	await get_tree().process_frame
	_conferir(not FileAccess.file_exists(estado), "a segunda batida apaga o estado")
	_conferir(not FileAccess.file_exists(png), "e leva a miniatura junto")
	_conferir(not emu.apagar_estado(2), "apagar slot vazio devolve false, não finge")

	# O que apaga move para a lixeira, e é isso que torna o engano reversível.
	# Sem esta parte, "apagar" e "apagar de verdade" seriam indistinguíveis daqui.
	_conferir(emu.tem_na_lixeira(2), "o apagado foi para a lixeira")

	menu.mostrar("MENU_SAVES")
	await get_tree().process_frame
	var bt_undo := menu.find_child("DesfazerSlot2", true, false) as Button
	_conferir(bt_undo != null, "o slot vazio oferece Desfazer")
	if bt_undo != null:
		bt_undo.pressed.emit()
		await get_tree().process_frame

	_conferir(FileAccess.file_exists(estado), "desfazer devolve o estado")
	_conferir(FileAccess.file_exists(png), "e a miniatura junto")
	_conferir(FileAccess.get_file_as_bytes(estado) == antes,
			"e são os mesmos bytes, não um arquivo novo")
	_conferir(not emu.tem_na_lixeira(2), "a lixeira fica vazia depois de desfazer")
	_conferir(not emu.desfazer_apagar(2),
			"desfazer sem nada na lixeira devolve false")

	# Slot reocupado não aceita desfazer: seria trocar um engano por outro.
	_conferir(emu.apagar_estado(2), "apaga de novo")
	_conferir(emu.gravar_estado(2), "e o slot volta a ser ocupado por cima")
	_conferir(not emu.desfazer_apagar(2),
			"com o slot ocupado, desfazer se recusa")

	emu.apagar_estado(2)
	vp.queue_free()
	await get_tree().process_frame


## A promessa do ConfigEmu é sobreviver ao fechamento do app, então o teste
## grava, cria uma instância nova e relê — não basta conferir o dicionário.
func _testar_persistencia(cfg: ConfigEmu) -> void:
	cfg.definir("tela/escala", 3.33)
	cfg.definir("audio/mudo", true)
	cfg.definir("video/aspecto", ConfigEmu.ASPECTO_16_9)
	cfg.salvar()

	var relido := ConfigEmu.new()
	relido.carregar()
	_conferir(is_equal_approx(relido.obter("tela/escala"), 3.33), "float persiste")
	_conferir(relido.obter("audio/mudo") == true, "bool persiste")
	_conferir(int(relido.obter("video/aspecto")) == ConfigEmu.ASPECTO_16_9, "enum persiste")

	relido.restaurar("tela")
	_conferir(is_equal_approx(relido.obter("tela/escala"),
			ConfigEmu.PADROES["tela/escala"]), "restaurar volta ao padrão")
	relido.free()

	# Não deixa o config de teste sujando a próxima execução do app.
	DirAccess.remove_absolute(ConfigEmu.ARQUIVO)


## Perfil de controle por cartucho. O que este teste protege não aparece em PNG
## nenhum: que ajustar o guidão de um jogo **não** vaza para os outros. Sem ele,
## a regressão só apareceria no headset, com o Mario 64 herdando o manche do
## Star Fox — e depois de dez minutos de export.
func _testar_perfil() -> void:
	var c := ConfigEmu.new()
	c.carregar()
	c.definir("input/guidao_curva", 1.4)   # geral, com nenhum jogo ativo

	c.usar_perfil("teste_a")
	_conferir(not c.tem_perfil(), "jogo sem arquivo de perfil segue o geral")
	c.criar_perfil()
	_conferir(c.tem_perfil(), "criar_perfil liga o perfil")
	# Ligar não pode mudar o comportamento no mesmo instante: o perfil nasce
	# copiando o que a pessoa já estava sentindo.
	_conferir(is_equal_approx(c.obter("input/guidao_curva"), 1.4),
			"o perfil nasce igual ao geral")

	c.definir("input/guidao_curva", 2.5)
	c.definir("tela/escala", 2.2)          # não é input: vai para o geral
	c.salvar()

	c.usar_perfil("teste_b")
	_conferir(is_equal_approx(c.obter("input/guidao_curva"), 1.4),
			"outro cartucho NÃO herda o ajuste do primeiro")
	_conferir(not c.tem_perfil(), "e continua sem perfil próprio")

	# O sinal é o mecanismo inteiro: é por ele que a cena reaplica o guidão ao
	# trocar de jogo. Sem ele o perfil estaria certo no disco e errado no ar.
	var vistas: Array[String] = []
	c.mudou.connect(func(k: String, _v: Variant) -> void: vistas.append(k))
	c.usar_perfil("teste_a")
	_conferir("input/guidao_curva" in vistas, "trocar de cartucho avisa quem escuta")
	_conferir(is_equal_approx(c.obter("input/guidao_curva"), 2.5), "e devolve o ajuste do jogo")

	# Relê do disco com uma instância nova: a promessa é sobreviver ao app.
	var d := ConfigEmu.new()
	d.carregar()
	d.usar_perfil("teste_a")
	_conferir(is_equal_approx(d.obter("input/guidao_curva"), 2.5), "o perfil persiste em disco")

	var arq := ConfigFile.new()
	_conferir(arq.load(c.caminho_perfil("teste_a")) == OK, "o perfil virou arquivo")
	_conferir(arq.has_section_key("input", "guidao_curva"), "o arquivo do perfil guarda input")
	_conferir(not arq.has_section("tela"), "e não guarda tela — perfil é só de controle")
	_conferir(is_equal_approx(d.obter("tela/escala"), 2.2), "a escala foi para o geral")

	c.apagar_perfil()
	_conferir(not c.tem_perfil(), "apagar desliga o perfil")
	_conferir(is_equal_approx(c.obter("input/guidao_curva"), 1.4), "e o jogo volta ao geral")
	_conferir(not FileAccess.file_exists(c.caminho_perfil("teste_a")), "o arquivo some junto")

	d.free()
	c.free()
	DirAccess.remove_absolute(ConfigEmu.ARQUIVO)


## A outra metade: o botão da página de Input. Apagar um perfil não tem desfazer,
## então a primeira batida não pode apagar nada — mesmo contrato dos saves.
func _testar_botao_perfil(cfg: ConfigEmu, emu: EmuCore) -> void:
	# Quem roda o teste pode ter um perfil de verdade para esta ROM. Guarda e
	# devolve: testar perfil destruindo o perfil de alguém seria irônico demais.
	cfg.usar_perfil(emu.id_rom())
	var arquivo := cfg.caminho_perfil(emu.id_rom())
	var backup := PackedByteArray()
	if FileAccess.file_exists(arquivo):
		backup = FileAccess.get_file_as_bytes(arquivo)
		cfg.apagar_perfil()

	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	add_child(vp)
	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)
	menu.mostrar("MENU_INPUT")
	await get_tree().process_frame

	var bt := menu.find_child("PerfilJogo", true, false) as Button
	if bt == null:
		_conferir(false, "achei o botão de perfil na página de Input")
		vp.queue_free()
		return

	bt.pressed.emit()
	await get_tree().process_frame
	_conferir(cfg.tem_perfil(), "o botão cria o perfil deste jogo")
	_conferir(FileAccess.file_exists(arquivo), "e o arquivo aparece na pasta")

	bt.pressed.emit()
	await get_tree().process_frame
	_conferir(cfg.tem_perfil(), "uma batida só NÃO apaga o perfil")
	_conferir(bt.text == "INPUT_APAGAR_MESMO", "e o botão passa a perguntar")

	bt.pressed.emit()
	await get_tree().process_frame
	_conferir(not cfg.tem_perfil(), "a segunda batida apaga")
	_conferir(not FileAccess.file_exists(arquivo), "e o arquivo some")

	vp.queue_free()
	await get_tree().process_frame

	if not backup.is_empty():
		var f := FileAccess.open(arquivo, FileAccess.WRITE)
		if f != null:
			f.store_buffer(backup)
			f.close()


## Quem concede a permissão com o app aberto vê os jogos sem tocar em "Reescanear".
## No desktop a permissão existe sempre, então a falta dela é posta à mão.
func _testar_permissao_chega_depois(cfg: ConfigEmu, emu: EmuCore) -> void:
	var modo := int(cfg.obter("roms/modo_lista"))
	cfg.definir("roms/modo_lista", ConfigEmu.LISTA_BIBLIOTECA)
	var menu := MenuRaiz.new(cfg, emu)
	add_child(menu)
	var pag: PagRoms = menu._paginas["MENU_ROMS"]
	var cores: PagCores = menu._paginas["MENU_CORES"]
	_conferir(menu._vigia.is_stopped(), "com a permissão dada, o menu não fica conferindo")
	pag._parar_varredura()
	pag._varreu_nesta_sessao = true
	pag._itens = []

	pag.atualizar()
	_conferir(pag._varredura == null, "sem novidade, a biblioteca não varre de novo")
	pag._faltava_permissao = true
	cores._banner.visible = true
	menu._vigia.start(0.05)
	await get_tree().create_timer(0.2).timeout
	# Só começar uma varredura apaga este sinal; a varredura em si pode já ter acabado.
	_conferir(not pag._faltava_permissao, "a permissão chegou: a biblioteca varre sozinha")
	_conferir(menu._vigia.is_stopped(), "e o menu para de conferir")
	_conferir(not cores._banner.visible, "a página Cores percebe junto, sem reabrir o menu")

	pag._parar_varredura()
	menu.free()
	cfg.definir("roms/modo_lista", modo)


## A conta do mapa, sem XR nenhum — é para isso que ela mora no MapaInput e não
## dentro do xr_main. O que ela protege é o que dá para errar em silêncio: um
## botão que fica preso depois de deixar de ser mapeado, e duas origens no mesmo
## destino em que uma anula a outra.
func _testar_combinar() -> void:
	var mapa := {"dir_ax": LibretroHost.JOYPAD_A, "esq_grip": LibretroHost.JOYPAD_SELECT}

	var e := MapaInput.combinar(mapa, {"dir_ax": true}, {})
	_conferir(e[LibretroHost.JOYPAD_A] == true, "a origem pressionada chega no destino")
	_conferir(e[LibretroHost.JOYPAD_SELECT] == false, "a origem solta não")
	_conferir(e.size() == MapaInput.IDS, "todos os ids saem definidos, não só os mapeados")
	_conferir(e[LibretroHost.JOYPAD_R] == false,
			"id fora do mapa sai zerado — é o que impede botão preso após remap")

	# Duas origens no mesmo destino somam. A alternativa (a última ganha) faria
	# uma das duas não fazer nada, sem avisar ninguém.
	var dois := {"esq_trigger": LibretroHost.JOYPAD_L, "dir_trigger": LibretroHost.JOYPAD_L}
	var s := MapaInput.combinar(dois, {"esq_trigger": false, "dir_trigger": true}, {})
	_conferir(s[LibretroHost.JOYPAD_L] == true, "duas origens no mesmo destino somam")

	# "Nada" desliga a origem sem tirá-la da lista.
	var nada := MapaInput.combinar({"dir_ax": MapaInput.NADA}, {"dir_ax": true}, {})
	_conferir(nada[LibretroHost.JOYPAD_A] == false, "origem em 'Nada' não manda nada")

	# O que vem por fora (as direções do analógico no SNES) sobrevive ao mapa.
	var pre := MapaInput.combinar(mapa, {}, {LibretroHost.JOYPAD_LEFT: true})
	_conferir(pre[LibretroHost.JOYPAD_LEFT] == true, "as direções do analógico passam inteiras")


## Apontando com a esquerda no DS, o gatilho dela é a caneta e o L vai para o outro.
func _testar_gatilhos_do_canhoto() -> void:
	var destino := func(origem: String, esquerda: bool) -> int:
		return int(ConfigEmu.PADROES[MapaInput.chave_da_mao("nds", origem, esquerda)])
	_conferir(destino.call("dir_trigger", false) == MapaInput.NADA
			and destino.call("esq_trigger", false) == LibretroHost.JOYPAD_L,
			"DS, mão direita: a caneta não aperta nada e o L fica na esquerda")
	_conferir(destino.call("esq_trigger", true) == MapaInput.NADA
			and destino.call("dir_trigger", true) == LibretroHost.JOYPAD_L,
			"DS, mão esquerda: a caneta não aperta nada e o L passa para a direita")
	_conferir(MapaInput.chave_da_mao("snes", "esq_trigger", true)
			== MapaInput.chave("snes", "esq_trigger"), "fora do DS nada troca")


## O remap pela página: tocar no botão do mapa abre os destinos, tocar num destino grava.
## E — o ponto de tudo isto — o que ele grava vai para o perfil do cartucho, sem
## mexer no mapa dos outros jogos.
func _testar_remap(cfg: ConfigEmu, emu: EmuCore) -> void:
	# O sistema vem da ROM carregada, e não fixo: a página mostra o mapa do
	# console em execução, e um teste que olhasse sempre a chave do SNES passaria
	# no caminho comum e reprovaria com uma ROM de N64 — foi o que aconteceu.
	var sistema := emu.sistema if not emu.sistema.is_empty() else "snes"
	var chave := MapaInput.chave(sistema, "dir_ax")
	var antes := int(cfg.obter(chave))

	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	add_child(vp)
	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)
	menu.mostrar("MENU_INPUT")
	await get_tree().process_frame

	var linha := menu.find_child("Origem_dir_ax", true, false) as Button
	if linha == null:
		_conferir(false, "achei o botão A no mapa da página Input")
		vp.queue_free()
		return

	# Antes do toque não há destino à mostra: a página não pode nascer com oito
	# seletores abertos.
	_conferir(menu.find_child("Destino_dir_ax_1", true, false) == null,
			"os destinos só aparecem depois do toque")

	linha.pressed.emit()
	await get_tree().process_frame
	var alvo := menu.find_child("Destino_dir_ax_%d" % LibretroHost.JOYPAD_Y, true, false) as Button
	if alvo == null:
		_conferir(false, "o toque no mapa abriu a lista de destinos")
		vp.queue_free()
		return
	_conferir(true, "o toque no mapa abre a lista de destinos")

	# O seletor aberto em PNG: é a única forma de ver se a grade de destinos cabe
	# na largura do painel e se as linhas debaixo foram empurradas para fora.
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_salvar(vp, "input_remap")

	alvo.pressed.emit()
	await get_tree().process_frame
	_conferir(int(cfg.obter(chave)) == LibretroHost.JOYPAD_Y, "escolher um destino grava o mapa")
	_conferir(menu.find_child("Destino_dir_ax_%d" % LibretroHost.JOYPAD_Y, true, false) == null,
			"e a lista fecha depois de escolher")

	# O que este remap todo existe para fazer: valer só neste cartucho.
	cfg.usar_perfil("teste_remap")
	cfg.criar_perfil()
	cfg.definir(chave, LibretroHost.JOYPAD_X)
	_conferir(int(cfg.obter(chave)) == LibretroHost.JOYPAD_X, "o perfil remapeia por cima do geral")
	cfg.apagar_perfil()
	_conferir(int(cfg.obter(chave)) == LibretroHost.JOYPAD_Y,
			"e apagar o perfil devolve o mapa geral, intacto")

	cfg.definir(chave, antes)
	cfg.usar_perfil(emu.id_rom())
	vp.queue_free()
	await get_tree().process_frame


## Os analógicos do N64, ligando e desligando o modo guidão.
##
## Nasceu de um relato ("desativar o Modo Manche bloqueia a edição do analógico
## esquerdo"): o analógico nunca foi trocável, mas ficava com o nome do modo escrito nele
## depois de desligado, e isso se lia como sobra travada. O teste prende que ele diz outra
## coisa, que não vira botão, e que desligar o modo devolve o rótulo.
func _testar_eixo_fixo(cfg: ConfigEmu, emu: EmuCore) -> void:
	# O campo é GDScript comum: dizer o sistema dispensa uma ROM que o CI não tem.
	var sistema_antes := emu.sistema
	emu.sistema = "n64"
	var guidao_antes := bool(cfg.obter("input/n64_guidao"))
	cfg.definir("input/n64_guidao", false)

	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	add_child(vp)
	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)
	menu.mostrar("MENU_INPUT")
	await get_tree().process_frame

	var pag := menu._paginas["MENU_INPUT"] as PagInput
	var desligado := pag._mapa.rotulo("esq_stick")
	_conferir(desligado == "INPUT_DEST_ANALOGICO",
			"com o guidão desligado o analógico esquerdo não diz o nome do modo (diz %s)"
					% desligado)
	_conferir(pag._mapa._rotulos["esq_stick"] is Label,
			"e ele não é um botão, que é o que o desenho sem moldura diz")

	cfg.definir("input/n64_guidao", true)
	await get_tree().process_frame
	_conferir(pag._ajuda.text.contains(tr("INPUT_DEST_MANCHE")),
			"com o guidão ligado, a página diz que o manche é a pose das duas mãos")
	_conferir(pag._mapa.rotulo("esq_stick") == "INPUT_DEST_CENTRAR",
			"e o analógico esquerdo passa a centralizar")

	cfg.definir("input/n64_guidao", false)
	await get_tree().process_frame
	_conferir(pag._mapa.rotulo("esq_stick") == desligado,
			"desligar o guidão devolve o analógico esquerdo como estava")
	_conferir(pag._ajuda.text == "INPUT_MAPA_AJUDA", "e tira o aviso do manche junto")

	var vistos := 0
	for entrada in MapaInput.ORIGENS:
		if menu.find_child("Origem_%s" % entrada[0], true, false) is Button:
			vistos += 1
	_conferir(vistos == MapaInput.ORIGENS.size(),
			"e os %d botões remapeáveis continuam todos no mapa (%d)"
					% [MapaInput.ORIGENS.size(), vistos])

	cfg.definir("input/n64_guidao", guidao_antes)
	emu.sistema = sistema_antes
	vp.queue_free()
	await get_tree().process_frame


## O mapa do controle: o botão apertado acende, o rótulo segue o remap, soltar apaga, e
## tocar no desenho abre as opções numa grade que cabe sem rolar. Quem lê o OpenXR é o `xr_main`; aqui o estado entra pronto.
func _testar_mapa_controle(cfg: ConfigEmu, emu: EmuCore) -> void:
	var sistema_antes := emu.sistema
	emu.sistema = "snes"
	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	add_child(vp)
	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)
	menu.mostrar("MENU_INPUT")
	await get_tree().process_frame
	await get_tree().process_frame

	var pag := menu._paginas["MENU_INPUT"] as PagInput
	var mapa := pag._mapa
	var fora: Array[String] = []
	var rotulos: Array = mapa._rotulos.values()
	for i in rotulos.size():
		var r: Rect2 = rotulos[i].get_rect()
		if not Rect2(Vector2.ZERO, mapa.size).encloses(r):
			fora.append(rotulos[i].name)
		for j in range(i + 1, rotulos.size()):
			if r.intersects(rotulos[j].get_rect()):
				fora.append("%s sobre %s" % [rotulos[i].name, rotulos[j].name])
	_conferir(fora.is_empty(), "os rótulos cabem no mapa sem se cobrir%s" % (
			"" if fora.is_empty() else ": " + ", ".join(fora)))

	var estado := {"dir_ax": true, "esq_trigger": true, "esq_stick": Vector2(0.9, 0.3)}
	menu.mostrar_controles(estado)
	_conferir(mapa.aceso("dir_ax") and mapa.aceso("esq_trigger") and mapa.aceso("esq_stick")
			and not mapa.aceso("dir_by") and not mapa.aceso("dir_stick"),
			"só o que está apertado acende no mapa")

	# Clique de verdade no desenho do botão B, e não no nome dele.
	var clique := InputEventMouseButton.new()
	clique.button_index = MOUSE_BUTTON_LEFT
	clique.pressed = true
	clique.position = mapa.global_position + mapa._pos("dir_by")
	clique.global_position = clique.position
	vp.push_input(clique)
	for i in 3:
		await get_tree().process_frame
	var grade := pag._escolhas.get_child(0) as Control if pag._escolhas.get_child_count() > 0 else null
	_conferir(pag._origem_aberta == "dir_by" and grade != null,
			"tocar no desenho do botão abre as opções dele")
	if grade != null:
		var fim := grade.get_global_rect().end.y
		var limite := _achar_scroll(menu).get_global_rect().end.y
		_conferir(fim <= limite, "e elas cabem na tela sem rolar (%d de %d)" % [fim, limite])

	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_salvar(vp, "input_mapa")
	mapa.tocado.emit("dir_by")
	_conferir(pag._escolhas.get_child_count() == 0, "tocar de novo fecha")

	var chave := MapaInput.chave("snes", "dir_ax")
	var antes := int(cfg.obter(chave))
	cfg.definir(chave, MapaInput.NADA)
	pag.atualizar()
	_conferir(mapa.rotulo("dir_ax") == "INPUT_DEST_NADA",
			"remapear troca o rótulo no mapa")
	_conferir(mapa.aceso("dir_ax"), "e quem segue apertado continua aceso")
	cfg.definir(chave, antes)

	# Onde o analógico vira D-pad, ele acende no mesmo ponto em que o jogo passa a valer.
	var engaja := float(cfg.obter("input/dpad_engaja"))
	menu.mostrar_controles({"esq_stick": Vector2(engaja - 0.05, 0)})
	_conferir(not mapa.aceso("esq_stick"), "analógico antes da zona morta não acende")
	menu.mostrar_controles({"esq_stick": Vector2(engaja + 0.05, 0)})
	_conferir(mapa.aceso("esq_stick"), "e depois dela acende")

	menu.mostrar_controles({})
	_conferir(not mapa.aceso("dir_ax") and not mapa.aceso("esq_stick"),
			"soltar apaga o mapa")

	emu.sistema = "nds"
	pag.atualizar()
	var gatilho := "esq_trigger" if int(cfg.obter("app/mao_aponta")) == 1 else "dir_trigger"
	_conferir(mapa.rotulo(gatilho) == "INPUT_DEST_CANETA",
			"no DS o gatilho da mão que aponta aparece como caneta")

	emu.sistema = sistema_antes
	vp.queue_free()
	await get_tree().process_frame


## Todo sistema que o navegador reconhece precisa das quatro peças: core, nome,
## analógicos e mapa de botões completo.
##
## Acrescentar um sistema toca em quatro arquivos diferentes, e esquecer um deles
## não dá erro nenhum — dá um jogo que abre com o controle morto, ou uma página
## de Input em branco, e só no headset. Este teste é a lista de conferência que
## não depende de eu lembrar dela.
func _testar_sistemas_completos() -> void:
	var sistemas := {}
	for ext: String in NavegadorRoms.SISTEMAS:
		sistemas[NavegadorRoms.SISTEMAS[ext]] = true

	for sis: String in sistemas:
		_conferir(EmuCore.CORES.has(sis), "%s tem core declarado" % sis)
		_conferir(NavegadorRoms.NOMES_SISTEMA.has(sis), "%s tem nome legível" % sis)
		_conferir(PagInput.ANALOGICOS.has(sis), "%s declara os analógicos" % sis)

		if EmuCore.CORES.has(sis):
			for plat: String in ["desktop", "android"]:
				_conferir(EmuCore.CORES[sis].has(plat),
						"%s tem core de %s" % [sis, plat])

		var faltando: Array = []
		for entrada in MapaInput.ORIGENS:
			if not ConfigEmu.PADROES.has(MapaInput.chave(sis, entrada[0])):
				faltando.append(entrada[0])
		_conferir(faltando.is_empty(),
				"%s mapeia as %d origens do Touch (faltam: %s)"
						% [sis, MapaInput.ORIGENS.size(), str(faltando)])


## A biblioteca precisa de um índice antes de a página existir, senão a primeira
## abertura dispara a varredura de verdade — que no desktop inclui a pasta
## pessoal inteira, e deixaria o teste lento e dependente da máquina.
const RAIZ_BIB := "user://teste_ui_roms"
const JOGO_SNES := RAIZ_BIB + "/SNES/Chrono Trigger (USA).sfc"
const JOGO_N64 := RAIZ_BIB + "/N64/Star Fox 64 (USA).z64"

var _bib_salva: PackedByteArray = []
var _tinha_bib := false


func _semear_biblioteca(cfg: ConfigEmu) -> void:
	_tinha_bib = FileAccess.file_exists(BibliotecaRoms.ARQUIVO)
	if _tinha_bib:
		_bib_salva = FileAccess.get_file_as_bytes(BibliotecaRoms.ARQUIVO)

	for caminho: String in [JOGO_SNES, JOGO_N64]:
		DirAccess.make_dir_recursive_absolute(caminho.get_base_dir())
		var f := FileAccess.open(caminho, FileAccess.WRITE)
		if f != null:
			var lixo := PackedByteArray()
			lixo.resize(4096)
			f.store_buffer(lixo)
	BibliotecaRoms.salvar([BibliotecaRoms.item_de(JOGO_SNES), BibliotecaRoms.item_de(JOGO_N64)])
	# Sem isto, "Continuar" e "Favoritos" da configuração real desta máquina
	# entrariam na lista e o índice das linhas deixaria de ser previsível.
	cfg.definir("roms/recentes", [])
	cfg.definir("roms/favoritos", [])
	cfg.definir("roms/modo_lista", ConfigEmu.LISTA_BIBLIOTECA)


func _devolver_biblioteca() -> void:
	for caminho: String in [JOGO_SNES, JOGO_N64]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(caminho))
	for pasta: String in [RAIZ_BIB + "/SNES", RAIZ_BIB + "/N64", RAIZ_BIB]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(pasta))
	if _tinha_bib:
		var f := FileAccess.open(BibliotecaRoms.ARQUIVO, FileAccess.WRITE)
		if f != null:
			f.store_buffer(_bib_salva)
	elif FileAccess.file_exists(BibliotecaRoms.ARQUIVO):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(BibliotecaRoms.ARQUIVO))


## O caminho inteiro da biblioteca, do título na linha até o sinal que troca a
## ROM. O PNG mostra que a página desenha; só o clique mostra que ela **liga**
## em alguma coisa — e ligar no lugar errado é o erro que o headset revelaria
## como "escolhi um jogo e abriu outro".
func _testar_biblioteca(cfg: ConfigEmu, emu: EmuCore) -> void:
	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)
	menu.mostrar("MENU_ROMS")
	await get_tree().process_frame

	# Array, e não uma String: a lambda captura o local por **valor**, então
	# `escolhido = caminho` mexeria numa cópia e o sinal chegaria como vazio —
	# uma falha que parece bug da página e é do teste. Mutar o objeto capturado
	# é o que atravessa (mesmo motivo do `vistas.append` em _testar_config).
	var escolhido: Array[String] = []
	menu.rom_escolhida.connect(func(caminho: String) -> void: escolhido.append(caminho))

	var jogo := menu.find_child("Jogo_0", true, false) as Button
	if jogo == null:
		_conferir(false, "a biblioteca desenha a primeira linha de jogo")
		vp.queue_free()
		return

	# O ponto inteiro da biblioteca: a linha diz o nome do jogo, e não o do
	# arquivo. Se "(USA)" reaparecer aqui, a limpeza saiu do caminho.
	_conferir(jogo.text.contains("Chrono Trigger"), "a linha traz o título do jogo")
	_conferir(not jogo.text.contains("(USA)"), "e sem as tags do nome do arquivo")
	_conferir(not jogo.text.contains(".sfc"), "e sem a extensão")

	var carregar := menu.find_child("Carregar", true, false) as Button
	_conferir(carregar != null and carregar.disabled,
			"Carregar começa desabilitado, sem jogo escolhido")

	jogo.pressed.emit()
	await get_tree().process_frame
	_conferir(carregar != null and not carregar.disabled,
			"escolher um jogo habilita Carregar")

	carregar.pressed.emit()
	await get_tree().process_frame
	_conferir(escolhido.size() == 1 and escolhido[0] == JOGO_SNES,
			"Carregar emite o caminho do jogo escolhido (deu «%s»)" % str(escolhido))

	# Favoritar cria a seção do topo, e a mesma ROM passa a ter duas linhas.
	var antes := _quantas_linhas(menu)
	var estrela := menu.find_child("Estrela_0", true, false) as Button
	if estrela == null:
		_conferir(false, "a linha tem botão de favorito")
	else:
		estrela.pressed.emit()
		await get_tree().process_frame
		_conferir(cfg.eh_favorito(JOGO_SNES), "a estrela grava o favorito")
		_conferir(_quantas_linhas(menu) == antes + 1,
				"e o jogo passa a aparecer também em Favoritos")
		menu.find_child("Estrela_1", true, false).pressed.emit()
		await get_tree().process_frame
		_conferir(not cfg.eh_favorito(JOGO_SNES), "clicar de novo desfavorita")
		_conferir(_quantas_linhas(menu) == antes, "e a seção Favoritos some")

	# O filtro por console é o que substitui a busca, que em VR não existe.
	menu.find_child("Filtro_n64", true, false).pressed.emit()
	await get_tree().process_frame
	_conferir(_quantas_linhas(menu) == 1, "o filtro de console deixa só o console pedido")
	var so_n64 := menu.find_child("Jogo_0", true, false) as Button
	_conferir(so_n64 != null and so_n64.text.contains("Star Fox"),
			"e o que sobra é o jogo daquele console")
	menu.find_child("Filtro_todos", true, false).pressed.emit()
	await get_tree().process_frame

	# O modo Pastas é a saída de emergência; se ele parar de existir, uma ROM que
	# a varredura não achar fica inalcançável.
	menu.find_child("ModoLista", true, false).pressed.emit()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	_salvar(vp, "roms_pastas")
	_conferir(int(cfg.obter("roms/modo_lista")) == ConfigEmu.LISTA_PASTAS,
			"o botão de modo cai no navegador de pastas")
	var raizes := menu.find_child("Raizes", true, false) as Button
	_conferir(raizes != null and raizes.visible, "e o botão de raízes reaparece")

	menu.find_child("ModoLista", true, false).pressed.emit()
	await get_tree().process_frame
	_conferir(int(cfg.obter("roms/modo_lista")) == ConfigEmu.LISTA_BIBLIOTECA,
			"e volta para a biblioteca")

	vp.queue_free()
	await get_tree().process_frame


func _quantas_linhas(no: Node) -> int:
	var total := 0
	if no is Button and (no as Button).name.begins_with("Jogo_"):
		total += 1
	for filho in no.get_children():
		total += _quantas_linhas(filho)
	return total


## O rodapé da página aberta tem de terminar dentro do painel.
##
## Um Control ancorado nunca encolhe abaixo do próprio mínimo: quando a sidebar
## passa da altura do painel, o excesso não vira rolagem nem aviso — sai pela
## borda de baixo, levando junto o rodapé de **todas** as páginas. No headset
## isso apareceu como o "Carregar" da página de ROMs cortado ao meio, sem uma
## linha no log dizendo por quê, e foi assim que a sétima página do menu entrou.
##
## Confere o nó, e não o PNG: uma imagem cortada não reprova nada, e era
## justamente por isso que o `ui_roms.png` mostrava o botão pela metade sem que
## o teste ficasse vermelho.
func _conferir_rodape_visivel(menu: MenuRaiz, pagina: String) -> void:
	var pag: PagBase = menu._paginas[pagina]
	var fim := pag.rodape.global_position.y + pag.rodape.size.y
	_conferir(fim <= float(TemaVR.PAINEL.y),
			"o rodapé de %s termina dentro do painel (%d de %d)" % [
				pagina, int(fim), TemaVR.PAINEL.y])
	# Sem alinhamento, o botão estica pela altura toda do rodapé e encosta nas bordas.
	var esticados: Array[String] = []
	for filho in pag.rodape.get_children():
		if filho is Button and filho.visible and filho.size.y > TemaVR.ALT_LINHA:
			esticados.append("%s (%d)" % [filho.text, int(filho.size.y)])
	_conferir(esticados.is_empty(), "os botões do rodapé de %s têm altura de botão%s" % [
			pagina, "" if esticados.is_empty() else ": " + ", ".join(esticados)])


## Regressão: escolher uma ROM no menu, sem sessão aberta, tem de virar primeira
## carga em vez de morrer em "Sem core carregado".
##
## Quando o APK deixou de embarcar a ROM demo, `ROM_PADRAO` virou "" e o
## `iniciar` do arranque passou a sair em "Nenhuma ROM informada" **antes** de
## criar `_host`. Como toda ROM escolhida no menu vai para `trocar_rom`, o app
## respondia "Sem core carregado" para sempre e não abria jogo nenhum — com o
## core no lugar certo, e a mensagem culpando o core. Passou batido em tudo o que
## roda sem headset, e só apareceu no Quest.
##
## Não precisa de ROM nem de core: o que se confere é **qual** falha acontece, e
## por isso o teste vale igual na CI (sem core no disco) e nesta máquina (com).
func _testar_primeira_carga_pelo_menu() -> void:
	var emu := EmuCore.new()
	add_child(emu)
	var msgs: Array[String] = []
	emu.falhou.connect(func(m: String) -> void: msgs.append(m))

	# Caminho que não existe de propósito: a carga vai falhar de todo jeito, e é
	# o *motivo* da falha que está sob teste.
	emu.trocar_rom("/nao/existe/jogo.sfc")

	_conferir(not msgs.is_empty(), "trocar_rom sem sessão reporta alguma falha")
	_conferir(not msgs.has("Sem core carregado"),
			"trocar_rom sem sessão delega para iniciar em vez de parar em "
					+ "«Sem core carregado» (deu «%s»)"
					% ("nada" if msgs.is_empty() else msgs[0]))

	emu.queue_free()


## Regressão: cada host tem o **seu** diretório de sistema, e o setter vale.
##
## Antes, o caminho entregue ao core saía de um `static` dentro de
## `_on_environment` — congelado na primeira chamada do processo e compartilhado
## por todas as instâncias. Um `set_system_dir` posterior não tinha efeito
## nenhum, e o sintoma no headset seria "BIOS não encontrada" com o arquivo
## exatamente onde deveria estar. Medido antes da correção: dois hosts apontados
## para pastas diferentes recebiam **os dois** a primeira.
##
## Aqui se confere o que dá para conferir sem carregar core: que o valor é por
## instância e sobrevive ao setter. Que ele chega ao core é o que a linha
## "libretrogd: BIOS/firmware em ..." mostra no log a cada carga.
func _testar_diretorio_de_sistema() -> void:
	var h1 := LibretroHost.new()
	var h2 := LibretroHost.new()

	_conferir(not String(h1.get_system_dir()).is_empty(),
			"host novo já vem com um diretório de sistema (%s)" % h1.get_system_dir())

	h1.set_system_dir("/tmp/qr_sys_um")
	h2.set_system_dir("/tmp/qr_sys_dois")
	_conferir(String(h1.get_system_dir()) == "/tmp/qr_sys_um",
			"set_system_dir vale no host 1")
	_conferir(String(h2.get_system_dir()) == "/tmp/qr_sys_dois",
			"e o host 2 não herda o do host 1 (deu «%s»)" % h2.get_system_dir())

	# `Armazenamento` decide o caminho por plataforma: fora do Android devolve ""
	# e o padrão `user://` do host permanece, que no desktop é alcançável.
	var esperado_android := "/sdcard/QuestRetro/system"
	_conferir(Armazenamento.BASE.path_join(Armazenamento.SUB_SYSTEM) == esperado_android,
			"a pasta de BIOS do Quest é %s" % esperado_android)
	# Comparar as constantes, e não `sistema()`/`cores()`: fora do Android as duas
	# devolvem "" e seriam iguais — o que reprovaria no desktop uma coisa que está
	# certa. O que importa aqui é que as subpastas sejam distintas.
	_conferir(Armazenamento.SUB_SYSTEM != Armazenamento.SUB_CORES,
			"BIOS e cores não caem na mesma subpasta")


## Toda aba declarada existe, tem botão e abre.
##
## Existe porque acrescentar a página "Cores" quebrou `mostrar()` sem reprovar
## nada: a sidebar tinha uma lista escrita à mão, separada do registro de
## páginas, e a página nova entrou só numa delas. O sintoma era `SCRIPT ERROR:
## Invalid access to property or key 'Cores'` no log — e "TUDO OK" no fim, porque
## uma página que não abre também não é exercitada por teste nenhum.
##
## É o buraco que o piso de conferências sozinho não tapa: o número não cai
## quando a página nova nunca chegou a ter asserções.
func _testar_abas_completas(cfg: ConfigEmu, emu: EmuCore) -> void:
	var menu := MenuRaiz.new(cfg, emu)
	add_child(menu)

	for aba: String in MenuRaiz.ABAS:
		_conferir(menu._paginas.has(aba), "a aba '%s' tem página registrada" % aba)
		_conferir(menu._botoes.has(aba), "a aba '%s' tem botão na sidebar" % aba)

	# Abrir cada uma: `mostrar()` percorre as duas coleções de uma vez, então é
	# aqui que uma discordância entre elas estoura.
	for aba: String in MenuRaiz.ABAS:
		menu.mostrar(aba)
		_conferir(_pagina_visivel(menu) == aba, "mostrar('%s') deixa ela visível" % aba)

	menu.queue_free()


## O baixador de cores, sem tocar na rede.
##
## O que se confere é o que quebra em silêncio: a URL é do buildbot **Android**,
## e montá-la com o nome da plataforma corrente daria 404 no desktop e passaria
## despercebido no aparelho, onde os dois nomes coincidem. Foi assim que o erro
## apareceu — rodando este teste, antes de qualquer download.
func _testar_baixador_de_cores() -> void:
	for sistema: String in EmuCore.CORES:
		var url := BaixadorCores.url_do_core(sistema)
		_conferir(url.begins_with("https://"), "%s: URL é https (%s)" % [sistema, url])
		_conferir(url.ends_with("_android.so.zip"),
				"%s: URL pede o binário de Android, não o de desktop" % sistema)
		_conferir(not url.contains("//nightly") and not url.contains("/.zip"),
				"%s: URL sem segmento vazio" % sistema)
		_conferir(BaixadorCores.LICENCAS.has(sistema),
				"%s: a licença aparece antes de baixar" % sistema)

	# Zip que não traz o `.so` não pode gravar nada — nem parcial.
	var dir := OS.get_user_data_dir()
	var zip_ruim := dir.path_join("t_semso.zip")
	var f := FileAccess.open(zip_ruim, FileAccess.WRITE)
	f.store_string("isto definitivamente não é um zip")
	f.close()
	var destino := dir.path_join("t_core.so")
	var erro := BaixadorCores.extrair(zip_ruim, "qualquer_libretro_android.so", destino)
	_conferir(not erro.is_empty(), "zip inválido é recusado com mensagem (%s)" % erro)
	_conferir(not FileAccess.file_exists(destino),
			"e não deixa core nenhum no destino")
	_conferir(not FileAccess.file_exists(destino + BaixadorCores.SUFIXO_PARCIAL),
			"nem sobra arquivo parcial")
	DirAccess.remove_absolute(zip_ruim)


## A página Cores durante e depois de um download, sem rede: os sinais do baixador
## são chamados à mão.
func _testar_pagina_cores() -> void:
	var pag := PagCores.new()
	add_child(pag)
	await get_tree().process_frame

	# O progresso aqui é escrito à mão; ligado, o baixador escreveria "0 KB" por cima.
	pag._baixador.set_process(false)
	pag._baixador._sistema = "snes"
	pag._andamento["snes"] = "…"
	pag._montar_lista()
	await get_tree().process_frame
	var rotulo: Label = pag._rotulos["snes"]
	var parar: Button = null
	for no in rotulo.get_parent().get_children():
		if no is Button:
			parar = no

	for pct in [10, 40, 70]:
		pag._ao_progredir("snes", pct, 100)
		await get_tree().process_frame
	_conferir(is_instance_valid(parar) and parar.is_inside_tree(),
			"o botão Parar sobrevive ao progresso")
	_conferir(is_instance_valid(rotulo) and rotulo.text.contains("70"), "e a porcentagem anda")
	if is_instance_valid(parar):
		parar.pressed.emit()
	_conferir(not pag._baixador.ocupado(), "Parar interrompe o download")
	_conferir(pag._recado.visible and pag._recado.text.contains(tr("BAIXADOR_CANCELADO")),
			"e a página diz que parou")

	pag._ao_falhar("snes", "sem internet")
	_conferir(pag._recado.visible and pag._recado.text.contains("sem internet"),
			"o erro do download fica na tela")
	pag._ao_concluir("snes", "x.so")
	var pronto := tr("CORES_PRONTO") % NavegadorRoms.nome_sistema("snes")
	_conferir(pag._recado.text == pronto, "e o sucesso também")
	pag.atualizar()
	_conferir(pag._recado.visible and pag._recado.text == pronto, "inclusive ao reabrir o menu")
	_conferir(not pag._aviso.text.is_empty(), "sem tomar o lugar do aviso de licença")

	pag.queue_free()
	await get_tree().process_frame


## O CSV de tradução está completo e sem repetição.
##
## Pega o caso comum de quem acrescenta texto: criar a chave, traduzir para uma
## língua e esquecer da outra. Sem isto, a coluna vazia vira a **chave crua**
## desenhada na tela, e só se descobre dentro do headset.
func _testar_csv_de_traducao() -> void:
	var f := FileAccess.open(CSV_TRADUCAO, FileAccess.READ)
	if f == null:
		_conferir(false, "achei %s" % CSV_TRADUCAO)
		return

	var cabecalho := f.get_csv_line()
	_conferir(cabecalho.size() >= 3 and cabecalho[0] == "keys",
			"o CSV começa com a coluna 'keys' e tem ao menos dois idiomas (%s)" % [cabecalho])

	var vistas := {}
	var sem_traducao: Array[String] = []
	var duplicadas: Array[String] = []
	var total := 0
	while not f.eof_reached():
		var linha := f.get_csv_line()
		if linha.size() < 2 or linha[0].is_empty():
			continue
		total += 1
		if vistas.has(linha[0]):
			duplicadas.append(linha[0])
		vistas[linha[0]] = true
		for i in range(1, cabecalho.size()):
			if i >= linha.size() or linha[i].strip_edges().is_empty():
				sem_traducao.append("%s/%s" % [linha[0], cabecalho[i]])
	f.close()

	_conferir(total > 100, "o CSV tem as strings da interface (%d chaves)" % total)
	_conferir(sem_traducao.is_empty(), "toda chave está traduzida em todos os idiomas%s"
			% ("" if sem_traducao.is_empty() else " — faltam: %s" % [sem_traducao.slice(0, 5)]))
	_conferir(duplicadas.is_empty(), "nenhuma chave repetida%s"
			% ("" if duplicadas.is_empty() else " — repetidas: %s" % [duplicadas.slice(0, 5)]))


## Nenhum texto desenhado pode **parecer uma chave**.
##
## É o teste que pega a chave que ficou sem entrada no CSV: ela não dá erro
## nenhum: o Godot desenha a própria chave, e o sintoma é `CORES_BAIXAR` escrito
## no botão dentro do headset. Percorre as páginas montadas de verdade, então
## cobre também o texto que só existe depois de um `atualizar()`.
func _testar_sem_chave_na_tela(cfg: ConfigEmu, emu: EmuCore) -> void:
	var menu := MenuRaiz.new(cfg, emu)
	add_child(menu)

	var cruas: Array[String] = []
	for aba: String in MenuRaiz.ABAS:
		menu.mostrar(aba)
		_coletar_chaves_cruas(menu._paginas[aba], cruas)
	_coletar_chaves_cruas(menu, cruas)

	_conferir(cruas.is_empty(), "nenhuma chave de tradução aparece crua na tela%s"
			% ("" if cruas.is_empty() else " — apareceram: %s" % [cruas.slice(0, 6)]))
	menu.queue_free()


## Texto que casa com o formato de chave (MAIÚSCULAS_COM_SUBLINHADO) e **não**
## tem tradução. A segunda condição importa: "ROMs" e "TV" são texto legítimo, e
## chave que traduz para ela mesma (como `MENU_ROMS`) já foi resolvida.
func _coletar_chaves_cruas(no: Node, fora: Array[String]) -> void:
	var texto := ""
	if no is Label:
		texto = (no as Label).text
	elif no is Button:
		texto = (no as Button).text
	if not texto.is_empty() and texto == texto.to_upper() and texto.contains("_") \
			and TranslationServer.translate(texto) == texto:
		fora.append(texto)
	for filho in no.get_children():
		_coletar_chaves_cruas(filho, fora)


## Corpo mais próximo **não** rouba o laser do menu.
##
## O `_testar_oclusao` acima mede desenho: o painel aparece por cima. Este mede
## alcance, que é outra coisa e faltava — um menu visível mas não clicável é tão
## inútil quanto um tapado.
##
## O caso real: a **tela de baixo do DS** fica a 1,15 m e o painel abre a 1,6 m,
## então ela ficava na frente e o raio parava nela. A mira sumia e o menu não
## respondia — e a página que mexe na posição daquela tela era justamente uma das
## inalcançáveis. Camada própria para o painel é o que conserta, e é o análogo do
## `no_depth_test` que resolveu o lado visual.
func _testar_alcance_com_barreira(cfg: ConfigEmu, emu: EmuCore) -> void:
	var vp := SubViewport.new()
	vp.size = Vector2i(64, 64)
	vp.own_world_3d = true
	add_child(vp)

	var painel := PainelMenu.new(cfg, emu)
	vp.add_child(painel)
	painel.global_position = Vector3(0, 1.4, -1.6)

	# Uma barreira na camada padrão, mais perto que o painel: é o papel que a tela
	# de baixo do DS fazia.
	var barreira := StaticBody3D.new()
	var forma := CollisionShape3D.new()
	var caixa := BoxShape3D.new()
	caixa.size = Vector3(4, 3, 0.02)
	forma.shape = caixa
	barreira.add_child(forma)
	barreira.position = Vector3(0, 1.4, -1.15)
	vp.add_child(barreira)

	var raio := RayCast3D.new()
	raio.target_position = Vector3(0, 0, -5.0)
	raio.collide_with_areas = false
	raio.collision_mask = PainelMenu.CAMADA_PAINEL
	raio.position = Vector3(0, 1.4, 0)
	vp.add_child(raio)
	# Corpo recém-adicionado só entra no espaço físico no próximo tique: sem
	# esperar, o raycast responde "não acertei nada" e o teste mediria o atraso do
	# motor em vez da camada de colisão.
	await get_tree().physics_frame
	await get_tree().physics_frame
	raio.force_raycast_update()

	_conferir(PainelMenu.CAMADA_PAINEL != 1,
			"o painel não está na camada padrão (está na %d)" % PainelMenu.CAMADA_PAINEL)
	_conferir(raio.is_colliding(), "o laser do menu alcança algo com a barreira na frente")
	var acertou_painel := raio.is_colliding() \
			and (raio.get_collider() as Node).is_ancestor_of(painel) == false \
			and painel.is_ancestor_of(raio.get_collider() as Node)
	_conferir(acertou_painel, "e o que ele acerta é o painel, não a barreira")

	vp.queue_free()


## O fundo vidro do menu: segue a preferência, recorta o DS e, sem jogo, vira
## translucidez.
##
## Roda com uma textura falsa no lugar do frame, porque o CI não tem ROM e é
## justamente o caso "ligado com jogo" que precisa ser exercitado. Os PNGs
## `ui_vidro.png` e `ui_vidro_sem_jogo.png` são para olhar o efeito sem headset.
func _testar_vidro(cfg: ConfigEmu, emu: EmuCore) -> void:
	var tex_antes := emu.texture
	var sistema_antes := emu.sistema

	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.9, 0.5, 0.1))
	img.fill_rect(Rect2i(0, 0, 4, 8), Color(0.1, 0.4, 0.9))
	emu.texture = ImageTexture.create_from_image(img)
	emu.sistema = "snes"
	cfg.definir("video/painel_vidro", false)

	var vp := SubViewport.new()
	vp.size = TemaVR.PAINEL
	vp.transparent_bg = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var menu := MenuRaiz.new(cfg, emu)
	vp.add_child(menu)
	menu.mostrar("MENU_VIDEO")

	_conferir(not menu.vidro_visivel(), "vidro desligado por padrão não aparece")
	_conferir(menu._fundo_sb.bg_color.a == 1.0, "sem vidro o fundo do menu é opaco")

	cfg.definir("video/painel_vidro", true)
	menu._atualizar_vidro()
	_conferir(menu.vidro_visivel(), "vidro ligado com jogo aparece")
	_conferir(menu._fundo_sb.bg_color.a == 0.0, "com jogo o véu sai do shader, não do StyleBox")
	var mat := menu._vidro.material as ShaderMaterial
	_conferir(mat.get_shader_parameter("uv_escala") == Vector2.ONE, "fora do DS o vidro usa a imagem inteira")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	_salvar(vp, "vidro")

	emu.sistema = "nds"
	menu._atualizar_vidro()
	_conferir(mat.get_shader_parameter("uv_escala") == Vector2(1.0, 0.5),
			"no DS o vidro recorta só a tela de cima")

	emu.texture = null
	menu._atualizar_vidro()
	_conferir(not menu.vidro_visivel(), "sem jogo não há o que borrar")
	_conferir(is_equal_approx(menu._fundo_sb.bg_color.a, MenuRaiz.VIDRO_SEM_JOGO),
			"sem jogo o vidro vira fundo translúcido")
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	_salvar(vp, "vidro_sem_jogo")

	# Desligar **sem jogo**: a textura não muda (nula dos dois lados), e é só a
	# preferência que diz que o fundo tem de voltar a ser opaco.
	cfg.definir("video/painel_vidro", false)
	menu._atualizar_vidro()
	_conferir(menu._fundo_sb.bg_color.a == 1.0, "desligar sem jogo devolve o fundo opaco")

	emu.texture = ImageTexture.create_from_image(img)
	menu._atualizar_vidro()
	_conferir(not menu.vidro_visivel(), "com o vidro desligado, jogo novo não liga ele")

	vp.queue_free()
	emu.texture = tex_antes
	emu.sistema = sistema_antes
	cfg.definir("video/painel_vidro", ConfigEmu.PADROES["video/painel_vidro"])


func _conferir(condicao: bool, descricao: String) -> void:
	_feitas += 1
	if condicao:
		print("  ok   ", descricao)
	else:
		print("  FALHA ", descricao)
		_falhas += 1


func _sem_acento(s: String) -> String:
	return s.to_lower().replace("í", "i").replace("á", "a")


func _arg(nome: String, padrao: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size() - 1):
		if args[i] == nome:
			return args[i + 1]
	return padrao
