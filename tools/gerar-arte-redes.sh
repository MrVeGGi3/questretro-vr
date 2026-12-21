#!/usr/bin/env bash
# Gera a arte de YouTube e Instagram: thumbnail, banner do canal, avatar,
# carrossel e story.
#
# Mesma regra da arte da itch (tools/gerar-arte-itch.sh): o fundo é o **salão de
# arcade de verdade**, renderizado por `app/scripts/loja/banner_sala.gd` em cada
# proporção, e as telas do carrossel são capturas do menu de verdade, tiradas
# pelo `test_ui`. Nada aqui é desenho parecido com o app.
#
# Uso:  tools/gerar-arte-redes.sh [pt|en]      (padrão: pt)
#
# A língua decide o texto das peças **e** de onde vêm as capturas: o menu
# aparece na língua em que o `test_ui` rodou por último, e um post em inglês com
# o menu em português é o tipo de descuido que todo mundo nota. Por isso as
# capturas são lidas de CAPTURAS (padrão: o user:// do app), e o docs/REDES.md
# diz como tirá-las em cada língua.
set -euo pipefail

cd "$(dirname "$0")/.."
LINGUA="${1:-pt}"
SAIDA="docs/loja/redes"
USUARIO="${XDG_DATA_HOME:-$HOME/.local/share}/godot/app_userdata/QuestRetro"
CAPTURAS="${CAPTURAS:-$USUARIO}"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

case "$LINGUA" in pt|en) ;; *) echo "erro: língua é pt ou en, veio: $LINGUA" >&2; exit 1 ;; esac

FB=/usr/share/fonts/truetype/open-sans/OpenSans-Bold.ttf
FR=/usr/share/fonts/truetype/open-sans/OpenSans-Regular.ttf
for f in "$FB" "$FR"; do
	[ -f "$f" ] || { echo "erro: fonte não encontrada: $f (instale fonts-open-sans)" >&2; exit 1; }
done
command -v convert >/dev/null || { echo "erro: ImageMagick não instalado" >&2; exit 1; }
command -v godot >/dev/null || { echo "erro: godot não está no PATH — o fundo é render" >&2; exit 1; }

# Paleta de app/scripts/ui/tema.gd, e o ciano do neon do salão.
GROUND='#16141b'; SURFACE='#1f1c26'; LINE='#383243'
INK='#efecf4'; DIM='#9992a6'; ACCENT='#9a85e8'; NEON='#2ce8e8'

CONSOLES='SNES · N64 · MEGA DRIVE · SEGA CD · DS'
LINK='veggi3.itch.io/questretrovr'

# Véu para assentar texto sobre o render: a cor do fundo da itch, opaca a 85 %,
# esmaecendo até sumir. Faixa de borda dura parecia tarja, não luz.
VEU='rgba(14,12,18,0.85)'; VEU_FIM='rgba(14,12,18,0)'

# Os textos. O tagline é o da itch, nas duas línguas (docs/ITCH.md): a pessoa
# que sai do post e cai na loja tem de ler a mesma promessa.
if [ "$LINGUA" = en ]; then
	TAGLINE='An arcade that fits in your bedroom'
	THUMB='AN ARCADE\nIN YOUR ROOM'
	SUB='VR emulator for Meta Quest'
	S2='Five consoles,\none headset'
	S2B='No PC after install. No cable, no adb.'
	S3='A game library,\nnot a file list'
	S3B='Scans the headset, cleans up titles,\ngroups by console.'
	S4='Three rooms\naround the screen'
	S4B='The void, an arcade hall,\nor passthrough — your actual room.'
	S5='Controls that know\nwhich game is on'
	S5B='Per-cartridge profiles, remappable buttons,\nand left-handed mode in one row.'
	S6='Free and\nopen source'
	S6B='MIT · no account · no telemetry'
	CTA='Link in bio'
else
	TAGLINE='Um fliperama que cabe no seu quarto'
	THUMB='UM FLIPERAMA\nNO SEU QUARTO'
	SUB='emulador VR para Meta Quest'
	S2='Cinco consoles,\num headset'
	S2B='Nenhum passo pede PC depois de instalar.'
	S3='Uma biblioteca de jogos,\nnão uma lista de arquivos'
	S3B='Varre o headset, limpa os títulos\ne agrupa por console.'
	S4='Três salas\nem volta da tela'
	S4B='O vazio, um salão de arcade,\nou passthrough — o seu quarto de verdade.'
	S5='Controle que sabe\nqual jogo está rodando'
	S5B='Perfil por cartucho, botões remapeáveis,\ne modo canhoto numa linha só.'
	S6='Grátis e\nopen source'
	S6B='MIT · sem conta · sem telemetria'
	CTA='Link na bio'
fi

for f in ui_menu_roms ui_menu_sala ui_menu_input; do
	[ -f "$CAPTURAS/$f.png" ] || {
		echo "erro: falta a captura $CAPTURAS/$f.png — rode o test_ui antes (ver docs/REDES.md)" >&2
		exit 1
	}
done

mkdir -p "$SAIDA"

# ------------------------------------------------------------------- renders
CORRE="godot"
command -v xvfb-run >/dev/null && CORRE="xvfb-run -a godot"

renderizar() {  # renderizar LxA nome
	$CORRE --xr-mode off --path app -s res://scripts/loja/banner_sala.gd \
		-- --tamanho "$1" --nome "$2" >/dev/null 2>&1 || true
	[ -f "$USUARIO/$2.png" ] || {
		echo "erro: o render não produziu $USUARIO/$2.png" >&2
		echo "rode o banner_sala.gd à mão para ver o log; num clone novo, importe antes:" >&2
		echo "  godot --headless --path app --import" >&2
		exit 1
	}
	cp "$USUARIO/$2.png" "$TMP/$2.png"
}

renderizar 1280x720  redes_thumb
renderizar 2560x1440 redes_banner
renderizar 1080x1350 redes_post
renderizar 1080x1920 redes_story

# Logo com brilho atrás, como na capa da itch: sem o brilho ele flutua num fundo
# chapado e a peça parece slide.
logo() {  # logo tamanho saida
	local raio=$(( $1 * 3 / 5 ))
	convert -size $(( $1 * 2 ))x$(( $1 * 2 )) xc:none -fill "$ACCENT" \
		-draw "circle $1,$1 $1,$(( $1 - raio ))" -blur 0x$(( $1 / 4 )) \
		-channel A -evaluate multiply 0.30 +channel \
		\( app/assets/logo.png -resize "$1x$1" \) -gravity center -composite "$2"
}

# ------------------------------------------------------- thumbnail (1280x720)
#
# O texto vai na metade de cima, sobre um véu que desce do topo: o teto preto do
# render é só um triângulo entre as duas linhas de neon, e a segunda linha do
# título caía em cima delas — o defeito que o banner da itch já tinha mostrado.
# O nome vai no canto inferior esquerdo; o direito fica vazio porque é onde o
# YouTube imprime a duração do vídeo.
#
# A medida que importa não é 1280: é ~240 px de largura, o tamanho da thumbnail na
# lista de sugeridos. Por isso são três palavras grandes e não uma frase.
logo 90 "$TMP/logo_thumb.png"
convert "$TMP/redes_thumb.png" \
	\( -size 1280x400 gradient:"$VEU"-"$VEU_FIM" \) -gravity north -composite \
	\( "$TMP/logo_thumb.png" \) -gravity southwest -geometry +0-20 -composite \
	-gravity southwest -font "$FB" -pointsize 40 -fill "$INK" -annotate +150+48 'Fliperoom' \
	-gravity north -font "$FB" -pointsize 92 -interline-spacing -18 -fill "$INK" \
	-annotate +0+30 "$THUMB" \
	-fill "$NEON" -draw 'rectangle 590,262 690,266' \
	-font "$FB" -pointsize 30 -fill "$INK" -annotate +0+300 "$CONSOLES" \
	"$SAIDA/youtube-thumbnail.$LINGUA.png"

# ------------------------------------------------ banner do canal (2560x1440)
#
# O YouTube mostra a imagem inteira só na TV. No celular sobra a faixa central
# de 1546x423, e tudo que importa tem de caber nela; o resto é o salão.
convert "$TMP/redes_banner.png" \
	\( -size 2560x160 gradient:"$VEU_FIM"-"$VEU" \) -gravity north -geometry +0+480 -composite \
	\( -size 2560x220 xc:"$VEU" \) -gravity north -geometry +0+640 -composite \
	\( -size 2560x160 gradient:"$VEU"-"$VEU_FIM" \) -gravity north -geometry +0+860 -composite \
	-gravity center -font "$FB" -pointsize 120 -fill "$INK" -annotate +0-50 'Fliperoom' \
	-font "$FR" -pointsize 48 -fill "$ACCENT" -annotate +0+60 "$TAGLINE" \
	-font "$FB" -pointsize 30 -fill "$DIM" -annotate +0+130 "$CONSOLES" \
	"$SAIDA/youtube-banner.$LINGUA.png"

# ------------------------------------------------------------ avatar (800x800)
#
# Os dois sites cortam em círculo; o logo fica dentro do círculo inscrito, com
# folga, porque a borda do corte come mais do que parece.
logo 440 "$TMP/logo_avatar.png"
convert -size 800x800 radial-gradient:"$SURFACE"-"#0e0c12" \
	\( "$TMP/logo_avatar.png" \) -gravity center -composite \
	"$SAIDA/avatar.png"

# -------------------------------------------------- carrossel (1080x1350, 4:5)
#
# 4:5 porque é a maior área que o feed mostra sem cortar. Cada slide é uma frase
# e uma prova: o título diz, a captura mostra.
NUM=6
marca() {  # marca n — "n/6" no canto, para quem desliza saber quanto falta
	echo "-gravity northeast -font $FR -pointsize 26 -fill $DIM -annotate +48+44 $1/$NUM"
}

logo 150 "$TMP/logo_post.png"
convert "$TMP/redes_post.png" \
	\( "$TMP/logo_post.png" \) -gravity north -geometry +0-10 -composite \
	-gravity north -font "$FB" -pointsize 86 -fill "$INK" -annotate +0+220 'Fliperoom' \
	-font "$FR" -pointsize 40 -fill "$ACCENT" -annotate +0+335 "$TAGLINE" \
	$(marca 1) \
	"$SAIDA/instagram-1.$LINGUA.png"

convert -size 1080x1350 gradient:"$SURFACE"-'#0e0c12' "$TMP/fundo_slide.png"

# A captura com cantos arredondados e a borda do painel, que é como o menu
# aparece no headset: um painel sobre o mundo, não um print de tela.
moldura() {  # moldura captura saida
	convert "$1" -resize 960x \( +clone -alpha extract \
		-draw "fill black polygon 0,0 0,24 24,0 fill white circle 24,24 24,0" \
		\( +clone -flip \) -compose Multiply -composite \
		\( +clone -flop \) -compose Multiply -composite \) \
		-alpha off -compose CopyOpacity -composite \
		\( +clone -background black -shadow 70x24+0+16 \) +swap \
		-background none -compose Over -layers merge +repage "$2"
}

slide_captura() {  # slide n titulo sub captura
	moldura "$CAPTURAS/$4.png" "$TMP/moldura.png"
	convert "$TMP/fundo_slide.png" \
		-gravity north -font "$FB" -pointsize 62 -interline-spacing -6 -fill "$INK" \
		-annotate +0+96 "$2" \
		\( "$TMP/moldura.png" \) -gravity north -geometry +0+330 -composite \
		-gravity north -font "$FR" -pointsize 34 -fill "$DIM" -annotate +0+1020 "$3" \
		-fill "$NEON" -draw 'rectangle 490,290 590,294' \
		$(marca "$1") \
		"$SAIDA/instagram-$1.$LINGUA.png"
}

# O slide dos consoles não tem captura: a lista é a prova, e a página Cores
# fora do headset aparece vazia (ver "Capturas" em docs/ITCH.md).
convert "$TMP/fundo_slide.png" \
	-gravity north -font "$FB" -pointsize 62 -interline-spacing -6 -fill "$INK" \
	-annotate +0+96 "$S2" \
	-fill "$NEON" -draw 'rectangle 490,290 590,294' \
	-font "$FB" -pointsize 78 -fill "$INK" -interline-spacing 30 \
	-annotate +0+380 'SNES\nNintendo 64\nMega Drive\nSega CD\nNintendo DS' \
	-font "$FR" -pointsize 34 -fill "$DIM" -annotate +0+1120 "$S2B" \
	$(marca 2) \
	"$SAIDA/instagram-2.$LINGUA.png"

slide_captura 3 "$S3" "$S3B" ui_menu_roms
slide_captura 4 "$S4" "$S4B" ui_menu_sala
slide_captura 5 "$S5" "$S5B" ui_menu_input

logo 220 "$TMP/logo_cta.png"
convert "$TMP/fundo_slide.png" \
	\( "$TMP/logo_cta.png" \) -gravity north -geometry +0+150 -composite \
	-gravity north -font "$FB" -pointsize 84 -interline-spacing -10 -fill "$INK" \
	-annotate +0+620 "$S6" \
	-font "$FR" -pointsize 34 -fill "$DIM" -annotate +0+860 "$S6B" \
	-fill "$NEON" -draw 'rectangle 490,960 590,964' \
	-font "$FB" -pointsize 44 -fill "$ACCENT" -annotate +0+1020 "$CTA" \
	-font "$FR" -pointsize 32 -fill "$INK" -annotate +0+1090 "$LINK" \
	$(marca 6) \
	"$SAIDA/instagram-6.$LINGUA.png"

# --------------------------------------------------------- story (1080x1920)
#
# O Instagram cobre ~250 px no topo (nome, barra de progresso) e ~340 px embaixo
# (caixa de resposta). O texto fica entre os dois, dentro do retângulo da parede
# do fundo — acima dele passa a linha de neon do teto. O adesivo de link, que é o que
# converte num story, vai no vão que sobra acima do rodapé — é ali que se cola.
logo 200 "$TMP/logo_story.png"
convert "$TMP/redes_story.png" \
	\( "$TMP/logo_story.png" \) -gravity north -geometry +0+330 -composite \
	-gravity north -font "$FB" -pointsize 96 -fill "$INK" -annotate +0+760 'Fliperoom' \
	-font "$FR" -pointsize 44 -fill "$ACCENT" -annotate +0+895 "$TAGLINE" \
	-font "$FB" -pointsize 32 -fill "$DIM" -annotate +0+970 "$CONSOLES" \
	"$SAIDA/instagram-story.$LINGUA.png"

# 8 bits e sem metadado. Gradiente no ImageMagick sai em 16 bits, e o avatar
# chegava a quase 1 MB para um logo sobre fundo escuro.
mogrify -depth 8 -strip "$SAIDA"/*."$LINGUA".png "$SAIDA"/avatar.png

identify "$SAIDA"/*."$LINGUA".png "$SAIDA"/avatar.png
