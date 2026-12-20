class_name Gravacao
extends RefCounted
## Gravar sem arriscar o que já está gravado.
##
## No Quest o app morre ao tirar o headset, e morrer no meio de uma escrita é
## caso comum. Abrir o arquivo final com `WRITE` já o trunca: dali até o `close`,
## o save antigo não existe mais e o novo ainda não existe.


## Escreve em `caminho` e confere que chegou tudo. Não é atômico: serve para
## temporários. Use `gravar()` para o arquivo que importa.
##
## O tamanho é relido do disco porque o `store_buffer` sozinho não basta: os bytes
## ficam no buffer do processo, e disco cheio só aparece ao descarregá-lo.
static func escrever(caminho: String, dados: PackedByteArray) -> Error:
	var f := FileAccess.open(caminho, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	var ok := f.store_buffer(dados)
	f.close()
	if not ok or _tamanho(caminho) != dados.size():
		return ERR_FILE_CANT_WRITE
	return OK


## Troca o conteúdo de `caminho` por `dados`, inteiro ou nada: em qualquer falha,
## o arquivo anterior continua como estava.
static func gravar(caminho: String, dados: PackedByteArray) -> Error:
	var tmp := caminho + ".tmp"
	var err := escrever(tmp, dados)
	if err == OK:
		err = DirAccess.rename_absolute(tmp, caminho)
	if err != OK and FileAccess.file_exists(tmp):
		DirAccess.remove_absolute(tmp)
	return err


## Nome livre para guardar uma cópia de `caminho` ao lado dele: `.bak`, `.bak2`…
## Nunca devolve um que exista, para uma cópia não apagar a outra.
static func nome_de_copia(caminho: String) -> String:
	var nome := caminho + ".bak"
	var n := 2
	while FileAccess.file_exists(nome):
		nome = "%s.bak%d" % [caminho, n]
		n += 1
	return nome


static func _tamanho(caminho: String) -> int:
	var f := FileAccess.open(caminho, FileAccess.READ)
	return f.get_length() if f != null else -1
