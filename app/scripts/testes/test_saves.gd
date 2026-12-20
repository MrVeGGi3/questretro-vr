extends Node
## Prova que gravar não destrói o que já estava gravado, e que a bateria do Mega
## Drive atravessa sessões. Não precisa de ROM: o cartucho é montado aqui.
##
##   godot --headless --xr-mode off --path app res://cenas/test_saves.tscn
##
## A parte do Mega Drive precisa do core, em `app/cores/` ou por `-- --core
## /caminho/genesis_plus_gx_libretro.so`. Sem ele, ela é **pulada**, e o teste diz.

const PASTA := "user://teste_saves"
const ROM := PASTA + "/teste_saves_cartucho.md"

var _falhas := 0


func _ready() -> void:
	_apagar_pasta(PASTA)
	DirAccess.make_dir_recursive_absolute(PASTA)

	_gravar_troca_o_conteudo()
	_falha_preserva_o_anterior()
	_copia_nao_apaga_copia()
	_config_ilegivel_e_guardada()
	_mesmo_nome_nao_divide_arquivos()
	_migracao_copia_uma_vez()
	_mega_drive_atravessa_sessoes()
	_segundo_core_e_recusado()

	_apagar_pasta(PASTA)
	print("=== %s ===" % ("TUDO OK" if _falhas == 0 else "%d FALHA(S)" % _falhas))
	get_tree().quit(1 if _falhas > 0 else 0)


# ---------------------------------------------------------------------------
# Gravação
# ---------------------------------------------------------------------------

func _gravar_troca_o_conteudo() -> void:
	var alvo := PASTA + "/troca.bin"
	_checar(Gravacao.gravar(alvo, "antigo".to_utf8_buffer()) == OK, "grava arquivo novo")
	_checar(Gravacao.gravar(alvo, "novo".to_utf8_buffer()) == OK, "grava por cima")
	_checar(FileAccess.get_file_as_string(alvo) == "novo", "e fica o conteúdo novo")
	_checar(not FileAccess.file_exists(alvo + ".tmp"), "sem deixar temporário")


## Uma pasta no lugar do temporário faz a escrita falhar sem precisar de disco
## cheio. O que importa é o arquivo anterior sair ileso.
func _falha_preserva_o_anterior() -> void:
	var alvo := PASTA + "/falha.bin"
	Gravacao.gravar(alvo, "antigo".to_utf8_buffer())
	DirAccess.make_dir_absolute(alvo + ".tmp")
	_checar(Gravacao.gravar(alvo, "novo".to_utf8_buffer()) != OK, "falha de escrita é relatada")
	_checar(FileAccess.get_file_as_string(alvo) == "antigo", "e o arquivo anterior fica intacto")


func _copia_nao_apaga_copia() -> void:
	var alvo := PASTA + "/copia.bin"
	var primeira := Gravacao.nome_de_copia(alvo)
	Gravacao.escrever(primeira, "x".to_utf8_buffer())
	_checar(Gravacao.nome_de_copia(alvo) != primeira, "a segunda cópia não usa o nome da primeira")


## Só onde não há configuração (CI, `XDG_DATA_HOME` temporário): o caminho é fixo,
## e o teste não pode mexer na de quem desenvolve.
func _config_ilegivel_e_guardada() -> void:
	var alvo := ConfigEmu.ARQUIVO
	var copia := alvo + ".bak"
	if FileAccess.file_exists(alvo) or FileAccess.file_exists(copia):
		print("  PULADO configuração ilegível: já existe uma em %s" % alvo)
		return
	var lixo := "[video\naspecto = "
	Gravacao.escrever(alvo, lixo.to_utf8_buffer())
	var cfg := ConfigEmu.new()
	cfg.carregar()
	_checar(FileAccess.get_file_as_string(copia) == lixo, "configuração ilegível é guardada")
	_checar(not FileAccess.file_exists(alvo), "e sai do caminho da próxima gravação")
	cfg.free()
	DirAccess.remove_absolute(copia)


# ---------------------------------------------------------------------------
# Um jogo, um conjunto de arquivos
# ---------------------------------------------------------------------------

func _mesmo_nome_nao_divide_arquivos() -> void:
	var a := EmuCore.new()
	var b := EmuCore.new()
	a.rom_atual = "/roms/Aladdin (USA).sfc"
	b.rom_atual = "/roms/Aladdin (USA).md"
	_checar(a.caminho_sram() != b.caminho_sram(), "mesmo nome em dois consoles: .srm separados")
	_checar(a.caminho_estado(1) != b.caminho_estado(1), "e slots separados")
	b.rom_atual = "/outra/pasta/Aladdin (USA).sfc"
	_checar(a.id_rom() == b.id_rom(), "mover a ROM de pasta não troca o save")
	a.free()
	b.free()


## O nome é só deste teste, então roda na pasta real sem encostar em save alheio.
func _migracao_copia_uma_vez() -> void:
	const JOGO := "teste_saves_migracao"
	var antigos: Array[String] = []
	var snes: Array[String] = []
	var mega: Array[String] = []
	for modelo: String in ["user://saves/%s.srm", "user://states/%s_1.state",
			"user://states/%s_4.png", "user://states/lixeira/%s_2.state", "user://perfis/%s.cfg"]:
		antigos.append(modelo % JOGO)
		snes.append(modelo % ("snes/" + JOGO))
		mega.append(modelo % ("megadrive/" + JOGO))
	for caminho in antigos:
		DirAccess.make_dir_recursive_absolute(caminho.get_base_dir())
		Gravacao.escrever(caminho, caminho.to_utf8_buffer())
	# Um save novo já no lugar: é mais recente, e a migração não manda nele.
	DirAccess.make_dir_recursive_absolute(snes[0].get_base_dir())
	Gravacao.escrever(snes[0], "recente".to_utf8_buffer())

	MigracaoSaves.trazer(JOGO, "snes/" + JOGO)
	MigracaoSaves.trazer(JOGO, "megadrive/" + JOGO)
	_checar(FileAccess.get_file_as_string(snes[0]) == "recente", "migrar não pisa em save novo")
	var certos := true
	for i in antigos.size():
		certos = certos and FileAccess.file_exists(antigos[i])
		certos = certos and FileAccess.get_file_as_string(mega[i]) == antigos[i]
		certos = certos and (i == 0 or FileAccess.get_file_as_string(snes[i]) == antigos[i])
	_checar(certos, "os dois consoles recebem a cópia, e os originais ficam")

	DirAccess.remove_absolute(snes[1])
	MigracaoSaves.trazer(JOGO, "snes/" + JOGO)
	_checar(not FileAccess.file_exists(snes[1]), "slot apagado depois não ressuscita")

	for caminho: String in antigos + snes + mega:
		DirAccess.remove_absolute(caminho)
	for sis: String in ["snes", "megadrive"]:
		DirAccess.remove_absolute("user://saves/%s/%s.migrado" % [sis, JOGO])


# ---------------------------------------------------------------------------
# Mega Drive
# ---------------------------------------------------------------------------

## O genesis_plus_gx declara 64 KB de bateria antes do primeiro frame e, depois
## dele, só até o último byte diferente de 0xFF. Quem grava rodando e lê ao abrir
## vê dois tamanhos. O `test_sram` não pega isto porque nunca chama `step()`.
func _mega_drive_atravessa_sessoes() -> void:
	var core := _arg("--core", "")
	if core.is_empty():
		core = EmuCore.CORES["megadrive"]["desktop"]
	if not FileAccess.file_exists(core):
		print("  PULADO Mega Drive: sem core em %s" % core)
		return
	_montar_cartucho()

	var srm := ""
	for sessao in [1, 2, 3]:
		var emu := EmuCore.new()
		add_child(emu)
		if not _checar(emu.iniciar(core, ROM), "sessão %d: abrir o cartucho" % sessao):
			emu.free()
			return
		srm = emu.caminho_sram()
		for i in 30:
			emu.step()
		var viva: PackedByteArray = emu._host.get_memory(LibretroHost.MEMORY_SAVE_RAM)
		_checar(viva.size() >= 4 and viva[3] == sessao,
				"sessão %d: o jogo encontra o save da anterior" % sessao)
		emu.gravar_sram()
		emu.free()

		# O arquivo aparado é o que as versões antigas deixaram em disco, e é
		# também o que o RetroArch grava. Tem de continuar servindo.
		if sessao == 2:
			var f := FileAccess.open(srm, FileAccess.WRITE)
			f.store_buffer(viva)
			f.close()

	_checar(FileAccess.file_exists(srm + ".bak"), "o .srm aparado ganhou cópia antes de ser trocado")
	_checar(not FileAccess.file_exists(srm + ".bak2"), "e só ele: o inteiro não gera cópia")
	_apagar_saves_do_cartucho(srm)


## Dois hosts com o mesmo core dividem as globais da biblioteca: o segundo
## reinicializa o jogo do primeiro, bateria inclusive, e o processo aborta ao
## encerrar com "double free". O `test_ui` com ROM fazia isso e dizia "TUDO OK".
func _segundo_core_e_recusado() -> void:
	var core := _arg("--core", "")
	if core.is_empty():
		core = EmuCore.CORES["megadrive"]["desktop"]
	if not FileAccess.file_exists(core):
		print("  PULADO segundo core: sem core em %s" % core)
		return
	_montar_cartucho()
	core = ProjectSettings.globalize_path(core)

	var a := LibretroHost.new()
	var b := LibretroHost.new()
	_checar(a.load_core(core) and a.load_rom(ROM), "o primeiro host abre o jogo")
	_checar(not b.load_core(core), "o segundo é recusado enquanto o primeiro vive")
	b = null
	a.run_frame()
	_checar(a.is_game_loaded() and a.get_frame() != null, "e o jogo do primeiro segue rodando")
	a.unload()
	var c := LibretroHost.new()
	_checar(c.load_core(core), "descarregado o primeiro, outro host pode carregar")


## Um cartucho de verdade, com o menor programa que se comporta como um jogo que
## salva: procura a marca na bateria, formata se não achar, e soma um ao contador.
func _montar_cartucho() -> void:
	var rom := PackedByteArray()
	rom.resize(128 * 1024)
	_por(rom, 0x000, "00FF0000" + "00000200")          # pilha e início
	for i in range(0x20, 0x80):
		rom[i] = 0xFF
	for par: Array in [[0x100, "SEGA MEGA DRIVE "], [0x1F0, "JUE"], [0x1B0, "RA"]]:
		var texto := (par[1] as String).to_ascii_buffer()
		for i in texto.size():
			rom[par[0] + i] = texto[i]
	_por(rom, 0x1A0, "00000000" + "0001FFFF")          # faixa da ROM
	_por(rom, 0x1B2, "F820" + "00200001" + "00203FFF")  # bateria, bytes ímpares
	_por(rom, 0x200,
			"0C39005300200001"     # cmpi.b #$53, $200001
			+ "6710"               # beq.s  soma
			+ "13FC005300200001"   # move.b #$53, $200001
			+ "13FC000000200003"   # move.b #0, $200003
			+ "523900200003"       # soma: addq.b #1, $200003
			+ "60FE")              # bra.s  *
	var f := FileAccess.open(ROM, FileAccess.WRITE)
	f.store_buffer(rom)
	f.close()


func _por(rom: PackedByteArray, onde: int, hexa: String) -> void:
	var bytes := hexa.hex_decode()
	for i in bytes.size():
		rom[onde + i] = bytes[i]


func _apagar_saves_do_cartucho(srm: String) -> void:
	for nome in DirAccess.get_files_at(srm.get_base_dir()):
		if nome.begins_with(srm.get_file()):
			DirAccess.remove_absolute(srm.get_base_dir().path_join(nome))


# ---------------------------------------------------------------------------
# Apoio
# ---------------------------------------------------------------------------

func _apagar_pasta(pasta: String) -> void:
	if not DirAccess.dir_exists_absolute(pasta):
		return
	for sub in DirAccess.get_directories_at(pasta):
		_apagar_pasta(pasta.path_join(sub))
	for nome in DirAccess.get_files_at(pasta):
		DirAccess.remove_absolute(pasta.path_join(nome))
	DirAccess.remove_absolute(pasta)


func _checar(ok: bool, o_que: String) -> bool:
	if ok:
		print("  ok   %s" % o_que)
	else:
		printerr("  FALHA %s" % o_que)
		_falhas += 1
	return ok


func _arg(nome: String, padrao: String) -> String:
	var args := OS.get_cmdline_user_args()
	for i in range(args.size() - 1):
		if args[i] == nome:
			return args[i + 1]
	return padrao
