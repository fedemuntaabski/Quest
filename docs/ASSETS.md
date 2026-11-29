# Assets gráficos

Todo el arte es 16×16 px por tile: CC0 (0x72, Kenney, Tiny Creatures) o propio; licencias en `docs/CREDITOS.md`, verificadas por `tests/test_licencias.gd`. Originales intactos en `assets/art/_source/`; copias por categoría en `assets/art/{tiles,characters,enemies,items,ui}/` (las que usa el juego). **Desde juego-21 nada del runtime apunta a `_source/`** (`test_licencias` lo prohíbe; el export puede excluir la carpeta entera): las dos hojas enteras viven en `assets/art/tiles/dungeon_tileset_ii.png` (0x72, `Door`, `dungeon_tileset.tres`, uid conservado) y `assets/art/tiles/kenney_tiny_dungeon_packed.png` (Kenney: `Chest`, `Pickup`, 7 ítems, `props_tileset.tres`, `build_items`/`build_own_art`). Tras copiar, mantener PNG en Nearest / lossless / sin mipmaps (default del proyecto).

## Escala y celda lógica
- `ArtConfig` (`scripts/core/art/ArtConfig.gd`): `TILE_SIZE = 16`, `ART_SCALE = 2`, `CELL_TILES = 2`, `CELL_PX = 64`.
- **1 celda lógica de `MapLayout`/`MapGenerator` = 2×2 tiles de arte (16 px) dibujados ×2 = 64 px de mundo**. Coincide con `tile_size` de `resources/tilesets/placeholder_tileset.tres` (rejilla lógica oculta) y `RoomManager.DEFAULT_TILE_SIZE` (64). Sala máx 7×7 celdas = 14×14 tiles = 448 px de mundo (mazmorra-31; antes 5×5); `MapGenerator.SLOT_PITCH` = 9 celdas.
- Muro de 1 celda = 2 tiles (tapa + cara de 0x72); puerta `doors_leaf_*` (32×32) = 1 celda (`Sprite2D` hijo de `Door`, no tile); pasillo (1 celda) = 2 tiles de ancho.
- Sprites: dibujar con `scale = Vector2(ART_SCALE, ART_SCALE)`; colisiones/radios en px de mundo (arte × 2). Héroe 16×28 → 32×56 px.
- `tests/test_art_config.gd` falla si `CELL_PX`, el `tile_size` del tileset lógico y `DEFAULT_TILE_SIZE` divergen.

## Inventario por pack

### 0x72 DungeonTileset II v1.7 — `_source/0x72_DungeonTilesetII_v1.7/`
- Hoja completa 512×512 + `tile_list_v1.7` (nombre x y w h de cada frame) + 370 PNG sueltos en `frames/`.
- Atlas autotile: `atlas_floor-16x16` (112×112), `atlas_walls_low-16x16` (192×64), `atlas_walls_high-16x32` (384×128; y-offset 8 la mayoría).
- Animaciones (4 frames `_f0.._f3`): `*_idle_anim` y `*_run_anim`; `*_hit_anim` = 1 frame, solo héroes.
  - Héroes 16×28: knight_m/f, elf_m/f, dwarf_m/f, lizard_m/f, wizzard_m/f (idle 4, run 4, hit 1). Otros: angel, doc (16×16/…, idle/run).
  - Enemigos pequeños 16×16 (idle+run): goblin, imp, skelet, chort, masked_orc, orc_warrior, orc_shaman(idle/run), wogol, tiny_zombie, tiny_slug, pumpkin_dude (16×23), necromancer (16×23, 1 anim), zombie/ice_zombie/muddy/swampy/slug (1 anim de 4 frames).
  - Enemigos grandes 32×36: big_zombie, big_demon, ogre (idle+run).
- Ítems/props: chest_empty/full/mimic_open (3 frames), coin (4, 6×7), flask_* ×8 (16×16), bomb (3), crate, skull, 27 `weapon_*`, floor_spikes (4), lever_left/right, column (16×48), column_wall, hole, button_red/blue up/down, doors_* (frame left/right/top, leaf closed/open, 32×32), wall_banner ×4, wall_fountain (top/mid/basin, 3 frames), wall_goo, wall_hole, wall_edge_* / wall_outer_* / wall_top_* (piezas de muro), floor_1..8, floor_stairs, floor_ladder, ui_heart_full/half/empty.

### Kenney Tiny Dungeon — `_source/kenney_tinyDungeon/`
- `Tilemap/tilemap_packed.png` 192×176 = 12×11 = 132 tiles 16×16 (sin separación); `tilemap.png` con 1 px de separación; 132 PNG sueltos `Tiles/tile_0000..0131`; `Tiled/` (tmx/tsx), `Tilesheet.txt`, `Sample.png`.
- Contenido: suelos, muros, puertas, cofres, barriles/props, héroes (y algunos monstruos), armas, pociones.

### Tiny Creatures (Clint Bellanger) — `_source/tiny-creatures/`
- `Tilemap/tilemap_packed.png` 160×288 = 10×18 = 180 tiles 16×16; `tilemap.png` (1 px separación); `Kenney_tiny_dungeon.png` (hoja de referencia); 180 PNG en `Tiles/`; `Examples/`, `Tiled/`.
- Contenido: monstruos fantásticos (goblins, esqueletos, slimes, dragones, demonios, no-muertos) y animales; fuente extra de enemigos/jefes. **Todos miran a la derecha** (usar `flip_h` para izquierda). Sin animación (1 frame por criatura).

## Qué asset para qué (session/assets-3)
Recursos: `resources/sprite_frames/*.tres` (SpriteFrames), `resources/enemies/*.tres` (`EnemyType`), `resources/floors/enemy_pool_f1..f5.tres` (`EnemyPool`, enlazados en `default_floor_config.tres`). Se regeneran con `tools/build_characters.gd`; después se pueden ajustar a mano. Los sprites miran a la derecha (`CharacterVisual` hace `flip_h`).

| Uso | Asset |
|---|---|
| Guerrero / Mago / Pícaro / Paladín / Ballestero / Clériga | 0x72 `knight_m` / `wizzard_m` / `elf_m` / `dwarf_m` / `lizard_m` / `elf_f` (idle 4, run 4, hit 1; 16×28) + ataque y caída propios |
| Retrato HUD y popup | frame idle del héroe (Nearest, ×2); `portrait` PNG solo en selección de héroe |
| Piso 1 | 0x72 goblin, skelet, tiny_zombie |
| Piso 2 | goblin, skelet, tiny_zombie, imp, masked_orc + Tiny Creatures ojo flotante; pisos 2-4 + `pumpkin_dude` (Calabacero) y `swampy` (Curandero del Pantano), personajes-46 |
| Piso 3 | skelet, imp, masked_orc, orc_warrior, orc_shaman + TC lobo, calavera ígnea |
| Piso 4 | masked_orc, orc_warrior, chort, wogol, big_zombie (32×36) + TC ogro verde, demonio rojo, lobo |
| Piso 5 | chort, orc_warrior, ogre, big_demon (32×36), necromancer + TC dragón, demonio mayor, ogro |
| Comportamiento | cada `EnemyType.behavior` = Swarm/Sapper/Hunter; stats = variante × piso × multiplicadores del tipo |
| Reliquia | gema roja propia, celda 9 de `own/items.png` vía `Pickup.RELIC_REGION` |
| Brasas / Arma | 0x72 `coin` / `weapon_regular_sword` (`Pickup`, aún sin cablear) |
| Cofre (sala Botín) | Kenney `(5,7)` vía `Pickup`, aparece al descubrir la sala |
| Suelo / muros / puertas / escalera | ver etapa 2 (`docs/MAP_RENDER.md`) |
| HUD vida | `ui_heart_*` (pendiente) |

## Packs retirados por licencia (licencias-20)
`assets-4` sumó tres packs que ya no usa el juego ni versiona el repo (público). Copias solo locales, gitignoreadas: `_source/items_sheets/` (hojas de ítems y `pixelquest16` cave, autor/licencia desconocidos), `_source/super_pixel_effects/` (unTied Games: prohíbe distribuir el pack fuera de un juego), `_source/raven_fantasy_icons/` (licencia desconocida, nunca usado) y las copias normalizadas en `_rejected/licencia/` (`armor/`, `weapons/`, `items/{chests,consumables,potions,books,cave_gems}.png`, `vfx/` con los 42 FX). El historial de git anterior a `licencias-20` todavía los contiene (ver `docs/CREDITOS.md`).

## Arte propio — `assets/art/own/` (licencias-20)
Generado por `tools/build_own_art.gd` (headless, determinista):
| Archivo | Contenido |
|---|---|
| `own/items.png` | fila de celdas 16×16, orden `OWN_CELLS`: 7 armaduras (escudos Kenney `tile_0101`/`0102` re-coloreados por material), grimorios de brasas y mareas, gema de la Reliquia (celda 9), espadas de jade y oro (Kenney `0105`/`0106` re-coloreadas) |
| `own/vfx/*.png` + `index.json` | 11 tiras horizontales a 15 FPS: `own_slash` (32 px, 6 frames, blanco teñido por código), `own_sparks_yellow`, `own_smoke_brown`, `own_sparkle_green` (32 px), `own_ring_{red,blue,violet,green,gold}` (40 px, 8 frames), `own_flame_gold` (llamas + brasas, 40 px) y `own_portal_red` (anillo que se cierra, 40 px) (las 3 últimas de juego-21) |
| `own/src/*.ase`, `own/src/vfx/*.ase` | fuentes editables en LibreSprite (ver abajo) |

**Retoque a mano con LibreSprite** (`E:\LibreSprite`, GPL: la herramienta no afecta la licencia del arte): `tools/libresprite.sh import` crea los `.ase` (no pisa los existentes; cada FX entra como animación de un frame por cuadro), se retocan en LibreSprite, `tools/libresprite.sh export` escribe los PNG del juego y actualiza `index.json` (frames y tamaño). Con un `.ase` presente, `build_own_art.gd` ya no regenera ese PNG: para volver a la versión por fórmula, borrar el `.ase`. Ida y vuelta verificada exacta al píxel. `items.png` no cambia de ancho sin tocar `OWN_CELLS`, `build_items.gd` y `Pickup.RELIC_REGION`.

## Tamaños
- Ítems e íconos: celdas 16×16, dibujadas a `ArtConfig.ART_SCALE`. FX: frames de 32–40 px, misma densidad de píxel (×2).
- `tests/test_assets_art.gd`: hojas en celdas de 16 px, cada hoja de `vfx_config.tres` presente en `own/vfx/index.json`, frames dentro de la hoja, `.import` lossless sin mipmaps.
- `tools/normalize_assets.gd` ahora solo genera los `placeholder_*` de `assets/art/ui/`.

## Ítems (session/assets-4)
`ItemData` (`scripts/core/items/`) + 18 `.tres` en `resources/items/` (6 espadas, 7 armaduras, 3 pociones, 2 grimorios) y `item_catalog.tres`; se regeneran con `tools/build_items.gd` (tabla id → hoja/celda; desde `licencias-20` las hojas son Kenney `tilemap_packed.png` y `own/items.png`: espadas y pociones Kenney, espadas de jade/oro, armaduras y grimorios propios) y se pueden editar a mano. Modificadores solo con stats existentes: `hp` (vida máx.), `attack_damage`, `attack_interval` (delta en s).
- **Sin sistema de equipo**: los ítems no se aplican a los héroes. Se muestran: `Pickup.item` (ícono; en un cofre flota encima), cofre de sala Botín (`Main2d._roll_chest_item`, sorteo por rareza sembrado por piso+sala), y sección "Hallazgos" de solo lectura en `CharacterPopup` (`PlayerStats.found_items`, se vacía al empezar partida). Equipar/aplicar modificadores queda para una sesión de diseño aparte.
- Test: `tests/test_items.gd`.

## VFX en juego (balance-4, arte desde licencias-20)
Escenas en `scenes/vfx/*.tscn` (slash_arc, projectile_trail, impact_sparks, heal_glow, buff_aura, death_dust, damage_flash) usadas por `VfxManager` (`resources/vfx/vfx_config.tres`). Hojas de `assets/art/own/vfx` por uso: tajo `own_slash`, chispas `own_sparks_yellow`, curación `own_sparkle_green`, ataque+ `own_ring_red`, escudo `own_ring_blue`, obras `own_ring_violet`, nivel `own_ring_green`, polvo de muerte `own_smoke_brown`. Partículas: cuadrados de 1-2 px de arte, Nearest, color = `CharacterData.vfx_color`.

**juego-21** sumó (todos desde el host; `VfxManager.play` los reenvía a los clientes por el evento `fx`): `room_lit` (`own_flame_gold`, al encender una sala, `RoomZone.try_light_up`), `relic_pickup` (`own_ring_gold`, `RelicController.confirm_pickup`), `enemy_spawn` (`own_portal_red`, `EnemyManager._spawn_enemy`: invasiones y oleadas de extracción), `door_dust` (`own_smoke_brown` ×1.3, al abrir una puerta). Captura: `tests/tools/shot_juego21.gd`.

## Animaciones (juego-21; cuadros propios desde personajes-46)
0x72 trae solo `idle`/`run` (+ `hit` de 1 cuadro en héroes) y Tiny Creatures 1 cuadro. **personajes-46:** los 6 héroes tienen cuadros propios de ataque y caída en `assets/art/own/characters/<prefijo>_{attack,fall}.png` (4 cuadros de 48×44 cada tira, el cuerpo 16×28 en el lugar del idle para que los pies no se muevan; `index.json` con tamaño y FPS: ataque 20, caída 12). Los arma `tools/build_personajes_art.gd` con el cuerpo y el arma de 0x72 (espada, bastón, daga, martillo, arco, maza; estilos tajo, conjuro, estocada, disparo con su traza o destello en la paleta del arma) y se retocan en LibreSprite: `tools/libresprite.sh import` crea `own/src/characters/*.ase`, `export` escribe los PNG y corre `frames`, que reescribe `resources/sprite_frames/hero_<prefijo>.tres` (idle/run/hit + attack/fall como AtlasTexture). Con el `.ase` presente la herramienta ya no pisa esa tira. `build_characters.gd` ya no hornea héroes.
- **heroes-48:** las 12 tiras redibujadas en LibreSprite: armas más chicas con su propio dibujo en vertical, diagonal y horizontal (espada, martillo, maza, daga, bastón y arco ya no se cortan en el borde del lienzo), media luna en vez de puntos en el golpe, estocada del Pícaro con brazo y daga adelante, arco tensado con flecha, y contorno continuo de 1 px en los cuadros girados de la caída. Antes y después a 6x en `capturas/heroes-48/arte/lado_*.png`.
- **Ataque**: `CharacterVisual.lunge(dir)` toca la animación `attack` si existe (estado ATTACK, un ciclo) y además el paso de 5 px. Enemigos: solo el paso.
- **Caído/reanimado**: con `fall`, `set_downed()` la toca y se queda en el último cuadro (tumbado) + gris; sin `fall`, el vuelco de 90° de antes. `is_lying()` vale para los dos.
- **Muerte de enemigo**: `spawn_corpse()` (copia que se vuelca y desvanece) + `death_dust` + `enemy_death` (`own_death_soul`, un alma que sube). Golpe del héroe: `hit_burst` (`own_hit_burst`, teñido con el color del héroe) en vez de las chispas.
- Velocidades sin cambio: `idle` 6 FPS, `run` 10 FPS.

## Íconos propios (personajes-46)
`tools/libresprite_icons.js` (`tools/libresprite.sh icons`) dibuja en LibreSprite, con la paleta y el contorno de 2 px de Kenney: habilidades (12), recursos (`own/resources/{hp,iron,food,lore,embers,lock}.png`, los usa `StatIcon`; los polígonos quedan de respaldo), las 7 Obras (`own/buildings/<id>.png`, `BuildingDef.icon_path`: menú y **la Obra construida en el mapa**, `Building.art` ×2 sobre una base de su color) y un ícono por tipo de mejora de clase (`own/perks/<mod>.png`, `HeroPerk.icon` = su primer mod). Retoque: abrir el `.ase` y `export` (no volver a correr `icons`, que regenera todo desde el script).

## Muros (juego-21)
`MapVisualConfig.wall_wear_density` (0,1): caras de ladrillo lisas de salas y pasillos dibujadas como `wall_hole_1/2` de 0x72 (`DungeonTiles.WALL_WEAR`), con su propio stream (`hash([seed, "wall_wear"])`), así los banners de una semilla no se mueven. Los banners ahora son sólidos (antes eran la única cara sin polígono de la capa `wall`). Los bordes laterales finos de 0x72 (`wall_edge_*`) no están en la rejilla de 16 px de la hoja (y = 120/136/152/168): quedan fuera; los laterales siguen siendo relleno sólido.

## Interior de las salas (mazmorra-31)
`assets/art/own/dungeon_decor.png`: fila de 18 celdas de 16 px, orden `OWN_DECOR` en `tools/build_own_art.gd` (= `DungeonTiles.PIT/RUG/SLABS/RUBBLE`): pozo de 1 celda (4 tiles, suelo 0x72 alrededor), alfombra nine-slice (rojos de los estandartes 0x72, apagados), 2 losas, 3 escombros. Paleta de 0x72 (`222222`, `21141b`, `483b3a`, `775c55`, `aa8d7a`, `d3bfa9`). Hornear: `build_own_art.gd` → `build_tilesets.gd` (fuente 2 de `dungeon_tileset.tres`, uid conservado).

**mazmorra-32:** la hoja crece a 47 celdas + 2 filas: antorcha, brasero y velas (4 cuadros cada uno, tiles animados), 2 estanterías y cadenas (sobre la cara del muro), grilletes, 2 huesos, 2 telarañas, 2 grietas, charco, 2 sangres, 2 musgos, catre (2 celdas) y, en las filas 1–2, el altar 32×32 activo y usado (`DungeonTiles.ALTAR_REGION`, `Sprite2D` de `AltarShrine`). Paleta 0x72 + fuego, hierro, madera, sangre, musgo y agua (`DECOR_PAL`). Alfombra más apagada, borde cercano del pozo iluminado, losas con motas. **Fuente: `own/src/dungeon_decor.ase`** (`tools/libresprite.sh import/export`, ida y vuelta exacta al píxel): `build_own_art.gd` ya no regenera la hoja; después de exportar, `build_tilesets.gd` (y reabrir el editor o `--editor --quit` para reimportar el PNG antes de hornear). Columnas: 0x72 `column` (16×48) de la hoja ya copiada. Ícono de Taller: `items/weapon_hammer.png` (0x72).
