class_name RomCompactada
extends RefCounted
## Tira a ROM de SNES de dentro do `.zip` antes de ela chegar ao core.
##
## O host entrega ao core os bytes do arquivo como estão, e o snes9x aceita os
## bytes do zip sem reclamar: o jogo "abre" corrompido, sem erro nenhum.

## Guarda só a última ROM extraída.
const PASTA := "user://rom_extraida"


## Caminho que o core deve abrir: o próprio `rom`, se não for zip, ou a cópia
## extraída. Devolve "" quando o zip não abre, não traz ROM ou não coube no disco.
##
## Quem chama continua usando o caminho do **zip** como identidade do jogo: é dele
## que saem o nome do `.srm`, dos slots e do perfil.
static func caminho_real(rom: String) -> String:
	if rom.get_extension().to_lower() != "zip":
		return rom

	var z := ZIPReader.new()
	if z.open(rom) != OK:
		return ""
	var interno := rom_dentro(z)
	var dados := z.read_file(interno) if not interno.is_empty() else PackedByteArray()
	z.close()
	if dados.is_empty():
		return ""

	DirAccess.make_dir_recursive_absolute(PASTA)
	for velho: String in DirAccess.get_files_at(PASTA):
		DirAccess.remove_absolute(PASTA.path_join(velho))
	# Nome fixo: o que está escrito dentro do zip não decide onde se grava.
	var destino := PASTA.path_join("rom." + interno.get_extension().to_lower())
	return destino if Gravacao.gravar(destino, dados) == OK else ""


## A primeira ROM de SNES do zip, ou "". Só de SNES: o mupen não abre ROM de N64
## compactada, e listar um zip de `.z64` daria linha na lista e erro ao carregar.
static func rom_dentro(z: ZIPReader) -> String:
	for interno: String in z.get_files():
		var ext := interno.get_extension().to_lower()
		# `zip` também mapeia para "snes"; sem excluí-lo, um zip de zips passaria.
		# E o `._jogo.sfc` é metadado que o macOS põe no zip, não ROM.
		if ext != "zip" and not interno.get_file().begins_with("._") \
				and NavegadorRoms.SISTEMAS.get(ext, "") == "snes":
			return interno
	return ""
