class_name EmuCore
extends Node
## Envolve LibretroHost numa unidade reutilizável: carrega core+ROM, avança um
## frame, mantém uma ImageTexture atualizada e bombeia o áudio. Usado tanto pela
## cena desktop (Fase 0) quanto pela cena VR (Fase 1).

signal iniciado(width: int, height: int, fps: float)
## O quadro mudou de tamanho. Vem com o primeiro de cada jogo: o `iniciado` sai antes
## dele, quando ainda não há tamanho nenhum.
signal quadro_mudou(width: int, height: int)
signal falhou(msg: String)

## Bus próprio para o áudio do emulador: o volume do menu mexe aqui, e não no
## Master, para não silenciar junto sons de interface que venham depois.
const BUS_AUDIO := "Emu"
const PASTA_ESTADOS := "user://states"
## Onde um estado apagado espera o desfazer. Dentro de `states/`, e não ao lado,
## para quem abrir a pasta pelo `run-as` achar as duas coisas no mesmo lugar.
const PASTA_LIXEIRA := "user://states/lixeira"
## Mesma pasta que o LibretroHost entrega ao core via GET_SAVE_DIRECTORY.
const PASTA_SAVES := "user://saves"

## Intervalo entre checagens da SRAM. O jogo escreve na bateria sem avisar
## ninguém, então a única forma de saber é comparar de tempos em tempos — este
## número é o teto do progresso que se perde num crash.
##
## Um segundo, e não cinco, porque no Quest o app **morre** ao ser pausado (o
## Godot segfalta em `onActivityPaused`, ver docs/EXPORT.md) e tirar o headset é
## como quase toda sessão termina. Checar mais vezes é quase de graça: quando
## nada mudou a função sai na comparação de buffer, sem tocar no disco. Medido em
## `test_sram`: com 5 s a gravação saía 4,9 s depois de salvar.
const INTERVALO_SRAM := 1.0

## Core por sistema e plataforma: `android` é o binário aarch64 do Quest,
## `desktop` o x86_64. Os nomes não seguem um padrão comum — o mupen do
## buildbot vem separado por versão de GL no Android e sem sufixo no desktop —,
## então cada um é escrito por extenso. Ver `core_para_rom()`.
const CORES := {
	"snes": {
		"desktop": "res://cores/snes9x_libretro.so",
		"android": "res://cores/snes9x_libretro_android.so",
	},
	"n64": {
		"desktop": "res://cores/mupen64plus_next_libretro.so",
		"android": "res://cores/mupen64plus_next_gles3_libretro_android.so",
	},
	# Um core para cartucho de Mega Drive e disco de Sega CD. O disco precisa da
	# BIOS do Mega CD (`bios_CD_U.bin` e irmãos) — sem ela o core carrega e mostra
	# tela preta, que é o formato mais confuso de falha. Onde ela vai depende da
	# plataforma, e quem decide é `_apontar_diretorios()`: no Quest é
	# `/sdcard/QuestRetro/system`, alcançável sem `adb`; no desktop, `user://system`.
	"megadrive": {
		"desktop": "res://cores/genesis_plus_gx_libretro.so",
		"android": "res://cores/genesis_plus_gx_libretro_android.so",
	},
	# Nintendo DS. Arranca **sem** BIOS: o melonDS traz FreeBIOS e gera a firmware,
	# então não é preciso ter bios7/bios9/firmware para jogar em modo DS —
	# conferido carregando Ghost Trick sem nenhum arquivo de BIOS na pasta.
	"nds": {
		"desktop": "res://cores/melonds_libretro.so",
		"android": "res://cores/melonds_libretro_android.so",
	},
}

## Opções aplicadas ao core assim que ele carrega e antes da ROM — várias só
## valem no load_rom. Só o que difere do padrão do core.
##
## O `gliden64` desenha pela GPU, no FBO que o LibretroHost empresta ao core.
## O `angrylion` é o renderizador por software e serve de rede de segurança —
## dá imagem sem GL nenhum, mas foi medido em 65 fps num x86_64 de desktop, o
## que no ARM do Quest não fecharia os 60.
## O renderizador do N64 **difere por plataforma**, e não por gosto:
##
## - No desktop, `gliden64` desenha pela GPU no FBO que emprestamos ao core.
## - No Quest, esse mesmo caminho derruba o app: SIGSEGV no primeiro frame,
##   dentro do `libGLESv2_adreno.so`, chamado pelo core. Nossa parte já passou
##   quando isso acontece — o FBO sobe e o `context_reset()` do core retorna
##   limpo —, então o problema mora no GLideN64 sobre o driver da Adreno.
##   `angrylion` é software puro, não toca em GL, e roda fluido no headset.
##
## Trocar o Android para gliden64 é o objetivo; enquanto não for, isto é o que
## faz o N64 funcionar no Quest hoje.
const OPCOES := {
	"n64": {
		# Resolução interna do GLideN64: o dobro da nativa, e o que sobra legível
		# numa tela grande dentro do headset.
		#
		# **É também o padrão do core**, conferido pela chave `listar` do
		# `opcoes_core.cfg` — então esta linha não muda nada, nas duas plataformas.
		#
		# E ela **não decide o tamanho do frame que chega aqui**: medido no Quest,
		# com o angrylion, o `_on_video_refresh` recebe **640x240**, que é a
		# resolução nativa do VI naquele modo de vídeo, enquanto o `av_info` da
		# carga anuncia 640x480. Ou seja, mexer neste número não encolhe a
		# conversão de pixel nem o upload — quem manda ali é o modo de vídeo do
		# jogo. Fica registrado porque a suposição contrária custou uma
		# investigação inteira.
		"mupen64plus-43screensize": "640x480",
		# O GLideN64 guarda shaders compilados em disco e os recarrega.
		# Recompilar toda vez custa um arranque mais lento e nada mais, e tira
		# uma variável do caminho enquanto o crash acima não estiver resolvido.
		"mupen64plus-EnableShadersStorage": "False",
		# Cópia assíncrona do framebuffer usa PBO; síncrona é mais lenta e
		# muito menos exigente com o driver.
		"mupen64plus-EnableCopyColorToRDRAM": "Sync",
	},
	# As duas telas do DS empilhadas, sem vão entre elas. É o padrão do core, e
	# ainda assim está escrito aqui: a divisão do framebuffer em dois quads
	# (`xr_main`) depende de a metade de baixo ser **exatamente** a metade. Um
	# `screen_gap` diferente de zero desloca tudo, e o sintoma seria a caneta
	# errando o alvo por alguns pixels — que ninguém liga a uma opção de vídeo.
	"nds": {
		"melonds_screen_layout": "Top/Bottom",
		"melonds_screen_gap": "0",
		# **Sem isto a caneta não existe.** O padrão do melonDS é `Mouse`, que lê
		# `RETRO_DEVICE_MOUSE` — movimento relativo, de quem arrasta um mouse —
		# e ignora o `RETRO_DEVICE_POINTER`, que é posição absoluta e é o que o
		# laser produz. Medido: com `Mouse`, o ponteiro chega ao core com a
		# coordenada certa e o jogo não responde a nada.
		"melonds_touch_mode": "Touch",
		# Rasterização 3D em thread própria. Vem desligada no core, e o DS é o
		# sistema mais pesado que roda aqui: dois processadores mais um GPU 3D,
		# tudo em software. O Quest tem núcleos sobrando e a emulação não os usa.
		#
		# O `melonds_opengl_renderer` fica **desligado de propósito**: é o mesmo
		# desenho do GLideN64 no N64 — core desenhando por GPU no contexto que
		# emprestamos —, e aquilo derruba o app na Adreno (ver "GLideN64" nas
		# pendências). Sem uma razão medida para tentar, software com thread é a
		# aposta segura.
		"melonds_threaded_renderer": "enabled",
	},
}

## Renderizador do N64, que depende da plataforma e por isso não cabe numa
## `const` — ela exige expressão constante.
static func rdp_do_n64() -> String:
	return "angrylion" if OS.has_feature("android") else "gliden64"


## Sobrescreve `OPCOES` sem rebuild: um ConfigFile com uma seção por sistema.
## Existe para o ciclo de teste no headset, onde cada rebuild custa dez minutos
## e escrever este arquivo custa segundos. No Android o `user://` é a pasta
## **interna** do app, alcançável só por `run-as` (e só em build de debug):
##
##     adb shell "run-as com.questretro.vr sh -c \
##         'printf \"[n64]\nmupen64plus-rdp-plugin=\\\"gliden64\\\"\n\" \
##          > files/opcoes_core.cfg'"
##
## Foi assim que se descobriu, em segundos, que o crash do N64 no Quest é do
## GLideN64 e não do nosso empréstimo de contexto.
const ARQUIVO_OPCOES := "user://opcoes_core.cfg"

## Chave reservada dentro da seção do sistema: escolhe o `.so` do core em vez de
## uma opção dele. Ver `_core_do_arquivo`.
const CHAVE_CORE := "core"

## Outra chave reservada: `listar=true` despeja no log toda opção que o core
## declara, com o valor vigente e o padrão dele.
##
## Existe para não se escrever em `OPCOES` uma opção que já vinha no valor certo.
## O melonDS ensinou o caso oposto — `melonds_threaded_renderer` vinha desligada
## e ligá-la foi o que pôs o DS no alvo —, mas o angrylion tem opções cujo padrão
## já é o melhor, e escrevê-las custaria uma ida ao headset para medir nada.
## Sem esta lista a única forma de saber é ler o fonte do core.
const CHAVE_LISTAR := "listar"

var texture: ImageTexture         ## textura viva com o frame atual (RGBA8)
var largura: int = 0
var altura: int = 0
var rom_atual := ""               ## caminho da ROM em execução ("" = nenhuma)
var sistema := ""                 ## sistema da ROM em execução ("snes", "n64", …)

## Contadores de diagnóstico do áudio. Descarte contínuo > 0 significa que a
## emulação está adiantada em relação ao consumo do AudioStreamGenerator.
var diag_audio_gerado := 0
var diag_audio_descartado := 0

## Tempo gasto em cada parte do passo, em microssegundos, acumulado desde a
## última leitura do diagnóstico. Quem zera é o `xr_main`, junto dos contadores
## de áudio.
##
## Existem porque o contador de fps por segundo se esgotou como instrumento: ele
## diz *que* o frame ficou longo, nunca *onde*. Três suspeitos foram eliminados
## por A/B (a sala, o painel aberto, o tamanho de frame do `43screensize`) e a
## explicação que sobrou — cena pesada no rasterizador de software — não se
## confirma nem se nega olhando fps. Estes três números respondem direto: quantos
## dos 1000 ms de cada segundo o app passa dentro do core, convertendo pixel e
## bombeando áudio.
##
## Medir custa duas leituras de relógio por passo, ~60 vezes por segundo. É ruído
## perto do que se está medindo, e por isso não fica atrás do interruptor de
## diagnóstico: um instrumento que só existe quando ligado não pega o que
## aconteceu antes de alguém desconfiar.
var diag_us_core := 0
var diag_us_video := 0
var diag_us_audio := 0

var _host: LibretroHost
var _audio_player: AudioStreamPlayer
var _audio_pb: AudioStreamGeneratorPlayback
var _rodando := false

var _sram_disco := PackedByteArray()   ## o que já está gravado, para comparar
var _passos_desde_cd := 0   ## frames desde a última `gravar_memoria_cd`
var _sram_inteira := 0   ## tamanho da bateria ao abrir a ROM; ver `_completar_sram`
var _desde_sram := 0.0


## Arquivo de opções em vigor: o da pasta do usuário quando existe, senão o de
## `user://` — que em release não é alcançável por ninguém, e é justamente por isso
## que o da pasta do usuário vem primeiro.
static func arquivo_opcoes() -> String:
	var externo := Armazenamento.arquivo_opcoes()
	return externo if not externo.is_empty() else ARQUIVO_OPCOES


## Nome do arquivo do core deste sistema na plataforma atual. É o que a pessoa
## precisa baixar, então é o que a mensagem de erro e o menu mostram — e por isso
## sai daqui em vez de ser escrito à mão em cada lugar.
## `plataforma` vazia significa "a de agora". Passá-la por extenso serve para quem
## precisa do nome de **outra** plataforma que não a corrente — é o caso do
## baixador, que monta URL do buildbot Android mesmo rodando no desktop, e sem
## isto pediria `snes9x_libretro.so` a um endereço que só publica
## `snes9x_libretro_android.so`.
static func nome_do_core(sis: String, plataforma := "") -> String:
	if not CORES.has(sis):
		return ""
	if plataforma.is_empty():
		plataforma = "android" if OS.has_feature("android") else "desktop"
	if not CORES[sis].has(plataforma):
		return ""
	return String(CORES[sis][plataforma]).get_file()


## Caminho no pacote, que só existe no desktop e em build privado — o APK público
## não empacota core nenhum (ver THIRD-PARTY.md).
static func _core_no_pacote(sis: String) -> String:
	return String(CORES[sis]["android" if OS.has_feature("android") else "desktop"])


## Core que roda uma ROM, pela extensão dela. "" se não reconhecemos o arquivo,
## se não temos core para o sistema, ou se o `.so` não está em lugar nenhum.
static func core_para_rom(rom_path: String) -> String:
	var sis := NavegadorRoms.sistema_de(rom_path)
	if not CORES.has(sis):
		return ""
	var escolhido := _core_do_arquivo(sis)
	if not escolhido.is_empty():
		return escolhido
	# O do usuário vem antes do do pacote: quem pôs um core na pasta espera que ele
	# valha. No APK público não há o do pacote para competir de todo jeito.
	var do_usuario := Armazenamento.procurar_core(nome_do_core(sis))
	if not do_usuario.is_empty():
		return do_usuario
	var no_pacote := _core_no_pacote(sis)
	# Conferir a existência aqui, e não deixar `load_core` falhar depois, é o que
	# permite a mensagem dizer **qual arquivo** falta e **onde** pô-lo. Sem isto o
	# sintoma de core ausente é uma falha genérica de carga.
	return no_pacote if FileAccess.file_exists(no_pacote) else ""


## Mensagem de core ausente que diz o que fazer. Curta porque o HUD é um `Label`
## simples e caminho longo transborda da tela.
static func msg_sem_core(rom_path: String) -> String:
	var nome := nome_do_core(NavegadorRoms.sistema_de(rom_path))
	if nome.is_empty():
		return TranslationServer.translate("EMU_SEM_CORE_PARA") % rom_path.get_file()
	var pasta := Armazenamento.cores()
	if pasta.is_empty():
		return TranslationServer.translate("EMU_FALTA_CORE") % nome
	return TranslationServer.translate("EMU_FALTA_CORE_EM") % [nome, pasta]


## Troca o `.so` do core sem rebuild, pelo mesmo arquivo que já sobrescreve as
## opções: `core = "nome_do_arquivo.so"` na seção do sistema.
##
## Existe pelo mesmo motivo que a sobrescrita de opções: no headset cada
## export+install custa dez minutos, e descobrir se o crash do GLideN64 muda
## entre as variantes `gles2` e `gles3` do mupen não vale esse preço por
## tentativa. Para comparar as duas, ponha as duas na pasta de cores do usuário e
## troque por esta chave — antes elas vinham no APK, que hoje não empacota core
## nenhum (ver THIRD-PARTY.md).
static func _core_do_arquivo(sistema_novo: String) -> String:
	var cfg := ConfigFile.new()
	if cfg.load(arquivo_opcoes()) != OK:
		return ""
	var nome := str(cfg.get_value(sistema_novo, CHAVE_CORE, ""))
	if nome.is_empty():
		return ""
	# Pasta do usuário primeiro, pacote depois — a mesma ordem de `core_para_rom`.
	var caminho := Armazenamento.procurar_core(nome)
	if caminho.is_empty() and FileAccess.file_exists("res://cores/" + nome):
		caminho = "res://cores/" + nome
	if caminho.is_empty():
		# Nome errado não pode virar "sem core": cair no padrão dá um teste que
		# mede a variante errada em silêncio, que é pior que não rodar.
		push_warning("EmuCore: core pedido pelo arquivo não existe: " + nome)
		return ""
	print("EmuCore: core de %s vindo do arquivo: %s" % [sistema_novo, nome])
	return caminho


## `core_path` vazio faz o core sair da extensão da ROM — é o caminho normal.
## Passar um explícito serve para os testes e para o `--core` da linha de comando.
func iniciar(core_path: String, rom_path: String) -> bool:
	if rom_path.is_empty():
		falhou.emit(tr("EMU_SEM_ROM_INFORMADA"))
		return false
	if core_path.is_empty():
		core_path = core_para_rom(rom_path)
		if core_path.is_empty():
			falhou.emit(msg_sem_core(rom_path))
			return false

	var rom_real := RomCompactada.caminho_real(rom_path)
	if rom_real.is_empty():
		falhou.emit(tr("EMU_ZIP_SEM_ROM") % rom_path.get_file())
		return false

	_host = LibretroHost.new()
	if not _carregar_core(core_path, NavegadorRoms.sistema_de(rom_path)):
		return false
	if not _host.load_rom(rom_real):
		falhou.emit(tr("EMU_FALHA_CARREGAR_ROM") % rom_path)
		return false

	_apos_carregar_rom(rom_path)
	return true


## Sistemas cujo core não aceita carregar uma segunda ROM sem ser reiniciado.
##
## O mupen64plus é um deles: o segundo `retro_load_game` responde "failed to
## load ROM" e o jogo não abre. Não depende de ser a mesma ROM — em
## `test_troca_rom.tscn`, o que falha é sempre a primeira troca N64→N64, seja
## para o mesmo cartucho ou para outro. E não é só do headset: reproduz igual no
## desktop.
##
## Para estes, `trocar_rom` refaz o dlopen mesmo quando o sistema não muda.
## Custa alguns décimos de segundo e evita um erro que, da interface, parece ROM
## corrompida.
const RECARREGA_SEMPRE := ["n64"]


## Troca o jogo. Mantém o core carregado quando dá — o dlopen custa caro —, mas
## troca de core quando a ROM é de outro sistema (ou quando o core não suporta
## uma segunda carga; ver RECARREGA_SEMPRE).
func trocar_rom(rom_path: String) -> bool:
	# Sem host não há o que trocar: isto é a **primeira** carga, e a primeira
	# carga é `iniciar`. Não é caso de borda — é o caminho normal de quem instala
	# o APK. Desde que o pacote deixou de embarcar a ROM demo, `ROM_PADRAO` é ""
	# e o `iniciar` do arranque sai em "Nenhuma ROM informada" **antes** de criar
	# `_host`; daí em diante toda ROM escolhida no menu cai aqui. Sem esta
	# delegação o app responde "Sem core carregado" para sempre e não abre jogo
	# nenhum, com o core no lugar certo e a mensagem culpando o core.
	if _host == null:
		return iniciar("", rom_path)

	var core_novo := core_para_rom(rom_path)
	if core_novo.is_empty():
		falhou.emit(tr("EMU_SEM_CORE_PARA") % rom_path.get_file())
		return false

	# Antes de mexer no jogo atual: zip ruim não pode derrubar o que está rodando.
	var rom_real := RomCompactada.caminho_real(rom_path)
	if rom_real.is_empty():
		falhou.emit(tr("EMU_ZIP_SEM_ROM") % rom_path.get_file())
		return false

	# Antes de qualquer descarga: depois dela o buffer da SRAM já morreu e
	# rom_atual apontaria para o arquivo errado.
	gravar_sram()
	_rodando = false

	var sistema_novo := NavegadorRoms.sistema_de(rom_path)
	if sistema_novo != sistema or not _host.is_core_loaded() \
			or sistema_novo in RECARREGA_SEMPRE:
		# Outro sistema (ou core que não recarrega): o core atual não abre esta
		# ROM. unload() derruba jogo e core de uma vez, e a SRAM já foi gravada
		# acima. Recarregar também é o que faz as opções valerem de novo, já que
		# elas são aplicadas junto do load_core.
		_host.unload()
		rom_atual = ""
		sistema = ""
		if not _carregar_core(core_novo, sistema_novo):
			return false

	if not _host.load_rom(rom_real):
		# load_rom já descarregou o jogo anterior, então não há para onde voltar.
		rom_atual = ""
		sistema = ""
		falhou.emit("Falha ao carregar a ROM: " + rom_path.get_file())
		return false

	_apos_carregar_rom(rom_path)
	return true


func _carregar_core(core_path: String, sistema_novo: String) -> bool:
	# **Antes** do load_core, e não é ordem à toa: o core pergunta os diretórios
	# de sistema e de save de dentro do próprio retro_set_environment, que roda
	# durante a carga. Depois dela, ninguém pergunta de novo.
	_apontar_diretorios()

	# No Android o core vive dentro do APK (res:// virtual) e o dlopen não
	# consegue abri-lo; então preparamos uma cópia num caminho real (user://).
	var core_real := _preparar_core(core_path)
	if not _host.load_core(core_real):
		falhou.emit(tr("EMU_FALHA_CARREGAR_CORE") % core_real.get_file())
		return false
	# Aqui, e não depois do load_rom: o core lê boa parte das opções ao abrir a
	# ROM, e as que ele já leu não voltam atrás.
	for chave: String in OPCOES.get(sistema_novo, {}):
		_host.set_option(chave, OPCOES[sistema_novo][chave])
	if sistema_novo == "n64":
		_host.set_option("mupen64plus-rdp-plugin", rdp_do_n64())
	_aplicar_opcoes_do_arquivo(sistema_novo)
	return true


## Aponta o core para as pastas de BIOS e de save que **a pessoa alcança**.
##
## O padrão do host é `user://`, que no desktop resolve e num APK release não:
## `user://` lá é a pasta interna do app, alcançável só por `run-as`, que existe
## apenas em build de debug. Ou seja, sem isto o Sega CD é injogável para quem
## instala o APK — o core procura a BIOS num lugar onde a pessoa não tem como pôr
## nada, e falha com "tela preta", que é o formato mais confuso de erro.
##
## Fora do Android, `Armazenamento` devolve "" e ficamos com o padrão do host.
##
## **O `save_dir` fica onde está, e é decisão, não esquecimento.** A BIOS precisa
## mudar porque é a *pessoa* que põe o arquivo lá; os saves quem escreve é o app,
## que alcança o `user://` sem ajuda de ninguém. Movê-los orfanaria a bateria de
## quem já jogou, em troca de nada que ela tenha pedido. O setter existe no host
## para quando houver um motivo (exportar saves sem `adb` seria um), e este não é.
func _apontar_diretorios() -> void:
	var sis := Armazenamento.sistema()
	if sis.is_empty():
		return
	Armazenamento.garantir()
	_host.set_system_dir(sis)


## Sobrescritas do `opcoes_core.cfg` em vigor (ver `arquivo_opcoes()`), se houver.
## Imprime o que aplicou: num log de headset, saber com que opções aquele teste
## rodou é a diferença entre bisseccionar e adivinhar.
func _aplicar_opcoes_do_arquivo(sistema_novo: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(arquivo_opcoes()) != OK:
		return
	if not cfg.has_section(sistema_novo):
		return
	for chave in cfg.get_section_keys(sistema_novo):
		if chave == CHAVE_CORE or chave == CHAVE_LISTAR:
			continue   # chaves reservadas, não são opções do core
		var valor := str(cfg.get_value(sistema_novo, chave))
		print("EmuCore: opção de %s vinda do arquivo: %s = %s" % [sistema_novo, chave, valor])
		_host.set_option(chave, valor)
	# Por último, para a lista sair já com o que este arranque de fato aplicou.
	if cfg.get_value(sistema_novo, CHAVE_LISTAR, false):
		_listar_opcoes(sistema_novo)


## Despeja no log a tabela de opções do core: chave, valor vigente e padrão.
## Marca com `*` as que estão fora do padrão — que são exatamente as nossas, e é
## a linha que responde "esta medição rodou com o quê?".
##
## A lista sai do que o core declarou até aqui (`retro_set_environment`, dentro do
## `load_core`). Um core que declare mais opções ao abrir a ROM não as mostra —
## nenhum dos quatro daqui faz isso, mas uma lista curta demais tem essa causa.
func _listar_opcoes(sistema_novo: String) -> void:
	var opcoes := _host.get_options()
	print("EmuCore: %d opções declaradas pelo core de %s" % [opcoes.size(), sistema_novo])
	for o: Dictionary in opcoes:
		var padrao := str(o["default"])
		var valor := str(o["value"])
		print("  %s %s = %s (padrão: %s) [%s]" % [
			"*" if valor != padrao else " ", o["key"], valor, padrao,
			String(", ").join(o["values"])])


## O que vale para toda ROM recém-carregada, seja no arranque ou na troca.
func _apos_carregar_rom(rom_path: String) -> void:
	rom_atual = rom_path
	sistema = NavegadorRoms.sistema_de(rom_path)
	# Só depois do load_rom: antes disso o core ainda não tem porta para
	# configurar. O N64 não consulta os eixos sem isto.
	if sistema == "n64":
		_host.set_controller_device(0, LibretroHost.DEVICE_ANALOG)
	MigracaoSaves.trazer(_nome_rom(), id_rom())
	_carregar_sram()
	# O novo jogo pode ter outra taxa de amostragem; recria a cadeia de áudio.
	_configurar_audio(_host.get_sample_rate())
	_rodando = true
	texture = null  # jogo novo do mesmo tamanho também precisa avisar `quadro_mudou`
	iniciado.emit(_host.get_frame_width(), _host.get_frame_height(), _host.get_fps())


## Proporção que o core pede, ou 4:3 sem jogo.
func get_aspecto() -> float:
	var a := _host.get_aspect_ratio() if _host != null else 0.0
	return a if a > 0.0 else 4.0 / 3.0


func get_sample_rate() -> float:
	return _host.get_sample_rate() if _host != null else 32040.0


# ---------------------------------------------------------------------------
# Save states
# ---------------------------------------------------------------------------
func suporta_estado() -> bool:
	return _host != null and _host.supports_state()


func caminho_estado(slot: int) -> String:
	return "%s/%s_%d.state" % [PASTA_ESTADOS, id_rom(), slot]


func caminho_miniatura(slot: int) -> String:
	return "%s/%s_%d.png" % [PASTA_ESTADOS, id_rom(), slot]


func gravar_estado(slot: int) -> bool:
	if not _rodando or not suporta_estado():
		return false
	var dados := _host.save_state()
	if dados.is_empty():
		falhou.emit("Não consegui gravar o estado")
		return false

	DirAccess.make_dir_recursive_absolute(caminho_estado(slot).get_base_dir())
	if Gravacao.gravar(caminho_estado(slot), dados) != OK:
		falhou.emit("Não consegui escrever em " + PASTA_ESTADOS)
		return false

	# Miniatura: o frame que está na tela agora é exatamente o que o jogador
	# vai reconhecer ao voltar. Falhar aqui não invalida o save.
	var img := _host.get_frame()
	if img != null:
		img.save_png(caminho_miniatura(slot))
	return true


func carregar_estado(slot: int) -> bool:
	if not _rodando or not suporta_estado():
		return false
	var f := FileAccess.open(caminho_estado(slot), FileAccess.READ)
	if f == null:
		falhou.emit("Slot %d vazio" % slot)
		return false
	var dados := f.get_buffer(f.get_length())
	f.close()
	if not _host.load_state(dados):
		falhou.emit("Estado do slot %d não serve para esta ROM" % slot)
		return false
	return true


## Apaga um slot: o estado e a miniatura junto. É a única saída de um slot
## ocupado — gravar por cima exige ter o jogo naquele ponto de novo, e sem isto
## um save ruim fica lá para sempre.
##
## **Não desvincula o arquivo**: move para a lixeira, e `desfazer_apagar()` o
## traz de volta. As duas batidas de confirmação não bastaram — um save state de
## verdade foi apagado por engano no headset, e a duas batidas não há o que
## acrescentar: o clique sai de um laser apontado à distância, e a terceira
## pergunta só treinaria a pessoa a confirmar sem ler. Num Quest sem root, o
## `remove_absolute` era definitivo; agora o engano custa um toque para desfazer.
func apagar_estado(slot: int) -> bool:
	var caminho := caminho_estado(slot)
	if not FileAccess.file_exists(caminho):
		return false

	DirAccess.make_dir_recursive_absolute(_caminho_lixeira(slot, "state").get_base_dir())
	# Uma lixeira por slot e por jogo, e não uma pilha: o que se quer desfazer é
	# sempre a última batida, e guardar histórico só encheria o disco de estados
	# de 16 MB que ninguém vai procurar.
	_limpar_lixeira(slot)
	if DirAccess.rename_absolute(caminho, _caminho_lixeira(slot, "state")) != OK:
		falhou.emit("Não consegui apagar o slot %d" % slot)
		return false

	# A miniatura sozinha não é save nenhum, mas se ficar para trás o slot vazio
	# mostra a imagem de um estado que não existe mais. Vai junto para a lixeira
	# porque sem ela o desfazer devolveria um save sem rosto.
	var png := caminho_miniatura(slot)
	if FileAccess.file_exists(png):
		DirAccess.rename_absolute(png, _caminho_lixeira(slot, "png"))
	return true


## Se há o que desfazer neste slot.
func tem_na_lixeira(slot: int) -> bool:
	return FileAccess.file_exists(_caminho_lixeira(slot, "state"))


## Traz de volta o último estado apagado deste slot. Recusa se o slot voltou a
## ser ocupado: gravar por cima do que existe agora trocaria um engano por outro.
func desfazer_apagar(slot: int) -> bool:
	if not tem_na_lixeira(slot) or FileAccess.file_exists(caminho_estado(slot)):
		return false
	DirAccess.make_dir_recursive_absolute(caminho_estado(slot).get_base_dir())
	if DirAccess.rename_absolute(_caminho_lixeira(slot, "state"),
			caminho_estado(slot)) != OK:
		falhou.emit("Não consegui desfazer o slot %d" % slot)
		return false
	if FileAccess.file_exists(_caminho_lixeira(slot, "png")):
		DirAccess.rename_absolute(_caminho_lixeira(slot, "png"),
				caminho_miniatura(slot))
	return true


func _caminho_lixeira(slot: int, ext: String) -> String:
	return "%s/%s_%d.%s" % [PASTA_LIXEIRA, id_rom(), slot, ext]


func _limpar_lixeira(slot: int) -> void:
	for ext in ["state", "png"]:
		var f := _caminho_lixeira(slot, ext)
		if FileAccess.file_exists(f):
			DirAccess.remove_absolute(f)


## Nome de arquivo seguro derivado da ROM, para os arquivos de um jogo não
## colidirem com os de outro. É o id do cartucho em todo o resto do app: nomeia
## os slots de estado, o `.srm` e o perfil de controle, então os arquivos de um
## jogo ficam todos com o mesmo nome na pasta.
##
## Leva o console na frente (`snes/Aladdin (USA)`), e a barra vira subpasta: o
## mesmo jogo saiu em mais de um console, com o mesmo nome de arquivo. A pasta da
## ROM fica de fora, para mover a ROM de lugar não deixar o save para trás.
func id_rom() -> String:
	if rom_atual.is_empty():
		return "sem_rom"
	return NavegadorRoms.sistema_de(rom_atual).path_join(_nome_rom())


func _nome_rom() -> String:
	return rom_atual.get_file().get_basename().validate_filename()


# ---------------------------------------------------------------------------
# SRAM (save de bateria)
# ---------------------------------------------------------------------------
## Diferente do save state: é o que o jogo grava sozinho quando você salva
## *dentro* dele. O core mantém a SRAM só em memória — persistir é trabalho
## nosso, e quem não faz perde o progresso ao fechar o app sem sintoma nenhum.
##
## `.srm` é a convenção do RetroArch e o conteúdo é o buffer cru, então os
## arquivos são intercambiáveis com uma instalação existente.
func caminho_sram() -> String:
	return "%s/%s.srm" % [PASTA_SAVES, id_rom()]


## Bytes de bateria deste jogo; 0 quando o cartucho não tem.
func tamanho_sram() -> int:
	return _host.get_memory_size(LibretroHost.MEMORY_SAVE_RAM) if _host != null else 0


## Grava a SRAM se ela mudou desde a última vez. Barato de chamar em intervalo
## curto: no caso comum sai na comparação, sem tocar o disco.
func gravar_sram() -> bool:
	if _host == null or not _host.is_game_loaded():
		return false
	var dados := _completar_sram(_host.get_memory(LibretroHost.MEMORY_SAVE_RAM))
	if dados.is_empty() or dados == _sram_disco:
		return false

	DirAccess.make_dir_recursive_absolute(caminho_sram().get_base_dir())
	var err := Gravacao.gravar(caminho_sram(), dados)
	if err != OK:
		push_error("EmuCore: não consegui gravar %s (erro %d)" % [caminho_sram(), err])
		return false

	_sram_disco = dados
	return true


## Devolve a bateria no tamanho que o core pede ao abrir a ROM.
##
## O genesis_plus_gx responde duas coisas: 64 KB antes do primeiro frame e, depois
## dele, só até o último byte diferente de 0xFF. Gravar o que ele diz rodando dá um
## arquivo que ele mesmo recusa na sessão seguinte. O que falta é 0xFF por
## definição, então completar não inventa nada.
##
## Só para o Mega Drive: nos outros cores o tamanho é fixo, e arquivo menor é save
## de outro jogo.
func _completar_sram(dados: PackedByteArray) -> PackedByteArray:
	var tem := dados.size()
	if sistema != "megadrive" or tem == 0 or tem >= _sram_inteira:
		return dados
	var inteira := PackedByteArray()
	inteira.resize(_sram_inteira - tem)
	inteira.fill(0xFF)
	return dados + inteira


func _carregar_sram() -> void:
	_sram_disco = PackedByteArray()
	_desde_sram = 0.0
	# Aqui nenhum frame rodou ainda, e é o único momento em que o genesis_plus_gx
	# diz o tamanho inteiro.
	_sram_inteira = tamanho_sram()
	if _sram_inteira <= 0:
		return  # cartucho sem bateria

	var caminho := caminho_sram()
	if not FileAccess.file_exists(caminho):
		return  # primeira vez neste jogo
	var em_disco := FileAccess.get_file_as_bytes(caminho)
	var dados := _completar_sram(em_disco)
	var serviu := _host.set_memory(LibretroHost.MEMORY_SAVE_RAM, dados)
	if serviu and dados.size() == em_disco.size():
		_sram_disco = dados
		return

	# O arquivo não era exatamente o que o core pede, e a próxima gravação vai
	# substituí-lo. Pode ser o save de outro jogo de mesmo nome, então fica uma
	# cópia ao lado. Com _sram_disco vazio, a gravação sai no próximo intervalo.
	var copia := Gravacao.nome_de_copia(caminho)
	var err := DirAccess.copy_absolute(caminho, copia)
	if err != OK:
		push_error("EmuCore: não consegui copiar %s (erro %d)" % [caminho, err])
	else:
		print("EmuCore: .srm de tamanho diferente %s; original em %s" % [
			"completado" if serviu else "recusado", copia.get_file()])


func _process(delta: float) -> void:
	if not _rodando:
		return
	_desde_sram += delta
	if _desde_sram >= INTERVALO_SRAM:
		_desde_sram = 0.0
		gravar_sram()


## Se o jogo é de Sega CD. O sistema não responde: cartucho de Mega Drive e disco
## dividem o mesmo core e o mesmo nome.
func _e_disco() -> bool:
	return sistema == "megadrive" and rom_atual.get_extension().to_lower() in ["chd", "cue"]


## Faz o core gravar a memória interna do Sega CD (`scd_*.brm`), e o jogo segue de
## onde estava.
##
## O genesis_plus_gx só a grava em `retro_unload_game`, e no Quest o app é morto
## antes disso. Ela não aparece em `get_memory` nem no save state, então não há como
## gravá-la por fora: o jeito é descarregar e voltar pelo estado.
##
## Devolve false quando não havia o que fazer, ou quando não dava para voltar.
func gravar_memoria_cd() -> bool:
	if not _rodando or _host == null or not _e_disco() or _passos_desde_cd == 0:
		return false
	var estado := _host.save_state()
	if estado.is_empty():
		push_error("EmuCore: sem save state, a memória do Sega CD só sai ao fechar o jogo")
		return false

	_host.unload_rom()
	if not _host.load_rom(rom_atual):
		# O save já está no disco; o que se perde é o jogo aberto.
		_rodando = false
		falhou.emit(tr("EMU_FALHA_CARREGAR_ROM") % rom_atual.get_file())
		rom_atual = ""
		sistema = ""
		return false
	if not _host.load_state(estado):
		push_error("EmuCore: o Sega CD não voltou ao ponto em que estava")
	_passos_desde_cd = 0
	return true


## Tudo o que o jogo guardou e ainda só existe na memória. Para os momentos em que
## o app pode não voltar.
func gravar_antes_de_sair(quem: String) -> void:
	# Impresso porque este gatilho é invisível de qualquer outra forma: ele só
	# dispara quando ninguém está olhando a tela, e o que ele faz (ou deixa de
	# fazer) só aparece na sessão seguinte, como progresso perdido. No logcat
	# a linha responde de uma vez se a notificação chegou e se havia o que
	# gravar.
	print("EmuCore: %s — SRAM %s" % [quem, "gravada" if gravar_sram() else "sem mudança"])
	var t := Time.get_ticks_msec()
	if gravar_memoria_cd():
		print("EmuCore: %s — memória do Sega CD descarregada em %d ms" % [
				quem, Time.get_ticks_msec() - t])


func _notification(what: int) -> void:
	# APPLICATION_PAUSED é o caso do Quest: tirar o headset suspende o app e o
	# Android pode matá-lo sem mais aviso. É a última chance de gravar — e é
	# assim que a maioria das sessões termina no headset, não pelo botão de sair.
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		gravar_antes_de_sair(
				"pausa" if what == NOTIFICATION_APPLICATION_PAUSED else "fechamento")


# ---------------------------------------------------------------------------
# Áudio
# ---------------------------------------------------------------------------
## Aplica volume (0..1) e mudo ao bus do emulador.
func aplicar_audio(volume: float, mudo: bool) -> void:
	var idx := AudioServer.get_bus_index(BUS_AUDIO)
	if idx < 0:
		return
	AudioServer.set_bus_mute(idx, mudo)
	# linear_to_db(0) é -inf, que o AudioServer aceita, mas mudo é mais claro.
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(volume, 0.0001)))


## Avança exatamente um frame do emulador. Chame set_button() antes.
func step() -> void:
	if not _rodando:
		return
	var t0 := Time.get_ticks_usec()
	_host.run_frame()
	_passos_desde_cd += 1
	var t1 := Time.get_ticks_usec()
	_atualizar_video()
	var t2 := Time.get_ticks_usec()
	_bombear_audio()
	diag_us_core += t1 - t0
	diag_us_video += t2 - t1
	diag_us_audio += Time.get_ticks_usec() - t2


func set_button(port: int, id: int, pressed: bool) -> void:
	if _host != null:
		_host.set_button(port, id, pressed)


## Eixo analógico. `valor` em [-1,1] na convenção do libretro: X para a direita,
## **Y para baixo** — o inverso do Vector2 do thumbstick, então quem chama a
## partir de um XRController3D precisa inverter o Y.
func set_analog(port: int, indice: int, eixo: int, valor: float) -> void:
	if _host != null:
		_host.set_analog(port, indice, eixo, valor)


## Ponteiro (a caneta do DS). `x` e `y` em [-1,1] sobre o **framebuffer
## inteiro**, com a origem no centro — quem converte a posição no quad para esta
## escala é o `CanetaDS`, que faz a conta sabendo que a tela de baixo é só metade
## do framebuffer.
func set_pointer(port: int, x: float, y: float, encostado: bool) -> void:
	if _host != null:
		_host.set_pointer(port, x, y, encostado)


## Anuncia o tipo de controle da porta. O N64 precisa de DEVICE_ANALOG para o
## core sequer consultar os eixos; o SNES fica no DEVICE_JOYPAD padrão.
func set_controller_device(port: int, device: int) -> void:
	if _host != null:
		_host.set_controller_device(port, device)


## Solta todos os botões. Usado ao abrir o menu, para o jogo não ficar com uma
## direção presa enquanto o gatilho vira clique de interface.
func limpar_input() -> void:
	if _host != null:
		_host.clear_input()


func get_fps() -> float:
	return _host.get_fps() if _host != null else 60.0


## Mapa de controle declarado pelo core: para cada id do joypad libretro, o
## nome daquele botão no console. É o que a página de Input mostra, em vez de
## uma tabela nossa que envelheceria a cada core novo.
func descritores_input() -> Array:
	return _host.get_input_descriptors() if _host != null else []


## true quando o core desenha pela GPU. Muda o que a página de Vídeo pode
## oferecer: filtro e brilho seguem valendo, mas a resolução passa a ser opção
## do core, não do nosso lado.
func hw_render() -> bool:
	return _host != null and _host.is_hw_render()


## Qual caminho de conversão de pixel o core está usando ("XRGB8888", "RGB565",
## "0RGB1555" ou "hw"). Só o diagnóstico consome: os três ramos de conversão
## custam bem diferente por pixel, e o tamanho do frame multiplica esse custo —
## juntos eles dizem quanto do orçamento de frame é nosso e não da emulação.
func formato_video() -> String:
	return _host.get_pixel_format() if _host != null else "?"


func _atualizar_video() -> void:
	var img := _host.get_frame()
	if img == null:
		return
	largura = img.get_width()
	altura = img.get_height()
	if texture == null or texture.get_width() != largura or texture.get_height() != altura:
		texture = ImageTexture.create_from_image(img)
		quadro_mudou.emit(largura, altura)
	else:
		texture.update(img)


func _bombear_audio() -> void:
	if _audio_pb == null:
		return
	var quadros := _host.get_audio()
	if quadros.size() == 0:
		return
	diag_audio_gerado += quadros.size()
	var espaco := _audio_pb.get_frames_available()
	if quadros.size() > espaco:
		diag_audio_descartado += quadros.size() - espaco
		quadros = quadros.slice(0, espaco)
	if quadros.size() > 0:
		_audio_pb.push_buffer(quadros)


func _configurar_audio(sample_rate: float) -> void:
	# Trocar de ROM pode mudar a taxa; o player antigo não serve mais.
	if _audio_player != null:
		_audio_player.queue_free()
		_audio_player = null
		_audio_pb = null

	var gen := AudioStreamGenerator.new()
	gen.mix_rate = sample_rate
	gen.buffer_length = 0.1
	_audio_player = AudioStreamPlayer.new()
	_audio_player.stream = gen
	_audio_player.bus = _garantir_bus()
	add_child(_audio_player)
	_audio_player.play()
	_audio_pb = _audio_player.get_stream_playback()


## Cria o bus "Emu" na primeira vez. Devolve o nome usável — se a criação
## falhar por algum motivo, cair no Master é melhor que ficar mudo.
func _garantir_bus() -> String:
	if AudioServer.get_bus_index(BUS_AUDIO) >= 0:
		return BUS_AUDIO
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, BUS_AUDIO)
	AudioServer.set_bus_send(idx, &"Master")
	return BUS_AUDIO if AudioServer.get_bus_index(BUS_AUDIO) >= 0 else "Master"


## Garante um caminho de filesystem real **e executável** para o core.
##
## No desktop `res://` já globaliza para um caminho real e o `dlopen` abre direto.
## No Android nenhuma das duas origens serve como está: `res://` vive dentro do APK,
## e a pasta do usuário fica em `/sdcard`, que é armazenamento emulado e costuma
## estar montado `noexec`. Copiar para `user://cores` resolve as duas com o mesmo
## código — e é o caminho que o projeto já tinha provado funcionar para o core do
## pacote, antes de existir core do usuário.
func _preparar_core(core_path: String) -> String:
	if not OS.has_feature("android"):
		# Desktop/editor: res:// aponta para o diretório do projeto, dlopen abre direto.
		if core_path.begins_with("res://"):
			return ProjectSettings.globalize_path(core_path)
		return core_path

	var destino := "user://cores/" + core_path.get_file()
	# Já é a nossa cópia: copiar sobre si mesmo truncaria o arquivo.
	if core_path == ProjectSettings.globalize_path(destino):
		return core_path
	if not _copiar_se_mudou(core_path, destino):
		push_error("EmuCore: não consegui copiar o core %s" % core_path)
		# A cópia anterior, se houver, continua inteira e serve.
		if not FileAccess.file_exists(destino):
			return core_path
	return ProjectSettings.globalize_path(destino)


## Deixa `destino` igual a `origem`. Compara o **conteúdo**: um core atualizado pode
## ter o mesmo tamanho do anterior, e a data não serve, porque copiar por USB
## costuma preservar a do arquivo original.
static func _copiar_se_mudou(origem: String, destino: String) -> bool:
	var novo := FileAccess.get_file_as_bytes(origem)
	if novo.is_empty():
		return false
	if FileAccess.file_exists(destino) and FileAccess.get_file_as_bytes(destino) == novo:
		return true
	DirAccess.make_dir_recursive_absolute(destino.get_base_dir())
	return Gravacao.gravar(destino, novo) == OK


func _exit_tree() -> void:
	# Antes do unload: ele descarrega o jogo e o buffer da SRAM vai junto.
	gravar_sram()
	if _host != null:
		_host.unload()
