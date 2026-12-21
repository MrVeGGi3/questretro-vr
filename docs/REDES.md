# YouTube e Instagram

A itch.io é onde se instala, e o GitHub é onde o projeto mora. As duas redes
existem para **levar gente até a itch**: nenhuma delas instala nada, e todo post
termina apontando para <https://veggi3.itch.io/questretrovr>.

Cada uma faz um trabalho diferente, e é isso que decide o que vai em cada uma:

- **YouTube é busca.** Quem tem um Quest digita "quest emulator", "snes vr", "n64
  vr" — e o vídeo continua sendo achado um ano depois. Título e descrição são
  escritos para essa busca, em inglês.
- **Instagram é descoberta.** Ninguém procura o app lá; a pessoa topa com ele no
  meio do feed. Quem decide é o primeiro segundo do Reel e a primeira linha da
  legenda.

O que se cola em cada uma está em `docs/loja/youtube.md` e
`docs/loja/instagram.md`, pela mesma razão da descrição da itch: o que está na
rede é conteúdo do projeto, e sem cópia aqui a única fonte passa a ser o editor
do site.

## O buraco que só o headset preenche

**Quase tudo depende de vídeo de dentro do Quest, e esse vídeo ainda não
existe.** É o mesmo buraco que o `ITCH.md` aponta nas capturas, só que maior:
foto de menu sustenta uma página de loja, mas não sustenta um Reel. A tela
flutuando no salão é o argumento inteiro do projeto, e é a única coisa que as
duas redes querem ver.

O que já dá para publicar sem headset é o que está em `docs/loja/redes/`:
banner do canal, avatar, o carrossel de lançamento e o story. A thumbnail
também, como provisória — a definitiva é um quadro do próprio trailer.

O roteiro do que gravar está em `docs/loja/youtube.md`. Uma sessão de gravação
alimenta as duas redes: o trailer horizontal vai para o YouTube, e os mesmos
takes recortados em 9:16 viram os Shorts e os Reels.

### Gravar

Pelo próprio headset (botão de captura do Quest, ou o app Câmera) ou por
`adb shell screenrecord`. Três coisas que custam o take inteiro se esquecidas:

- **A gravação é o olho, e o olho não para.** Um olhar normal vira câmera tremida
  no vídeo. Cabeça parada, movimentos lentos, e a tela no centro do quadro —
  é dali que sai o recorte vertical.
- **Um take por plano**, de 10 a 20 s, com 2 s parados antes e depois. Montar a
  partir de uma gravação longa só é fácil para quem nunca tentou.
- **Confira o passthrough antes da sessão.** O quarto é composto pelo runtime
  depois do Godot (ver o commit do vidro), e dependendo do caminho de gravação
  ele pode sair preto. Grave dez segundos e assista antes de montar a sessão em
  volta dele.

Recorte para 9:16, com a tela no centro:

```bash
ffmpeg -i take.mp4 -vf "crop=ih*9/16:ih,scale=1080:1920" -c:a copy take-vertical.mp4
```

## Direitos autorais: aqui o risco é real

No `ITCH.md` o risco está "na próxima captura". **Nas redes, ele está em todo
quadro de vídeo**, e por três motivos que não valem na itch:

1. **O Content ID é automático.** Ninguém precisa reclamar: o YouTube compara
   imagem e som com o catálogo dos detentores e reivindica sozinho. Uma
   reivindicação tira a monetização ou bloqueia o vídeo; um pedido formal de
   remoção vira aviso no canal, e três avisos derrubam o canal.
2. **Vídeo de emulador é o alvo clássico.** A Nintendo já pediu a remoção de
   vídeos de emulação, e o que pesa contra é justamente mostrar jogo dela rodando
   fora do hardware dela.
3. **O som conta tanto quanto a imagem.** Uma música de SNES de fundo é
   reivindicada mesmo com a imagem de homebrew.

A regra que zera a questão é a mesma do `ITCH.md`, só que sem exceção: **tudo que
aparece dentro da tela é homebrew ou domínio público, nos cinco sistemas, e isso
inclui a thumbnail.** Prefira homebrew com licença explícita e dê o crédito do
autor na descrição e na legenda: custa uma linha e transforma um risco em
divulgação para outra pessoa.

E duas regras de conteúdo, não de imagem:

- **Nunca mostre nem diga onde baixar ROM.** É o que transforma vídeo de
  emulador em vídeo de pirataria, para a plataforma e para o detentor. O
  comentário fixado e as respostas prontas em `docs/loja/youtube.md` existem
  porque essa pergunta vai aparecer em todo post.
- **Nome de console e de jogo, sim; logo, não.** "SNES" e "Star Fox 64" no texto
  descrevem compatibilidade (uso nominativo, como no `ITCH.md`). Logo da
  Nintendo, da Sega ou da Meta numa thumbnail sugere vínculo que não existe.

Não é conselho jurídico; é a diferença entre uma pergunta em aberto e nenhuma
pergunta.

## Língua

- **YouTube em inglês**, com português pelo próprio site: em *YouTube Studio >
  Idiomas*, o idioma do vídeo é inglês, e título e descrição em português entram
  como tradução. Quem tem a conta em português vê o português, e o vídeo não
  carrega as duas línguas empilhadas como a página da itch precisa.
- **Instagram não tem esse campo**, e legenda em duas línguas empurra a segunda
  para depois do "mais", onde ninguém lê. Escolha uma por perfil: **inglês num
  perfil novo, só do projeto** (é o público do sideload, o mesmo argumento da
  itch); **português no seu perfil pessoal**, onde quem segue é quem já te
  conhece. Os dois textos estão em `docs/loja/instagram.md`, e a arte sai nas
  duas línguas.

## O que fica de fora

**O vidro do menu (Vídeo → Vidro) está no master e ainda não saiu em release.**
Não entra em material nenhum até sair: quem instala pela itch não o encontra, e
um post que mostra o que o APK não tem é o atalho mais curto para um comentário
de "cadê?".

Pela mesma razão, **Quest 2 e Quest 3 aparecem como "devem funcionar"**, nunca
como suportados, e o N64 não aparece com o GLideN64. Nas redes ninguém lê o
asterisco: o que o post mostra é a promessa inteira.

## Arte

```bash
CAPTURAS=<pasta> tools/gerar-arte-redes.sh pt   # -> docs/loja/redes/*.pt.png
CAPTURAS=<pasta> tools/gerar-arte-redes.sh en   # -> docs/loja/redes/*.en.png
```

| peça | medida | onde vai |
|---|---|---|
| `youtube-thumbnail.<l>.png` | 1280×720 | thumbnail provisória do trailer |
| `youtube-banner.<l>.png` | 2560×1440 | *Personalização > Branding > Imagem do banner* |
| `avatar.png` | 800×800 | foto de perfil das duas redes (sem texto, uma só) |
| `instagram-1..6.<l>.png` | 1080×1350 | carrossel de lançamento, nessa ordem |
| `instagram-story.<l>.png` | 1080×1920 | story, com o adesivo de link colado por cima |

O fundo das peças é o salão renderizado pelo `banner_sala.gd`, como na itch, e as
telas do carrossel são capturas do `test_ui`. Três coisas que a primeira versão
errou e que o script já corrige:

- **Texto sobre o render precisa de véu.** O teto preto é só um triângulo entre as
  linhas de neon, e a segunda linha da thumbnail caía em cima delas — o mesmo
  defeito que o banner da itch tinha mostrado. O véu desce do topo esmaecendo,
  porque uma tarja de borda dura parecia tarja, e não luz.
- **O menu aparece na língua em que o `test_ui` rodou.** Um post em inglês com o
  menu em português é o descuido que todo mundo nota. As capturas são tiradas uma
  vez por língua e guardadas fora do `user://`, porque a segunda execução
  sobrescreve a primeira:

  ```bash
  U=~/.local/share/godot/app_userdata/QuestRetro
  LANG=pt_BR.UTF-8 xvfb-run -a godot --xr-mode off --path app res://cenas/test_ui.tscn
  mkdir -p /tmp/ui-pt && cp $U/ui_menu_*.png /tmp/ui-pt/
  LANG=en_US.UTF-8 xvfb-run -a godot --xr-mode off --path app res://cenas/test_ui.tscn
  mkdir -p /tmp/ui-en && cp $U/ui_menu_*.png /tmp/ui-en/
  ```

  O `LANG` só decide quando o idioma está em Auto. Se as capturas saírem na
  língua errada, é o `config.cfg` do `user://` com um idioma escolhido à mão.
- **O `test_ui` precisa da GDExtension compilada** (o `template_debug`, ver
  "Build da GDExtension" no README), e o `banner_sala.gd`, num clone novo, do
  projeto importado (`godot --headless --path app --import`). Sem a importação, o
  erro é `Identifier "Sala" not declared`, que soa como bug no script e é só cache
  de classe que não existe ainda.

Cada slide do carrossel é uma frase e uma prova: o título afirma, a captura
mostra. **A frase tem de bater com a captura.** O slide de Input chegou a falar do
guidão de nave em cima de uma página de Input do SNES, que não tem guidão; trocar
a captura por uma do N64 exige ROM de N64 no `test_ui`, então a frase passou a
falar do que a imagem mostra.

## Depois de publicar

Ponha o canal e o perfil na página da itch (o campo *Links* dos metadados) e no
README, ao lado do link da itch. O caminho de volta importa tanto quanto o de ida:
quem chega pela loja quer ver o app rodando antes de instalar, e é o vídeo que
mostra isso.
