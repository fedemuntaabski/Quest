# Personajes de Quest — héroes, enemigos y Reliquia

Archivo de referencia para otras sesiones. **Todo sale del código y los `.tres` de `session/refactor-2` (`41a44ab`)**; lo que no existe se dice "no existe". Valores base = piso 1, sala normal, nivel 1. Las rutas son relativas a la raíz del repo; las referencias `archivo:línea` son de este commit. Los números derivados (DPS, HP a nivel máx., stats de enemigos tras multiplicadores) se calcularon con las fórmulas del código (`Enemy.resolved_*`, `UpgradeConfig`, `FloorConfig`) y se contrastaron con `docs/BALANCE.md`.

> **Actualizado en `session/heroes-9`** (§1 y §5; §2-§4 sin cambios salvo lo marcado). Resumen:
> - Combate: un solo objetivo y el Mago a distancia con proyectil.
> - Velocidad por héroe.
> - Habilidades con nombre, descripción e ícono en datos (`AbilityData`), con botón en el retrato.
> - Héroe caído y reanimación.
> - Reclutamiento en la sala Prisionero, con un grupo de hasta 4.
> - Descanso que cura por tiempo.
> - Ajustes: Pícaro con vida 16 y Paladín con +8 de vida por nivel.
>
> Detalle de números en `docs/archive/BALANCE_HISTORIA.md`, sección "Héroes vs enemigos".

> **personajes-46**: 6 héroes (`CharacterDatabase.CHARACTER_PATHS`), cuadros propios de ataque y caída (`docs/ASSETS.md` «Animaciones»), ficha «Libro abierto» y dos enemigos nuevos (ver «Ballestero», «Clériga» y `docs/ENEMY_TARGETING.md`).

Índice: [1 Héroes](#1-héroes-jugables) · [2 Enemigos](#2-enemigos) · [3 La Reliquia](#3-la-reliquia) · [4 Tablas comparativas](#4-tablas-resumen) · [5 Inconsistencias y faltantes](#5-inconsistencias-o-datos-faltantes)

---

## 1. Héroes jugables

### Cómo funciona un héroe (común a los 4)
- **Datos**: `CharacterData` (`scripts/core/stats/CharacterData.gd`), un `.tres` por héroe en `resources/characters/` (`warrior`, `mage`, `rogue`, `tank`), registrados en orden fijo en `CharacterDatabase.CHARACTER_PATHS` (`scripts/core/stats/CharacterDatabase.gd:9`). Hay `party_config.tres` (`PartyConfig`) solo como grupo por defecto si no hubo selección en `HeroSelectMenu`.
- **Escena**: una sola, `scenes/entities/Player.tscn` (`Player.gd`), con `AnimatedSprite2D` (`CharacterVisual`), `Stats` (`CharacterStats`), `Hurtbox` (capa 3 `player_hurtbox`), `Hitbox` (máscara capa 4 `enemy_hurtbox`, AoE circular), `Camera2D` (`GameCamera`, solo la usa el primer héroe). `Player.configure(data)` aplica `base_hp`, ataque, rango, sprite y habilidades en `_ready()` (`Player.gd:40-57`).
- **Combate**: automático, sin input. El `Hitbox` es un círculo de radio `attack_range`. Cada `attack_interval` s golpea **solo al enemigo más cercano** dentro del círculo (`HitboxComponent.single_target`, desde heroes-9).
  - `CharacterData.attack_style`: con **RANGED** (el Mago), el golpe sale como un `Projectile` (`scripts/core/combat/Projectile.gd`, `projectile_speed` 900 px/s de tiempo de juego) y el daño entra al impactar.
  - El Golpe Furtivo y la Catapulta siguen siendo de área.
  - Feedback al recibir daño (héroe y enemigo): destello blanco + retroceso breve del sprite (`CharacterVisual.knockback`, 6 px, solo visual). Los enemigos dañados muestran una barra de vida sobre la cabeza (`Enemy._draw`, colores de `HealthBarStyle`).
- **Daño recibido**: los enemigos pegan por contacto (1 golpe/s); `HeroAbilities.incoming_damage()` aplica pasiva y escudo, mínimo 1 (`HeroAbilities.gd:70`). **No existe stat de defensa/armadura**: solo `damage_taken_mult` (escudo temporal) y las pasivas.
- **Velocidad de movimiento**: `MoveAction.DEFAULT_SPEED_PX = 420` px/s × `CharacterData.move_speed_mult`. Valores: Pícaro ×1,2 = 504, Paladín ×0,9 = 378, el resto ×1. El portador de la Reliquia además va a ×`FloorConfig.carrier_speed_mult` (`PlayerActionController._walk`).
- **Movilidad** (juego-22, `tests/test_movilidad.gd`): clic derecho en una zona → `NetCommands` "move" → `PlayerActionController.move_heroes`. El camino sale de `RoomManager.find_zone_path`, que solo usa zonas descubiertas: una zona con niebla o desconocida se rechaza sin mover a nadie ("Sala sin descubrir"), y la zona propia no hace nada. El héroe se desliza de centro en centro con un solo tween (sin saltos), y `enter_zone()` salta una vez por cada zona que cruza, en orden; al llegar queda en el centro exacto de la zona. Tiempo de juego = Σ tramo / (420 × `move_speed_mult` × 0,85 si lleva la Reliquia). No hay ítems ni perks de velocidad. **Una orden nueva reemplaza la caminata en curso** (juego-35): el héroe vuelve al centro de la zona donde está y sigue al destino nuevo, con un solo tween (sin teletransporte). Antes la segunda orden se descartaba, y por clic sin aviso. Cada clic que no se vuelve orden deja una línea `Click ignored: <motivo>` en el log (`QuestLogger`, categoría MAP). Un héroe caído no recibe órdenes; reanimado vuelve a caminar. Con la pausa táctica (`Engine.time_scale` 0) o la de menú el deslizamiento se congela y sigue al reanudar. Durante la extracción se camina, pero no se abren puertas. Héroes en la misma zona comparten el punto lógico; el sprite se corre `PartyConfig.sprite_offset` (±18 / ±54 px en horizontal) y en un pasillo vertical el corrimiento gira y va a lo largo (antes los héroes 3 y 4 quedaban fuera de los muros). Los enemigos persiguen la zona del héroe más cercano y lo siguen cuando cambia de zona.
- **Caído** (heroes-9): a 0 de vida el héroe **no muere**.
  - Queda tumbado y gris en su sala, con un aro rojo, sin atacar y sin hurtbox (`Player._set_downed`).
  - Sale de la selección y su retrato muestra "Caído" y un botón "Reanimar (N Comida)".
  - **Reanimar**: clic izquierdo sobre el caído, el botón del retrato o el del popup. Exige un héroe vivo en su misma sala y `UpgradeConfig.revive_cost` de Comida (15 + 5 por piso). Vuelve con el 30 % de su vida (`revive_hp_pct`). API: `PlayerStats.revive_hero`, `get_revive_block_reason`, señales `hero_downed`/`hero_revived`.
  - Si el piso termina con el héroe todavía caído, **se pierde** para el resto de la partida (`FloorManager._lose_downed_heroes` → `GameSession.lost_ids`).
  - **Derrota**: todos los héroes caídos a la vez, o la Reliquia destruido.
- **Habilidad activa**: tecla **Q** (`hero_ability`) para todos los héroes seleccionados, o el botón del retrato (`AbilityButton`). El botón muestra el ícono, el cooldown radial y el estado "lista" (borde dorado que late + "Q").
  - Corre con tiempo de juego: la pausa táctica congela los cooldowns.
  - Intentarla en pausa dice "No se puede en pausa táctica" (`HeroAbilities.get_block_reason`).
  - Una pasiva y una activa por héroe. `AbilityData` trae `display_name`, `description` (con `{value}`/`{value_pct}`/`{duration}`/`{cooldown}`/`{radius}`, que `HeroAbilities.describe()` rellena con los números reales, perks incluidos) e `icon`.
- **Selección**: se eligen 2 de 4 en `HeroSelectMenu` (guardado en `GameSession`). `SelectionManager` maneja la selección múltiple y los grupos 1–3.
  - **Clic izquierdo** = seleccionar o interactuar; **clic derecho** en una sala o puerta = mover.
  - F1–F4 seleccionan a los héroes 1–4 (con Ctrl, suman o quitan). Ctrl+1..3 asigna un grupo, 1..3 lo recupera, y la doble pulsación centra la cámara.
  - Botón medio arrastrado = mover la cámara; sin arrastre, enciende o apaga la sala.
- **Reclutamiento** (heroes-9): una sala **Prisionero** (`RoomType.PRISONER`, chance 0,5, máx. 1 por piso, sin enemigos) tiene una celda con un héroe que no está en el grupo.
  - El candidato sale de `GameSession.get_recruit_candidates`: ni elegido, ni reclutado, ni perdido.
  - Con un héroe vivo en la sala, clic izquierdo en la celda y pagar **20 Hierro o 15 Comida** (+5 por piso): se une al instante con su retrato.
  - En los pisos siguientes vuelve gracias a `GameSession.recruited_ids`.
  - Grupo máximo: **4** (`GameSession.MAX_PARTY`). Con el grupo lleno o sin candidatos, la celda está vacía.

### Fichas
Sprites 0x72 `16×28` (idle 4 f, run 4 f, hit 1 f), dibujados ×2 (`ArtConfig.ART_SCALE`). Todos tienen: ataque ✘, muerte ✘ (ver `docs/ASSETS_AUDITORIA.md` §5). Retratos 1024×1024 en `assets/portraits/`.

#### Guerrero — `warrior`
| Campo | Valor | Fuente |
|---|---|---|
| Rol | "Primera línea" | `warrior.tres` |
| Sprite | `resources/sprite_frames/hero_knight_m.tres` · retrato `assets/portraits/guerrero.png` | |
| Vida | **26** | `base_hp` |
| Estilo / velocidad | cuerpo a cuerpo · 420 px/s | `attack_style`, `move_speed_mult` |
| Ataque | **4** de daño cada **1.2 s** (DPS 3.33 por objetivo), radio **150** px | `attack_damage/interval/range` |
| Defensa / velocidad | no existe (420 px/s común) | |
| Pasiva "Piel de Hierro" | `DAMAGE_REDUCTION_PCT` 0.2: ignora **20 %** del daño recibido, siempre | `warrior_passive.tres` |
| Activa "Grito de Guerra" | `TEAM_ATTACK_BUFF` 0.5: héroes **vivos de su misma sala** (él incluido) ×1.5 de daño durante **8 s**; cooldown **25 s**; VFX `buff_attack` | `warrior_active.tres` |
| Color VFX | (0.92, 0.36, 0.26) | |

#### Mago — `mage`
| Campo | Valor |
|---|---|
| Rol | "Saber y Obras" |
| Sprite | `hero_wizzard_m.tres` · `assets/portraits/mago.png` |
| Vida | **18** |
| Ataque | **3** cada **0.9 s** (DPS 3.33), radio **220** px (el mayor), **a distancia** (proyectil, heroes-9) |
| Pasiva "Mente Analítica" | `LORE_ON_DISCOVERY` 2: **+2 Saber** cada vez que se descubre una sala (`FloorManager.on_room_discovered`) y `research_discount` 0.1: **−10 % al costo de la Investigación** mientras está en pie (`ResourceManager.research_cost`, juego-36) |
| Activa "Bendición de las Obras" | `BUILDING_BLESSING` 1.0: solo **Obras que funcionan** (`Building.is_working()`, juego-36) de su sala: torres ×2 de daño durante **8 s**; **cada taller paga un tick extra al instante**; cooldown **20 s**; VFX `buff_building` |
| Color VFX | (0.62, 0.52, 1.0) |

#### Pícaro — `rogue`
| Campo | Valor |
|---|---|
| Rol | "Explorador Rápido" |
| Sprite | `hero_elf_m.tres` · `assets/portraits/picaro.png` |
| Vida | **16** (heroes-9: antes 18; el más frágil) |
| Ataque | **2** cada **0.5 s** (DPS 4.0, el mayor), radio **130** px (el menor) · velocidad **504 px/s** (×1,2) |
| Pasiva "Paso Ligero" | `EMBERS_ON_DISCOVERY` 2: **+2 Brasas** al descubrir una sala (se suma a los 4 base de `FloorConfig.embers_per_discovery`) |
| Activa "Golpe Furtivo" | `BURST_STRIKE` 3.0: daña **una vez** a todo enemigo dentro de su radio con **3×** su daño de ataque; sin duración; cooldown **8 s** (juego-36); VFX `hit_slash` + temblor de cámara |
| Color VFX | (0.45, 0.92, 0.50) |

#### Paladín — `tank`
| Campo | Valor |
|---|---|
| Rol | "Defensor de Cristal" |
| Sprite | `hero_dwarf_m.tres` · `assets/portraits/tanque.png` |
| Vida | **40** (la mayor) |
| Ataque | **3** cada **1.3 s** (DPS 2.31, el menor), radio **170** px · velocidad **378 px/s** (×0,9) · curva propia **+8 vida/nivel** (`tank_upgrade_config.tres`) |
| Pasiva "Muro Viviente" | `RELIC_PROXIMITY_REDUCTION` 0.5, radio 640: reduce hasta **50 %** el daño recibido junto a la Reliquia, decreciendo linealmente a 0 a **640 px = 10 casillas** (el texto dice casillas desde juego-36; mide contra la posición de la Reliquia; si lo lleva alguien, contra el portador) |
| Activa "Interposición" | `TEAM_SHIELD` 0.5: **todos** los héroes vivos reciben **50 %** del daño durante **6 s**; cooldown **30 s**; VFX `buff_shield` |
| Color VFX | (0.62, 0.78, 1.0) |

#### Ballestero — `ranger` (personajes-46)
| Campo | Valor |
|---|---|
| Rol | "Tirador de Caza" · sprite 0x72 `lizard_m` |
| Vida / ataque | **29** (heroes-48: antes 20) · **3** cada **0.8 s** (antes 1.0), radio **200** px, **a distancia** (proyectil) |
| Pasiva "Botín de Caza" | `IRON_ON_KILL` 1: **+1 Hierro** por cada enemigo que remata (`Player._on_attack_landed` → `HeroAbilities.on_kill`) |
| Activa "Red de Caza" | `SNARE`: los enemigos dentro de su alcance quedan frenados (`Enemy.apply_slow`, factor del Brasero) **5 s**; cooldown **15 s** |
| Mejoras | Ojo Avizor (+30 px) / Cuero de Caza (+6 vida) a nivel 3; Red Reforzada (+2 s) / Trampero (+1 Hierro) a nivel 5 |

#### Clériga — `cleric` (personajes-46)
| Campo | Valor |
|---|---|
| Rol | "Sanadora" · sprite 0x72 `elf_f` |
| Vida / ataque | **30** (heroes-48: antes 24) · **3** cada **1.1 s**, radio **160** px, cuerpo a cuerpo |
| Pasiva "Plegaria" | `ALLY_REGEN`: cada **3 s** los héroes vivos de su sala (ella incluida) recuperan **1** de vida (`HeroAbilities._tick_regen`, host) |
| Activa "Luz Sanadora" | `TEAM_HEAL` 6 (heroes-48: antes 8): los héroes vivos de su sala recuperan **6** de vida al instante; cooldown **20 s**; VFX `heal_glow` |
| Mejoras | Salmo (+1 Plegaria) / Hábito Grueso (+6 vida) a nivel 3; Luz Mayor (+4) / Vigilia (−5 s) a nivel 5 |

Los efectos nuevos se agregan al final de `AbilityData.Effect` (los `.tres` guardan el número); `is_active()` mira `ACTIVE_EFFECTS`. Test: `test_heroes_nuevos`.

### Escalado con mejoras (en partida)
No hay XP ni persistencia entre partidas: solo **niveles de héroe** comprados con **Comida** en el popup del héroe (`PlayerStats.level_up_hero()`, `scripts/core/stats/PlayerStats.gd:221`; datos en `UpgradeConfig` + `resources/upgrades/run_upgrade_config.tres`). Se reinician cada partida (`Main._begin_new_run`), sobreviven a los pisos.
- Hasta **5 niveles** (nivel 1 → 6). Costo en Comida: `round(8 × 1.4^nivel)` = **8, 11, 16, 22, 31** (88 en total). Si la Comida no alcanza, el doble en Saber (juego-30: `UpgradeConfig.alt_resource`/`alt_cost_mult`, `PlayerStats._level_payment`).
- Por nivel, los tres juntos: **+4 vida máx.** (y vida actual), **+1 daño**, intervalo de ataque **−5 %** del base por nivel (el `.tres` pisa el default de 10 %; mínimo 0.3 s, `.tres` pisa el default 0.2).
- Vida máxima tope global: `StatBalance.PLAYER_MAX_HP = 60` (`StatBalance.gd:9`).
- Investigación (`ResearchConfig`) no toca stats de héroes (solo obras, costo de encender y descubrimiento).

| Héroe | Nivel 1 | Nivel 6 (máx.) |
|---|---|---|
| Guerrero | 26 vida · 4 dmg · 1.2 s | 46 vida · 9 dmg · 0.90 s |
| Mago | 18 · 3 · 0.9 s | 38 · 8 · 0.675 s |
| Pícaro | 18 · 2 · 0.5 s | 38 · 7 · 0.375 s |
| Paladín | 40 · 3 · 1.3 s | **60** (justo el tope) · 8 · 0.975 s |

Efectos temporales sobre `CharacterStats`: `attack_mult` (Grito de Guerra) y `damage_taken_mult` (Interposición), ambos revertidos por temporizador (`HeroAbilities._buff`).
Otros efectos que tocan al héroe:
- Las salas **Descanso** curan **por tiempo** (heroes-9): cada segundo de juego, cada héroe vivo y herido que está dentro recupera 2 de vida y se paga 1 de Comida (`RoomTypeRule.heal_per_tick`/`heal_food_per_tick`, `FloorManager.rest_tick`). Sin Comida no curan, y la HUD lo avisa una vez. Ya no hay cura al descubrirla.
- El popup del héroe muestra una tabla **Base | Nivel | Perks | Equipo | Total** (`PlayerStats.get_stat_breakdown`), las habilidades con su descripción real y "Subir de nivel" con el valor nuevo en verde.

> Nota (heroes-9): la tabla de niveles de abajo es de `refactor-2`. Desde entonces cambiaron:
> - el tope de vida: 120 (`impl-6`);
> - el Pícaro: 16 de vida base;
> - el Paladín: +8 de vida por nivel (nivel 6: 80 de vida).

### Equipamiento
Cada héroe lleva 1 arma, 1 armadura, 1 talismán y 2 consumibles (`PartyInventory`); la Mochila del grupo guarda 20. Modificadores: `ItemData.MODIFIER_KEYS`. Los datos salen de la tabla ITEMS de `tools/build_items.gd` (30 objetos; su fuerza, `test_equipo_efectos`). `†` = nuevo en reliquia-49.

| Espacio | Objetos |
|---|---|
| Arma | bronce +1 daño · hierro +2 · acero +3 · brasa +3 y −0,1 s · jade +4 · dorada +5 y −0,1 s · †hacha orca +5 y +0,1 s · †ballesta de caza +2 y +20 px (Ballestero) · †maza del alba +2 y +4 vida (Clériga) |
| Armadura | cuero +5 vida · †brigantina +8 · hierro +10 · cobre +14 · túnica +6 y +1 daño (Mago, Pícaro) · acero +5 y 1 armadura, dorada +7 y 1 armadura (Guerrero, Paladín) · jade +12, +2 daño y 1 armadura · †capa de cazador +8 y +15 px (Ballestero, Pícaro) · †hábito bendito +3 y 1 armadura (Clériga) |
| Talismán | grimorio de brasas +2 daño, de mareas −0,3 s (Mago) · †amuleto de colmillo +1 daño · †carcaj de hueso −0,2 s (Ballestero) · †símbolo del sol +6 vida y +1 daño (Clériga) |
| Consumible | poción de vida +10 · de claridad ×0,3 velocidad 15 s · de furia +50 % daño 20 s · †ración +6 · †elixir del alba +20 · †tónico de guerra +25 % daño 20 s |

Los 30 en el modelo de la tabla final (`BalanceSim` los toma de `LootTable`): fuerza media de los héroes que lo llevan a nivel 0 (`test_equipo_efectos`) y parte de 20.000 sorteos (4.000 por piso).

| Objeto | Espacio | Rareza | Fuerza (daño/s + vida efectiva) | Sale en el modelo |
|---|---|---|---|---|
| Espada de bronce | Arma | Común | 34,7 % | 11,9 % |
| Espada de hierro | Arma | Poco común | 69,4 % | 2,5 % |
| †Ballesta de caza | Arma | Poco común | 71,7 % | 2,5 % |
| †Maza del alba | Arma | Poco común | 80,0 % | 2,7 % |
| Espada de acero | Arma | Raro | 104,2 % | 1,3 % |
| Hoja de brasa | Arma | Raro | 132,3 % | 1,4 % |
| Hoja de jade | Arma | Raro | 138,9 % | 1,4 % |
| †Hacha orca | Arma | Raro | 144,7 % | 1,5 % |
| Espada dorada | Arma | Épico | 211,7 % | 1,9 % |
| Coraza de cuero | Armadura | Común | 20,8 % | 11,8 % |
| Túnica del erudito | Armadura | Poco común | 77,1 % | 2,6 % |
| Coraza de hierro | Armadura | Poco común | 41,6 % | 2,6 % |
| †Capa de cazador | Armadura | Poco común | 43,6 % | 2,7 % |
| †Brigantina | Armadura | Poco común | 33,2 % | 2,5 % |
| Coraza de cobre | Armadura | Raro | 58,2 % | 1,5 % |
| †Hábito bendito | Armadura | Raro | 66,7 % | 1,6 % |
| Coraza de acero | Armadura | Épico | 75,6 % | 2,1 % |
| Coraza dorada | Armadura | Épico | 85,2 % | 2,0 % |
| Coraza de jade | Armadura | Legendario | 196,5 % | 2,0 % |
| Grimorio de brasas | Talismán | Poco común | 66,7 % | 2,3 % |
| †Carcaj de hueso | Talismán | Poco común | 33,3 % | 2,4 % |
| †Amuleto de colmillo | Talismán | Poco común | 34,7 % | 2,5 % |
| Grimorio de mareas | Talismán | Raro | 50,0 % | 1,4 % |
| †Símbolo del sol | Talismán | Raro | 53,3 % | 1,5 % |
| Poción de vida | Consumible | | (el modelo no usa consumibles) | 12,0 % |
| Poción de claridad | Consumible | | (el modelo no usa consumibles) | 2,6 % |
| Poción de furia | Consumible | | (el modelo no usa consumibles) | 1,4 % |
| †Ración de viaje | Consumible | | (el modelo no usa consumibles) | 11,4 % |
| †Elixir del alba | Consumible | | (el modelo no usa consumibles) | 1,5 % |
| †Tónico de guerra | Consumible | | (el modelo no usa consumibles) | 2,5 % |

---

## 2. Enemigos

### Cómo funciona un enemigo (común)
- **Escena**: una sola, `scenes/entities/Enemy.tscn` (`scripts/entities/Enemy.gd`, `CharacterBody2D`, capa 2 `enemy_body`, grupo `enemies`): `Visual` (`CharacterVisual`), `AiTimer`, `AttackTimer` (1 s), `Hurtbox` (capa 4 `enemy_hurtbox`, radio inicial 14), `Hitbox` (máscara capa 3 `player_hurtbox`, contacto, radio 24). Cada tipo solo cambia el `SpriteFrames` y los números; `Enemy._apply_visual()` ajusta radios al tamaño dibujado.
- **Datos**: `EnemyType` (`scripts/core/enemies/EnemyType.gd`; **no existe `EnemyData`**), 20 `.tres` en `resources/enemies/`: 13 0x72 + 7 Tiny Creatures (`tc_*`). Stats base por `behavior` (Swarm/Sapper/Hunter) en `Enemy.VARIANT_CONFIG` (`Enemy.gd:13-17`):
  | behavior | HP | velocidad px/s | daño de contacto | daño a obras/tick | `ai_interval` |
  |---|---|---|---|---|---|
  | Swarm (0) | 6 | 500 | 2 | 2 (`DEFAULT_ATTACK_DAMAGE`) | 1.2 s |
  | Sapper (1) | 10 | 380 | 1 | 3 (`damage_per_tick`) | 2.0 s |
  | Hunter (2) | 8 | 400 | 3 | 2 | 1.2 s |
- **Stats finales** = base × multiplicadores del tipo (`hp_mult`, `damage_mult`, `speed_mult`) × piso × sala:
  - HP = `round(base_hp × hp_mult_tipo × hp_piso × hp_sala)`, mínimo 1; daño de contacto y a obras = `round(base × dmg_mult_tipo × dmg_piso × dmg_sala)`, mínimo 1.
  - Piso (`default_floor_config.tres`): HP `1 + 0.15·(piso−1)` (1.0, 1.15, 1.30, 1.45, 1.60); daño `1 + 0.10·(piso−1)` (1.0 … 1.40).
  - Sala **Élite**: HP ×1.5, daño ×1.25 (`RoomTypeRule`). Sala **Rest** no genera enemigos.
  - Velocidad = `base_speed × speed_mult` (el piso no la modifica); una **Trampa** la reduce a ×0.5 durante 3 s.
- **Roles** (`EnemyType.role`, desde `session/enemies-2`; detalle en `docs/ENEMY_TARGETING.md`):
  - **HUNTER**: persigue al héroe más cercano dentro de `aggro_range` (320 px, alcanzable por el grafo revelado); si no hay, va a la zona del héroe más cercano. El Sapper va primero a salas con obras.
  - **RAIDER**: ignora héroes y obras, camina por `RoomManager.find_zone_path` hasta la zona de la Reliquia (sala de inicio o la del portador) y lo golpea desde `attack_range` (56 px) cada 1 s con `damage_vs_relic`. Se comporta como hunter si un héroe está a ≤48 px o lo golpeó en los últimos 3 s. Marcado con tinte rojizo y rombo rojo. Solo `goblin`, `masked_orc`, `orc_warrior` son RAIDER (`damage_vs_relic` 4, `attack_range` 56).
- **Movimiento**: sin física ni pathfinding real; `EnemyMoveAction` planea tweens entre centros de zonas reveladas (re-planifica tras cada tramo). Se reparten en un anillo de 8 posiciones (`slot`) para no apilarse.
- **Ataque a héroes**: solo **contacto** (`Hitbox` de contacto, 1 golpe/s, sin proyectiles ni habilidades). **Ataque a obras**: al entrar a una sala con un `Building` activo (si no es raider), se queda y lo golpea cada 1 s hasta destruirlo.
- **Aparición**: invasiones al abrir puerta (`EnemyManager._on_turn_advanced`: P = mín(0.85, 0.05 + 0.08·salas_oscuras + 0.015·turno + 0.05·(piso−1)); cantidad 1 + ⌊turno/5⌋ + extra por piso) y oleadas de extracción (1 enemigo por sala oscura cada 5 s, −0.5 s por piso, mín 2 s). Siempre en salas **oscuras** reveladas (sin luz).
- **Rol y tipo al aparecer**: `FloorManager.roll_role()` (proporción de RAIDER por piso: **5 %, 20 %, 35 %, 50 %, 60 %**), luego `EnemyPool.roll(role)` por pesos del piso; un raider que llegaría a la Reliquia en menos de 4 s desde su sala de aparición se cambia por un hunter.
- **Sin recompensa**: matar a un enemigo no da recursos ni botín (`EnemyManager._on_enemy_died` solo lo saca de la lista).
- **Animaciones** (idéntico para todos los de una misma familia): 0x72 → `idle` 4 f + `run` 4 f; Tiny Creatures → 1 frame estático (rebote procedural). Sin frames de ataque/muerte en los packs; desde juego-21 por código en `CharacterVisual`: ataque = embestida de 5 px (`lunge`), daño = parpadeo blanco + retroceso, muerte = cadáver que se vuelca y se desvanece (`spawn_corpse`) + VFX `death_dust`; aparición = portal rojo (`enemy_spawn`). Héroe caído: vuelco animado (`set_downed`).

### Fichas por tipo (piso 1, sala normal)
`beh` = behavior (S Swarm · P Sapper · H Hunter); la velocidad ya incluye `speed_mult`. "Contacto" = daño a héroes por golpe; "Obra" = daño a obras/tick. Todos tienen `base_hp/base_speed/contact_damage/building_damage` = −1 (usan el `VARIANT_CONFIG`) y `damage_vs_heroes` = 0.

| id | Sprite (`resources/sprite_frames/`) | beh | Rol | HP | Contacto | Obra | Veloc. | Mult. (hp/dmg/vel) | Escala visual | Daño a la Reliquia |
|---|---|---|---|---|---|---|---|---|---|---|
| `goblin` | `enemy_goblin` | S | **RAIDER** | 6 | 2 | 2 | 500 | 1/1/1 | 1 | 4 |
| `skelet` | `enemy_skelet` | S | HUNTER | 6 | 2 | 2 | 450 | 1/1/0.9 | 1 | — |
| `tiny_zombie` | `enemy_tiny_zombie` | P | HUNTER | 8 | 1 | 3 | 342 | 0.8/1/0.9 | 1 | — |
| `imp` | `enemy_imp` | S | HUNTER | 5 | 2 | 2 | 650 | 0.88/1.04/1.3 | 1 | — |
| `masked_orc` | `enemy_masked_orc` | S | **RAIDER** | 8 | 2 | 2 | 450 | 1.3/1.08/0.9 | 1 | 4 |
| `orc_warrior` | `enemy_orc_warrior` | S | **RAIDER** | 8 | 2 | 2 | 475 | 1.36/1.12/0.95 | 1 | 4 |
| `orc_shaman` | `enemy_orc_shaman` | H | HUNTER | 8 | 4 | 2 | 400 | 1/1.2/1 | 1 | — |
| `chort` | `enemy_chort` | S | HUNTER | 9 | 2 | 2 | 550 | 1.48/1.16/1.1 | 1 | — |
| `wogol` | `enemy_wogol` | H | HUNTER | 10 | 4 | 2 | 400 | 1.3/1.2/1 | 1 | — |
| `necromancer` | `enemy_necromancer` | H | HUNTER | 12 | 4 | 3 | 400 | 1.48/1.4/1 | 1 | — |
| `big_zombie` | `enemy_big_zombie` (32×36) | P | HUNTER | 22 | 1 | 4 | 266 | 2.2/1.2/0.7 | 1 | — |
| `ogre` | `enemy_ogre` (32×36) | P | HUNTER | 25 | 1 | 4 | 285 | 2.5/1.32/0.75 | 1 | — |
| `big_demon` | `enemy_big_demon` (32×36) | H | HUNTER | 18 | 4 | 3 | 360 | 2.2/1.4/0.9 | 1 | — |
| `tc_eyeball` | `tc_eyeball` | H | HUNTER | 8 | 3 | 2 | 400 | 1/1/1 | 1 | — |
| `tc_wolf` | `tc_wolf` | S | HUNTER | 7 | 2 | 2 | 700 | 1.12/1.08/1.4 | 1 | — |
| `tc_fire_skull` | `tc_fire_skull` | P | HUNTER | 10 | 1 | 3 | 380 | 1/1.16/1 | 1 | — |
| `tc_red_imp` | `tc_red_imp` | S | HUNTER | 7 | 2 | 2 | 650 | 1.12/1.2/1.3 | 1 | — |
| `tc_demon` | `tc_demon` | S | HUNTER | 10 | 3 | 3 | 550 | 1.6/1.32/1.1 | 1.2 | — |
| `tc_ogre` | `tc_ogre` | P | HUNTER | 17 | 1 | 4 | 304 | 1.72/1.24/0.8 | 1.2 | — |
| `tc_dragon` | `tc_dragon` | H | HUNTER | 15 | 4 | 3 | 440 | 1.9/1.4/1.1 | 1.3 | — |

Habilidades propias: **ninguno tiene** (no hay ataques a distancia, hechizos, invocaciones ni auras). Lo único especial por `behavior` es el **Sapper** (`tiny_zombie`, `big_zombie`, `ogre`, `tc_fire_skull`, `tc_ogre`), que va primero a las salas con obras. Los nombres "shaman", "necromancer", "dragon" son solo arte con stats de Hunter.

### Pisos donde aparecen (`resources/floors/enemy_pool_f1..f5.tres`; `*` = RAIDER; peso (% del pool))
| Piso | Pool |
|---|---|
| 1 | goblin* 5 (45 %), skelet 4 (36 %), tiny_zombie 2 (18 %) |
| 2 | goblin* 3 (21 %), skelet 2 (14 %), tiny_zombie 2 (14 %), imp 3 (21 %), masked_orc* 3 (21 %), tc_eyeball 1 (7 %) |
| 3 | skelet 2 (12 %), imp 2 (12 %), masked_orc* 3 (18 %), orc_warrior* 3 (18 %), orc_shaman 2 (12 %), tc_wolf 3 (18 %), tc_fire_skull 2 (12 %) |
| 4 | masked_orc* 3 (17 %), orc_warrior* 3 (17 %), chort 3 (17 %), wogol 1 (6 %), big_zombie 1 (6 %), tc_ogre 1 (6 %), tc_red_imp 3 (17 %), tc_wolf 3 (17 %) |
| 5 | chort 3 (20 %), orc_warrior* 2 (13 %), ogre 2 (13 %), big_demon 1 (7 %), necromancer 1 (7 %), tc_dragon 1 (7 %), tc_demon 3 (20 %), tc_ogre 2 (13 %) |
Los porcentajes son el peso dentro del pool entero; en la práctica primero se sortea el rol (ver arriba) y el peso solo reparte **dentro de ese rol** (p. ej. piso 1: todo raider es `goblin`; piso 5: todo raider es `orc_warrior`). Los 20 tipos aparecen al menos en un piso. Un piso fuera del rango (> 5) reusa el pool 5. Sin pool configurado cae a `goblin` (`EnemyManager.FALLBACK_TYPE`).

---

## 3. La Reliquia

**Qué es hoy** (reliquia-50): una gema en la sala inicial (`Relic.gd`) cuya **vida son las Brasas del grupo**. Cada golpe quita **1 Brasa**; si un golpe se lleva la última, se pierde. Gastar (encender) siempre deja una. **Durante la extracción no pierde Brasas.** Números en `FloorConfig` (`relic_*`, `chest_embers`); por qué, en `docs/BALANCE.md`.

| Función | Estado |
|---|---|
| **Condición de derrota** | **Sí.** Un golpe que se lleva la última Brasa → `Relic.destroyed` → derrota. Con todos los héroes caídos, también. |
| **Punto de defensa** | **Sí.** Los RAIDER caminan hacia la zona de la Reliquia y lo golpean desde el inicio del piso (no hace falta haberlo recogido); la alerta HUD `RelicAlert` (borde rojo) y un aro rojo en el minimapa avisan mientras recibe daño. |
| **Objetivo de extracción / victoria** | **Sí.** Recogerlo (`RelicController.confirm_pickup()`) pone `is_carrying_relic`, inicia `ExtractionManager.start_extraction()` (puertas bloqueadas, oleadas cada 5 s en salas oscuras) y el portador va a ×0,85 de velocidad (`FloorConfig.carrier_speed_mult`). Llevarlo a la **sala de salida** (`is_exit_room`) dispara `declare_victory()`. |
| **Fuente de recursos** | **No**, pero sus golpes gastan Brasas, las mismas que encienden salas: guardar o encender es la decisión. |
| **Relación con obras y salas** | Indirecta: está en la sala de inicio (encendida gratis por `Main2d`); los RAIDER ignoran las obras; las torres pueden dañar raiders en su rango; el Paladín lo usa como ancla de su pasiva; `ExitIndicator` se pone dorado mientras se lleva. No depende de la luz de ninguna sala. |

**Señales**: barra sobre la gema y 3 grietas al 75 / 50 / 25 % de 40 Brasas (20 en el piso 1), parpadeo, «-1 Brasa» flotante y alerta hasta 1,5 s tras el golpe. Se empieza con 20 Brasas: entera. Mientras le pegan, el número de Brasas del HUD se pone rojo y parpadea con un «-1» encima («Reducir destellos»: rojo fijo). Pasa de piso con las Brasas que haya (+10 al bajar).

**Quién la daña**: los tipos SAQUEADOR (`damage_vs_relic` > 0), 1 golpe por segundo desde `attack_range`, 1 Brasa cada uno; uno solo tarda 40 s en vaciar 40. Nada más la daña.

**Quién interactúa**: clic izquierdo (`Relic.relic_clicked`) → `RelicController`: exige tener la **sala de salida descubierta** ("Descubrí la salida antes de llevarte la Reliquia") y que el héroe principal esté en la sala de inicio ("Acercate a la Reliquia para recogerla") → `ConfirmationDialog`. `PlayerStats`/`HeroAbilities` leen su posición (Paladín), `EnemyManager` calcula el tiempo de llegada de raiders, `Minimap`/`HUDController` muestran la alerta.

---

## 4. Tablas resumen

### Héroes
| Héroe | Rol | Vida | Daño | Intervalo | DPS | Radio | Pasiva | Activa (cooldown) | Vida/Daño/Interv. nivel 6 |
|---|---|---|---|---|---|---|---|---|---|
| Guerrero | Primera línea | 26 | 4 | 1.2 s | 3.33 | 150 | −20 % daño recibido | Grito de Guerra: aliados de la sala ×1.5 daño, 8 s (25 s) | 46 / 9 / 0.90 |
| Mago | Saber y Obras | 18 | 3 | 0.9 s | 3.33 | 220 | +2 Saber al descubrir sala, Investigación −10 % | Bendición de las Obras: Obras que funcionan, torres ×2 8 s + tick extra de talleres (20 s) | 38 / 8 / 0.675 |
| Pícaro | Explorador Rápido | 16 | 2 | 0.5 s | 4.00 | 130 | +2 Brasas al descubrir sala | Golpe Furtivo: ×3 daño a todo en rango (8 s) | 36 / 7 / 0.375 |
| Paladín | Defensor de Cristal | 40 | 3 | 1.3 s | 2.31 | 170 | hasta −50 % daño cerca de la Reliquia (10 casillas) | Interposición: todos −50 % daño 6 s (30 s) | 80 / 8 / 0.975 |
Común (refactor-2; ver heroes-9 en §1): sin defensa/armadura, 5 niveles (8/11/16/22/31 Comida). Velocidad 420 px/s × `move_speed_mult` (Pícaro 504, Paladín 378). Un solo objetivo; el Mago dispara.

### Enemigos (agrupados por familia)
| Familia | Tipos | Rol | HP (piso 1) | Contacto | Veloc. | Pisos |
|---|---|---|---|---|---|---|
| Swarm ligero 0x72 | goblin, skelet, imp, chort | goblin RAIDER, resto HUNTER | 5–9 | 2 | 450–650 | 1–5 |
| Orcos 0x72 | masked_orc, orc_warrior | RAIDER | 8 | 2 | 450–475 | 2–5 |
| Hunter 0x72 | orc_shaman, wogol, necromancer, big_demon | HUNTER | 8–18 | 4 | 360–400 | 3–5 |
| Sapper 0x72 | tiny_zombie, big_zombie, ogre | HUNTER | 8–25 | 1 | 266–342 | 1, 2, 4, 5 |
| Tiny Creatures | tc_wolf, tc_red_imp, tc_demon (Swarm); tc_eyeball, tc_dragon (Hunter); tc_fire_skull, tc_ogre (Sapper) | HUNTER | 7–17 | 1–4 | 304–700 | 2–5 |
(Detalle por tipo en la tabla de §2.)

### Reliquia
| Vida | Derrota si 0 | Daña | Se recoge | Efecto al recogerla |
|---|---|---|---|---|
| las Brasas (entera con 40; 20 en el piso 1) | sí, si la última se va por un golpe | saqueadores, 1 Brasa por golpe, nunca en la extracción | sala de inicio, con la salida descubierta | puertas bloqueadas, oleadas cada 5 s, portador ×0,85 |

---

## Revisión de habilidades (juego-35)

Leído en el código (`HeroAbilities`, `FloorManager.on_room_discovered`), no solo en los `.tres`; cada efecto tiene su chequeo numérico en `test_abilities`. Aporte estimado con los números de `BALANCE.md` (≈ 6,5 puertas por piso, nivel 0 salvo aclaración).

| Héroe | Habilidad | Qué hace de verdad | Valor / duración / enfriamiento | Aporte aproximado | Cuándo sirve |
|---|---|---|---|---|---|
| Guerrero | Piel de Hierro (pasiva) | todo golpe que recibe baja 20 %, antes de la armadura; mínimo 1 | −20 %, siempre | vida efectiva ×1,25 (26 → 32,5) | siempre; es la razón de que el Guerrero solo sea el más fuerte |
| Guerrero | Grito de Guerra | héroes vivos en **su sala** al lanzarlo pegan ×1,5; quien entra después no lo recibe | +50 % / 8 s / 25 s | ≈ +16 % de daño promedio por héroe en la sala (nivel 5: 10,0 → 11,6 DPS) | pelea con el grupo junto, oleadas y jefe |
| Mago | Mente Analítica (pasiva) | +2 Saber por cada sala descubierta por cualquiera y −10 % al costo de la Investigación, si el Mago está en pie | +2 por sala, −10 % | ≈ +13 Saber por piso + 10 % de cada Investigación (Ballesta 10 → 9) | Investigación |
| Mago | Bendición de las Obras | Obras **que funcionan** de su sala (`is_working`): Defensas ×2 de daño; cada Taller paga una tanda al instante. Las de salas apagadas no reciben nada | ×2 / 8 s / **20 s** | +40 % de daño promedio de las Defensas de **esa** sala; una Forja = +3 Hierro cada 20 s | solo si el Mago está parado en una sala encendida con Obras |
| Pícaro | Paso Ligero (pasiva) | +2 Brasas por cada sala descubierta por cualquiera, si el Pícaro está en pie | +2 por sala | ≈ +13 Brasas por piso ≈ una sala más encendida | luz temprana |
| Pícaro | Golpe Furtivo | un golpe de 3× su daño a cada enemigo dentro de su alcance (130 px) | ×3 / instantáneo / **8 s** | ≈ +0,75 DPS por enemigo (+19 %); nivel 5: 18,7 → 21,3 | grupos de enemigos encima |
| Paladín | Muro Viviente (pasiva) | hasta −50 % de daño junto a la Reliquia (o a quien la lleva), baja en línea recta hasta 0 a 10 casillas (640 px); el texto lo dice en casillas | −50 % máx. | si él lleva la Reliquia: −50 % fijo toda la extracción; lejos: nada | extracción y defensa de la sala inicial |
| Paladín | Interposición | todos los héroes vivos, en cualquier sala, reciben la mitad del daño | −50 % / 6 s / 30 s | ≈ −10 % de daño recibido promedio (nivel 5: vida efectiva 60 → 66,7) | antes de una oleada o del jefe |

Arreglado en juego-35: los buffs (Grito, Interposición, Bendición) seguían corriendo con el menú Esc abierto (`create_timer` con `process_always`); ahora esperan como el enfriamiento.

**Aplicado en juego-36** (OK del dueño; la tabla de arriba ya tiene los valores nuevos): Mente Analítica −10 % a la Investigación, Bendición 20 s y solo Obras que funcionan, Golpe Furtivo 8 s, texto del Muro en casillas. Efecto medido en `docs/archive/BALANCE_HISTORIA.md` «Ajuste de habilidades (session juego-36)»; versión 1.10. Sin tocar: Piel de Hierro, Grito, Paso Ligero, Interposición.

## 5. Inconsistencias o datos faltantes

**Héroes**
**Resueltas en heroes-9:**
- 4 (el Pícaro ahora es más rápido, `move_speed_mult`).
- 7 (descripción real de la activa en `AbilityData.description`; `passive_ability_desc` queda solo para la selección de héroe).
- 8 (botón de habilidad con ícono y cooldown radial en el retrato; los íconos siguen siendo `placeholder_ability_*`).
- "Si cualquier héroe muere, termina la partida": ahora hay caído y reanimación.

1. **Dos "vida base" distintas**: `StatBalance.PLAYER_BASE_HP = 20` (`StatBalance.gd:7`) vs `base_hp` por héroe (26/18/18/40). `CharacterStats.reset_modifiers()` fija `max_hp = PLAYER_BASE_HP` (`CharacterStats.gd:43-48`) y enseguida `PlayerStats._apply_base_stats()` lo pisa con el valor del héroe (`PlayerStats.gd:93`); el Mago y el Pícaro (18) quedan por debajo de ese "base" y de `clamp_player_hp` (mínimo 20). Además `PlayerStats.base_hp` (cuenta, = héroe por defecto) se "clampa" a sí mismo (`PlayerStats.gd:20, 81-82`) y no se usa para nada más.
2. **Tope de 60 de vida**: `apply_hp_delta` limita a `PLAYER_MAX_HP` (`StatBalance.gd:20`); el Paladín llega justo a 60 con 5 niveles. Cualquier bono extra de vida (los ítems `hp` si algún día se aplican) quedaría recortado sin aviso.
3. **Resuelto en estabilizar-14 (texto cambiado).** "Provocador" sin provocación: el Guerrero se describe como "Paladín y Provocador / Atrae el peligro" pero no existe mecánica de provocar (los enemigos eligen por distancia: `Enemy._aggro_hero`, `Enemy.gd:356`; solo hay `_provoked_until_msec` de los raiders hacia quien los golpea).
4. **"Explorador Rápido" sin velocidad**: el Pícaro no se mueve más rápido; no hay stat de velocidad por héroe (`MoveAction.DEFAULT_SPEED_PX` es global).
5. **Texto vs mecánica**: "Piel de Hierro" ya no es condicional (estabilizar-14). "Interposición" del Paladín es un escudo de grupo, no una interposición posicional.
6. **Valores del `.tres` que pisan los defaults del script**: `attack_speed_per_level` 0.05 y `min_attack_interval` 0.3 (script: 0.1 y 0.2; el comentario de `UpgradeConfig.gd:28` habla de 10 %). `Player.tscn` trae `Hitbox damage = 3` y radio 160, que `Player._ready()` sobrescribe con los de `CharacterData`.
7. `CharacterData.profile_bg` no lo leía nadie (borrado en juego-25). **Resuelto en juego-35:** `HeroSelectMenu._show_preview` muestra pasiva y activa con `AbilityData.format_description()` (números reales, duración y enfriamiento); `passive_ability_desc` queda de respaldo.
8. Los cooldowns de habilidades no tienen ícono (29 `placeholder_*`, 8 son `ability_*`; `docs/MISSING_ICONS.md`), ni hay barra visible en el retrato según ese documento.
9. **Resuelto:** hay equipo (§1, Equipamiento).
10. El héroe `description`/`role` está solo en español en los `.tres` (sin i18n).

**Enemigos**
11. **Stats base hardcodeados** en `Enemy.VARIANT_CONFIG` (`Enemy.gd:13-17`, incluido `ai_interval`); los campos `EnemyType.base_hp/base_speed/contact_damage/building_damage` existen pero **los 20 `.tres` los dejan en −1**, y `damage_vs_heroes` está en 0 en todos. `current_speed()` y `configure()` repiten la lógica de `resolved_*`.
12. **Nomenclatura doble**: `Enemy.Variant.HUNTER` (behavior, base stats) vs `EnemyType.Role.HUNTER` (rol/destino). Un `tc_dragon` es "behavior Hunter, rol HUNTER", un `goblin` "behavior Swarm, rol RAIDER"; confunde al leer. `docs/ENEMY_TARGETING.md` tiene arriba el comportamiento previo a `enemies-2` (marcado como histórico).
13. **Enemigos sin habilidades ni ataque a distancia**: `orc_shaman`, `necromancer`, `tc_dragon`, `tc_demon`, `big_demon` solo cambian arte y números respecto del Hunter base.
14. **Sin recompensas por matar** (no hay drops ni recursos), **sin animaciones** de ataque, daño y muerte (ver `ASSETS_AUDITORIA.md` §5); los TC no tienen animación de caminar.
15. `EnemyType.attack_range` (40 por defecto, 56 raiders) es el mismo campo para "alcance al héroe" y "alcance a la Reliquia"; el daño a héroes es solo por el `Hitbox` de contacto de radio fijo (`Enemy.tscn`, 24 + 10 de `CONTACT_REACH`), así que `attack_range` no afecta el daño a héroes.
16. `EnemyManager` tiene el motor de riesgo **hardcodeado** (`BASE_CHANCE`, `CHANCE_PER_DARK_ROOM`, `CHANCE_PER_TURN`, `MAX_CHANCE`, `TURNS_PER_WAVE_STEP`, `EnemyManager.gd:11-15`) y `ExtractionManager.SPAWN_INTERVAL = 5.0` duplica `FloorConfig.extraction_spawn_interval` (usado solo como valor por defecto de `setup`).
17. `default_floor_config.tres:52` escribe `raider_ratio_by_floor = null`: al cargar, Godot ignora el `null` y queda el default del script (5/20/35/50/60 %), verificado con `FloorConfig.raider_ratio()`; es frágil (si el default cambia, cambia el juego sin tocar el `.tres`). Otros pisos de escala distintos al default del script: `enemy_hp_growth` 0.15 (script 0.25), `enemy_damage_growth` 0.10 (0.2), `extra_invasion_enemies_per_floor` 0.34 (0.5), `relic_max_hp` 120 (100).
18. `CLAUDE.md` describe "HUNTER solo se mueve cuando se lleva la Reliquia" en la sección Enemies (texto previo a `enemies-2`); el código actual ya no lo hace.

**Reliquia**
19. **Resuelto en reliquia-49:** ya no tiene vida propia (§3).
20. **Resuelto en reliquia-49:** se repone juntando Brasas y no se reinicia por piso.
21. El sprite de la Reliquia es el frasco azul de 0x72 (`placeholder_relic.png` pendiente en `MISSING_ICONS.md`).
22. `RelicController.get_block_reason()` evalúa al héroe *principal* (`ManagerLocator.get_player()`), no a cualquier héroe de la selección ni al que está más cerca.

**Datos faltantes**
- Ningún stat de defensa/armadura, velocidad por héroe, crítico, evasión ni resistencias en héroes o enemigos.
- No hay datos de **jefes**; `visual_scale` 1.2–1.3 de los TC grandes es el único indicio.
- No hay tabla de rarezas/probabilidades de ítems más allá del sorteo de cofres (`Main2d._roll_chest_item`).
