class_name MigracaoSaves
extends RefCounted
## Traz para a pasta do console o que versões antigas gravavam solto.
##
## Até a v0.1.1 o id do jogo era só o nome do arquivo, então "Aladdin (USA).sfc" e
## "Aladdin (USA).md" dividiam `.srm`, slots e perfil. Hoje o id leva o console
## (`snes/Aladdin (USA)`), e os arquivos ficam em subpastas.
##
## **Copia, não move.** Com dois jogos de mesmo nome não há como saber de quem é o
## arquivo solto, e mover o daria ao primeiro que abrisse. Copiando, cada um recebe
## o seu, e o original fica como cópia de segurança.

## Quantos slots as versões antigas ofereciam.
const SLOTS_ANTIGOS := 4

## Registra que a cópia já foi feita. Sem isto, apagar um slot ou um perfil não
## valeria: o arquivo antigo voltaria na abertura seguinte do jogo.
const MARCA := "%s/%s.migrado"


## `antigo` é o id sem console; `novo`, o de `EmuCore.id_rom()`. Nunca escreve por
## cima de arquivo que já exista no lugar novo.
static func trazer(antigo: String, novo: String) -> void:
	var marca := MARCA % [EmuCore.PASTA_SAVES, novo]
	if antigo == novo or FileAccess.file_exists(marca):
		return

	var achou := false
	var falhou := false
	for modelo: String in _modelos():
		var de := modelo % antigo
		var para := modelo % novo
		if not FileAccess.file_exists(de):
			continue
		achou = true
		if not FileAccess.file_exists(para) and not _copiar(de, para):
			falhou = true
			push_error("MigracaoSaves: não consegui copiar %s para %s" % [de, para])

	# Com falha, fica sem marca e tenta de novo na próxima abertura.
	if achou and not falhou:
		DirAccess.make_dir_recursive_absolute(marca.get_base_dir())
		Gravacao.escrever(marca, PackedByteArray())
		print("MigracaoSaves: arquivos de %s copiados para %s" % [antigo, novo])


static func _modelos() -> Array[String]:
	var fora: Array[String] = [
		EmuCore.PASTA_SAVES + "/%s.srm",
		ConfigEmu.PASTA_PERFIS + "/%s.cfg",
	]
	for pasta: String in [EmuCore.PASTA_ESTADOS, EmuCore.PASTA_LIXEIRA]:
		for slot in range(1, SLOTS_ANTIGOS + 1):
			for ext: String in ["state", "png"]:
				fora.append("%s/%%s_%d.%s" % [pasta, slot, ext])
	return fora


static func _copiar(de: String, para: String) -> bool:
	var f := FileAccess.open(de, FileAccess.READ)
	if f == null:
		return false
	var dados := f.get_buffer(f.get_length())
	if dados.size() != f.get_length():
		return false
	DirAccess.make_dir_recursive_absolute(para.get_base_dir())
	return Gravacao.gravar(para, dados) == OK
