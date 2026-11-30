# Menús: estilo visual (menu-33)

Cómo se ven el menú principal y todo su recorrido (ranuras, continuar, modo de red, héroes, Opciones, Créditos, sala de espera, pausa, diálogos). La navegación no cambió: `MainMenuFlow` sigue igual; esto es solo la capa visual.

## Piezas

| Pieza | Archivo | Qué hace |
|---|---|---|
| Paleta | `QuestPalette` (`CRYPT_*`, `RELIC_GOLD*`, `AGED_GOLD`, `EMBER`, `BANNER_RED*`) | piedra azul-verdosa de las ilustraciones, dorado de la gema, rojo de estandarte para peligro |
| Placa (botón) | `UiStyles.style_plaque_button(btn, danger, font_px, marker)` | piedra oscura, borde izquierdo más grueso, dorado envejecido (rojo si `danger`); hover = piedra cálida + resplandor de brasa (sombra); foco = anillo dorado pálido por encima del estado. Fuente EB Garamond vía `Accessibility.font`. |
| Marcador | `MenuButtonDecor` (hijo **interno** del botón, no sale en `get_children()`) | rombo dorado a la izquierda que se enciende en llama con hover/foco + subrayado que se extiende; parpadeo en tiempo real, fijo con `Accessibility.reduce_flashes` |
| Botón sin marcador | `UiStyles.style_menu_button` | la misma placa sin marcador ni fuente: pausa, pantallas de fin, diálogos |
| Marco | `UiStyles.style_menu_frame(panel)` + `MenuFrameDecor` | panel casi negro con borde dorado fino, filete interior, esquinas en L con rombo y muesca arriba al centro. Dibuja sobre el rect del panel aunque el `PanelContainer` lo ubique dentro de los márgenes. |
| Título | `UiStyles.style_menu_title(label, px)` + `add_ornament_after` / `MenuOrnament` | Almendra SC dorado pálido con halo de brasa; regla dorada con rombo debajo |
| Campos, sliders, pestañas | `style_menu_field`, `style_menu_slider`, `style_menu_tabs`, `style_menu_controls(root)` | pozos oscuros con borde dorado; `style_menu_controls` recorre una página (Opciones) |
| Cartas de héroe | `UiStyles.build_card_style("normal"/"hot"/"picked"/"taken")` | selección de héroes y sala de espera |
| Diálogos Godot | `UiStyles.style_menu_dialog(dialog)` | "Partida en curso", guardado dañado, versión distinta |
| Fuente base | `UiStyles.menu_font_theme()` | Theme con solo `default_font` (sin tamaño, el escalado de texto sigue andando) para Opciones y sala de espera |
| Fondo animado | `MenuBackdrop` (`scripts/ui/menus/`) | ilustración ajustada como *cover*, parallax leve contra el mouse (`parallax_px`), resplandores aditivos que parpadean en `flames` (x, y en la imagen 0..1, z = radio / alto), pulso lento en `gem`, brasas que suben, viñeta y `tint` opcional. Tiempo real; solo lee la posición del mouse. |
| Transiciones | `MenuTransitionFX.play_panel_in/out`, `play_stagger_in` | panel: escala 0,97→1 + fundido mientras se dibujan las esquinas; columna: entrada escalonada desde la izquierda |

**Regla del RNG:** `CPUParticles2D` toma del RNG global al arrancar. Opciones vive escondido dentro de la pausa y los tests generan pisos con `seed()` → `randi()`: `MenuBackdrop` crea las brasas recién la primera vez que se ve (y con semilla fija si el motor la ofrece). `test_menu_estetica` lo comprueba.

## Pantallas

| Pantalla | Fondo (`MenuBackdrop`) | Notas |
|---|---|---|
| Menú principal | `menu_cripta.png`, llamas en la antorcha y los dos braseros, gema del altar | título QUEST arriba a la izquierda, lema, columna de placas a la izquierda sobre una sombra en degradé (`LeftShade`), Salir en rojo, versión abajo a la derecha, perfil de Steam arriba a la derecha. Con una subpantalla abierta el título se desvanece y la sombra baja. |
| Ranuras, modo de red, Créditos | la cripta del menú (Créditos con tinte oscuro) | marco + título + ornamento; borrar ranura = placa roja sin marcador |
| Selección de héroes | `menu_armeria.png`, dos braseros | cartas de piedra (doradas al elegir), vista previa enmarcada |
| Opciones | `menu_estudio.png`, velas y farol | pestañas en placa, páginas en pozo; también dentro de la pausa |
| Sala de espera | `Lobby Multijugador.png` con tinte frío y viñeta | falta una ilustración del mismo estilo (ver `PLAYTEST.md`); a texto ×1,5 es más alta que la pantalla y se desplaza |
| Pausa | ninguno (desenfoque del juego) | `PausePanel` es un `Panel` fijo (560×500 en el `.tscn`); `PauseMenu._fit_panel_to_content` lo agranda al mínimo de `PauseVBox` + márgenes cuando el texto crece (menu-34) |

## HUD

Arriba a la izquierda: rótulo del piso + `ObjectivePanel` + `HelpCard`. Arriba a la derecha: `HeroPortrait`s (vida, radial de habilidad, consumibles, revivir) → `CharacterPopup` (heroes-48: tabla, niveles y habilidades a `BODY_FONT` 20 px, dos columnas de 660 px; sin scroll a 720 ni a 1080 ×1,5, `test_heroes_nuevos`). Abajo al centro: `BottomBar` (`BuildingMenu` con `ResearchPanel` dentro de su marco, sobre recursos + botones de obra + contador de Mochila). Abajo a la derecha: `Minimap`; FPS abajo a la izquierda. Solo online: `PlayerList`, `ChatPanel`, señales en el mapa. Arriba al centro: `HintPanel` (pistas, rechazos, Invasión/Oleada, bestiario; fondo opaco propio, 440 px × escala de texto hasta 640, se reajusta en diferido tras el reacomodo de líneas; `test_barrido_ui._check_hint_card`).
## Verificación

- Números del fondo, marcador y transiciones: mirados en movimiento por el dueño en menu-34 y aprobados tal cual (no tocarlos sin otra prueba a ojo).
- `tests/test_estabilizar.gd`: el panel de pausa contiene sus botones, también con fuentes ×1,5.
- `tests/test_menu_estetica.gd`: placas y marcadores en el menú y subpantallas, marcos, mapeo *cover* del fondo, tamaño de fuente, marcador fuera de `get_children()`, foco enciende/apaga el marcador, RNG intacto.
- `tests/tools/shot_barrido.gd` (capturas 720p / 1080p / texto ×1,5; espera en tiempo real porque guardar un PNG de 1080p puede tardar casi un segundo).
- `tests/tools/recorrido_menu.gd`: ventana real, clics y teclas de verdad por todo el menú hasta Salir (respalda y restaura `user://slot_*`).

## Equipo y Bestiario (reliquia-49/50)

- **Ficha, espacios:** un espacio vacío muestra el ícono apagado de su tipo y un marco de color por tipo (`ItemData.SLOT_COLORS`: rojo arma, azul armadura, violeta talismán, verde consumible). En la Mochila, lo que el héroe no puede llevar se ve apagado y dice por qué (`EquipmentSection`, `test_inventario_claro`).
- **Bestiario:** se abre desde la pausa también en partida (`BestiaryPanel`). Pestañas **Enemigos** (dice a qué va cada uno) y **Objetos** (los encontrados con sus datos; los demás, silueta y «???»).
- **Reliquia:** barra sobre la gema (dorada; roja con 3 grietas) y «-1 Brasa» encima. En la barra de recursos (balance-51), el número de Brasas en rojo parpadeando y «-1» arriba; con «Reducir destellos», rojo fijo.
- Capturas: `tests/tools/shot_reliquia.gd -- <dir> 1080`.
