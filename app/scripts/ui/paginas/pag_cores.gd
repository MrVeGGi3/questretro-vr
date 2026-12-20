class_name PagCores
extends PagBase
## Onde a pessoa vê quais cores tem e busca os que faltam, sem PC nenhum.
##
## É a página que fecha o buraco do modelo "o usuário fornece o core": até aqui,
## fornecer significava ligar o headset num computador e arrastar um `.so` — ou
## seja, o app **não se bastava**, e quem só tem o Quest não jogava nada.
##
## Uma linha por sistema conhecido, e a lista sai de `EmuCore.CORES` — console
## novo aparece aqui sozinho, sem ninguém lembrar de acrescentá-lo.
##
## **A licença fica visível antes do botão**, e isso não é enfeite: é o que
## sustenta a leitura de que baixar não é redistribuir (ver `BaixadorCores`).
## Ninguém traz um core para dentro do aparelho sem saber sob que termos ele vem.

var _baixador: BaixadorCores
var _lista: VBoxContainer
var _aviso: Label
## O resultado da última ação. Separado do `_aviso` porque aquele fala da licença e
## precisa continuar visível antes de cada download.
var _recado: Label
var _banner: Control
## Estado por sistema, só para a linha saber o que desenhar enquanto baixa.
var _andamento := {}
## Rótulo de progresso de cada linha em download, para o texto mudar sem refazer a
## linha: recriada a cada quadro, ela levava junto o botão "Parar" no meio do clique.
var _rotulos := {}


func _init() -> void:
	super("MENU_CORES")

	_baixador = BaixadorCores.new()
	add_child(_baixador)
	_baixador.concluido.connect(_ao_concluir)
	_baixador.falhou.connect(_ao_falhar)
	_baixador.progresso.connect(_ao_progredir)

	_banner = _banner_permissao()
	conteudo.add_child(_banner)

	_aviso = WidgetsVR.mono("", TemaVR.DIM)
	_aviso.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	conteudo.add_child(_aviso)

	_recado = Label.new()
	_recado.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_recado.visible = false
	conteudo.add_child(_recado)

	_lista = VBoxContainer.new()
	_lista.add_theme_constant_override("separation", 10)
	_lista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	conteudo.add_child(_lista)

	# Fora do Android `cores()` é "", e concatenar daria um "/" solto no rodapé —
	# que parece caminho raiz e não é caminho nenhum.
	var pasta := Armazenamento.cores()
	rodape.add_child(WidgetsVR.mono(pasta + "/" if not pasta.is_empty() else "res://cores/"))
	rodape.add_child(espacador())

	atualizar()


## Rechamada sempre que o menu abre: um core pode ter sido copiado à mão desde a
## última vez, e a página não pode contradizer a pasta.
func atualizar() -> void:
	_limpar_lista()

	if not Armazenamento.ativo():
		# No desktop os cores vêm por `res://cores` e o fluxo de desenvolvimento já
		# os põe lá (ver "Baixar os cores" no README). Baixar aqui só confundiria:
		# o buildbot publica binário de Android, que não roda nesta máquina.
		_aviso.text = "CORES_FORA_DO_HEADSET"
		return

	_banner.visible = not NavegadorRoms.tem_permissao()

	_aviso.text = "CORES_AVISO"
	_montar_lista()


func _limpar_lista() -> void:
	_rotulos.clear()
	for filho in _lista.get_children():
		filho.queue_free()


func _montar_lista() -> void:
	_limpar_lista()
	for sistema: String in EmuCore.CORES:
		_lista.add_child(_linha(sistema))


## Fica na tela até a próxima ação: um download pode terminar com o menu fechado.
func _dizer(msg: String) -> void:
	_recado.text = msg
	_recado.visible = not msg.is_empty()


## Avisa **antes** de a pessoa tentar, e não depois de falhar.
##
## Sem a permissão de armazenamento o download morre ao abrir o arquivo de
## destino, e o Godot devolve só `RESULT_DOWNLOAD_FILE_CANT_OPEN` — que vira uma
## mensagem sobre um erro já acontecido, quando o problema era evitável e a
## solução fica a dois toques daqui.
##
## A permissão some ao desinstalar o app, e as pastas em `/sdcard` **não** somem:
## quem reinstala encontra os cores no lugar e o acesso a eles revogado, que é o
## estado mais confuso possível se ninguém avisar.
func _banner_permissao() -> Control:
	var caixa := PanelContainer.new()
	caixa.add_theme_stylebox_override("panel",
			TemaVR.caixa(Color(TemaVR.BTN_B, 0.12), TemaVR.RAIO, Color(TemaVR.BTN_B, 0.45)))

	var linha := HBoxContainer.new()
	linha.add_theme_constant_override("separation", 16)

	var glifo := Label.new()
	glifo.text = "△"
	glifo.add_theme_color_override("font_color", TemaVR.BTN_B)
	linha.add_child(glifo)

	var txt := Label.new()
	txt.text = "CORES_BANNER_PERMISSAO"
	txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	txt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	linha.add_child(txt)

	var bt := WidgetsVR.botao("COMUM_PERMITIR_ACESSO", true)
	bt.custom_minimum_size.x = 0
	bt.pressed.connect(func() -> void:
		NavegadorRoms.pedir_permissao()
		# Sai do app para os Ajustes do Android; ao voltar, `ao_abrir()` relê o
		# estado e o banner some sozinho.
		bt.text = "COMUM_LIGUE_AJUSTES"
	)
	linha.add_child(bt)

	caixa.add_child(linha)
	caixa.visible = false
	return caixa


func _linha(sistema: String) -> Control:
	var caixa := VBoxContainer.new()
	caixa.add_theme_constant_override("separation", 2)

	var topo := HBoxContainer.new()
	topo.add_theme_constant_override("separation", 12)
	caixa.add_child(topo)

	var titulo := Label.new()
	titulo.text = NavegadorRoms.nome_sistema(sistema)
	titulo.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	topo.add_child(titulo)

	var caminho := Armazenamento.procurar_core(BaixadorCores.nome_baixavel(sistema))
	var presente := not caminho.is_empty()

	if _andamento.has(sistema):
		var rotulo := WidgetsVR.mono(_andamento[sistema])
		_rotulos[sistema] = rotulo
		topo.add_child(rotulo)
		var bt_cancelar := WidgetsVR.botao("CORES_PARAR")
		bt_cancelar.custom_minimum_size.x = 0
		bt_cancelar.pressed.connect(_baixador.cancelar)
		topo.add_child(bt_cancelar)
	elif presente:
		topo.add_child(WidgetsVR.chip("CORES_NO_APARELHO", TemaVR.ACCENT))
		var bt_remover := WidgetsVR.botao("CORES_REMOVER")
		bt_remover.custom_minimum_size.x = 0
		bt_remover.pressed.connect(_remover.bind(sistema, caminho))
		topo.add_child(bt_remover)
	else:
		var bt := WidgetsVR.botao("CORES_BAIXAR", true)
		bt.custom_minimum_size.x = 0
		# Desabilitado sem permissão: o download falharia ao abrir o arquivo de
		# destino, e um botão que aceita o clique para depois dizer que não podia
		# é pior do que um botão que se anuncia indisponível. O banner acima
		# explica o que fazer.
		bt.disabled = not NavegadorRoms.tem_permissao()
		# `ocupado()` é conferido no clique, e não aqui, porque a página não é
		# redesenhada a cada byte: o botão existe desde antes de o download começar.
		bt.pressed.connect(_baixar.bind(sistema))
		topo.add_child(bt)

	# Nome do arquivo e licença ficam **sempre** visíveis, inclusive depois de
	# baixado: quem for reportar um problema precisa saber qual binário tem, e quem
	# for redistribuir o aparelho precisa saber sob que termos aquilo entrou.
	var rodape_linha := WidgetsVR.mono("%s — %s" % [
		BaixadorCores.nome_baixavel(sistema),
		tr(BaixadorCores.LICENCAS.get(sistema, "CORES_LICENCA_OUTRA")),
	])
	rodape_linha.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	caixa.add_child(rodape_linha)

	return caixa


func _baixar(sistema: String) -> void:
	if _baixador.ocupado():
		_dizer("CORES_UM_POR_VEZ")
		return
	_dizer("")
	_andamento[sistema] = tr("CORES_INICIANDO")
	_baixador.baixar(sistema)
	atualizar()


func _remover(sistema: String, caminho: String) -> void:
	_dizer("")
	DirAccess.remove_absolute(caminho)
	print("Cores: removido %s (%s)" % [caminho.get_file(), sistema])
	atualizar()


func _ao_progredir(sistema: String, recebido: int, total: int) -> void:
	# Sem Content-Length não dá para mostrar porcentagem, e inventar uma seria
	# pior: mostra o que se sabe, que é quanto já veio.
	if total > 0:
		_andamento[sistema] = tr("CORES_PROGRESSO_PCT") % int(float(recebido) * 100.0 / float(total))
	else:
		_andamento[sistema] = tr("CORES_PROGRESSO_KB") % int(recebido / 1024.0)
	if _rotulos.has(sistema):
		(_rotulos[sistema] as Label).text = _andamento[sistema]


func _ao_concluir(sistema: String, caminho: String) -> void:
	_andamento.erase(sistema)
	print("Cores: %s baixado (%s)" % [sistema, caminho])
	_dizer(tr("CORES_PRONTO") % NavegadorRoms.nome_sistema(sistema))
	atualizar()


func _ao_falhar(sistema: String, msg: String) -> void:
	_andamento.erase(sistema)
	push_warning("Cores: %s falhou — %s" % [sistema, msg])
	_dizer("%s: %s" % [NavegadorRoms.nome_sistema(sistema), msg])
	atualizar()
