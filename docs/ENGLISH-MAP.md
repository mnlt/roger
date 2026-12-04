# Spanish → English: Roger's internal vocabulary

One table, used everywhere (code identifiers, JSON keys and values, the catalog, prompts, events, tests). No backward compatibility: old videos may stop opening.

## Pieces, keys, properties
montaje → layout · pieza → piece · piezas → pieces · cambios → changes · cambio → change · camara → camera · imagen → image · texto → text · lista → list · subtitulos → captions · fondo → background · filtro → filter · transicion → transition · sitio → place · tamano / tamaño → size · ve → seen · estilo → style · entra → enter · sale → exit · encargo → task · atajo → shortcut · atajos → shortcuts · pedido → order · rol → role · titulo → title · rotulo → label · parrafo → paragraph · fichas → chips · borde → outline · sombra → shadow · transparencia → opacity · interlineado → line_spacing · espaciado → letter_spacing · alineacion → align · grosor → weight · fuerza → strength · marcas → marks · flujo → flow · tipo → type · letra → font · velocidad → speed · dentro → closeness · forma → shape · segundos → seconds · copia → copy · dura → duration · proporcion → ratio · hueco → gap · cursiva → italic · mayusculas → uppercase · adapta → fit · que → what · busca (key) → search · con → with · hasta → until · desde → from · antes → before · donde → where · inicio → start · final → end · despues → after

## Places
arriba → top · abajo → bottom · izquierda → left · derecha → right · centro → center · completa / completo → full · cara → face · un poco arriba → high · un poco abajo → low · mitad → half · mitad arriba → top half · mitad abajo → bottom half · esquina → corner · caja → box · fuera → off · entera → whole · encima de subtitulos → above captions · al lado → beside · a la izquierda → to the left · a la derecha → to the right
Combinations word by word: arriba izquierda → top left, centro derecha → center right, abajo izquierda → bottom left…

## Sizes and amounts
mini → mini · pequena / pequeña / pequeño → small · mediano / media → medium · normal → normal · grande → large · muy grande → huge · cerca → close · muy cerca → very close · poca → low · mucha → high · no → none (as an amount) · nada → none · uno → one · numeros → numbers · puntos → dots · lenta → slow · rapida → fast · fina → thin · negrita → bold · muy negrita → heavy · junto → tight · amplio → wide

## Shapes, motion, looks
recta → sharp · suave (shape) → soft · redonda → round · circulo → circle · cuadrado → square · retrato → portrait · aparece → appear · desliza → slide · desliza izquierda/derecha/arriba/abajo → slide left/right/up/down · crece → grow · corte → cut
Zoom: suave → gentle · fuerte → strong · dramatico → dramatic · corte → punch · empuje → push · sacudida → shake
Color looks: ninguno → none · blanco y negro → black and white · calido → warm · frio → cool · cine → cinema · vivo → vivid · apagado → muted · contraste → contrast · suave → soft (noir, sepia, vintage unchanged)
Fades: fundido → crossfade · negro → black · blanco → white · desenfoque → blur
Fonts: moderna → modern · neutra → neutral · geometrica → geometric · futurista → futuristic · redonda → rounded · humanista → humanist · clasica → classic · libro → book · elegante → elegant · moda → fashion · robusta → sturdy · condensada → condensed · cartel → poster · solida → solid · maquina → typewriter · codigo → code · manuscrita → handwritten · caligrafica → calligraphy · rotulador → marker · grabada → engraved (industrial, comic, retro unchanged)
Colors: negro black · blanco white · gris gray · rojo red · azul blue · amarillo yellow · verde green · rosa pink · naranja orange · morado purple · marron brown · turquesa turquoise · "X vivo" → "bright X" · "X suave" → "soft X"

## Ops (what Claude asks)
pon → set · quita → remove · repite → repeat · unrepite → unrepeat · pega → paste · despega → unpaste · ajusta → adjust · busca → search · cambia → change · guarda → save · exporta → export · siempre → default (a style for every video, from now on) · vuelve → return · always (unchanged: a note for every video)

## Kinds of cut / words
pedido → order · desliz → slip · muletilla → filler · repeticion → repetition

## App actions (Claude's "app")
deshaz → undo · graba → record · nuevo → new · sigue → continue · original · videos · atajos → shortcuts · galeria → gallery · uso → usage · ayuda → help · sugerencias_si → tips_on · sugerencias_no → tips_off · idioma: → language: · micro: → mic: · camara: → camera:

## Events (ask_kind, learned, lesson steps)
imagen → image · sitio → place · texto → text · lista → list · formato → format · quitar → remove · repetir → repeat · pausa → pause · mover → move · silencios → silences · recorte → crop · buscar → search · montaje → layout · titulo → title · veces → times · filtro → filter · transicion → transition · atajo/atajos → shortcut/shortcuts · asgo → ask_recording

## Code names
Montador → Assembler (Montador.swift → Assembler.swift, montador.txt → assembler.txt, montadorAsk → assemblerAsk; Editor.swift already exists and keeps its name), and any Spanish identifier (pon, sitio, hasta, segundos, con…) to its English word above.

## Added during the rename
Keys and values: tras → after · escala → scale · yo → me · nombre → name · hay → found (image finder) · falta → missing · red → network (where they'll post it) · ambas → both · nueva1 → new1 (an image to look for) · otra → other
Crop: que → what · caja → box · quita → remove (with top/bottom/left/right) · bordes → edges · proporcion → ratio · cuadrada → square · muy vertical → very vertical · muy horizontal → very horizontal · acerca → closer · aumento → magnify · mueve → move
Image search: tipo → type (persona → person, foto → photo)
Swapping an image (op change): de → from · a → to. A pasted video's words: desde → from, hasta → to
Places next to another piece: debajo de X → below X · encima de X → above X · a la izquierda de X → to the left of X · a la derecha de X → to the right of X · al lado de X → beside X · entre X y Y → between X and Y · sin fondo → no background
Ops: cerca (the camera moves in and stays) → close · vuelve → return
How the camera is drawn: fuera → off · mitad → half · esquina → corner · entera → whole · caja → box
Prompt placeholders: {{estilos}} → {{styles}} · {{paleta}} → {{palette}} · {{valores KEY}} → {{values KEY}}
Swift names where the English word would clash: pon → props (its JSON key is "set") · sitio → placeName · tamano → sizeName (on Item, which already has place and size) · donde → place on Pasted (its JSON key is "where") · pega → pastes (its JSON key is "paste")
