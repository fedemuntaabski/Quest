# BALANCE.md — estado actual

Números vigentes del balance (al cierre de heroes-48). Salen de `tools/BalanceSim.gd` sobre los `.tres` y las fórmulas reales; `tests/test_balance.gd` los convierte en asserts. Historial por sesión (tablas, barridos, «qué pasaría si», decisiones del dueño): `docs/archive/BALANCE_HISTORIA.md`. CSV en `docs/balance/` (`.gdignore`).

```
godot --headless --path . --script res://tests/test_balance.gd                     # objetivos como asserts (~20 s)
godot --headless --path . --script res://tests/tools/sweep.gd -- [corridas] [tag] [play json] [columnas] [data json] [by_party]
godot --headless --path . --script res://tools/balance_sim.gd -- after             # tablas por héroe/enemigo → docs/balance/after_*.csv
```

`data json` (heroes-48) = «qué pasaría si» sobre los `.tres` sin tocarlos (`{"characters/ranger.base_hp": 23}`); `by_party` = una fila por par, solo Normal. `sweep.gd`: pares (media de 6), tríos (co-op 3, media de 4) y los 4 (co-op 4), Normal y Difícil; 200 corridas por defecto (~1 min). `tag` escribe `docs/balance/<tag>_runs.csv` (`-` = no). El json acepta las claves de `BOSS_PLAY` más `"towers": false` y `"boss_near": x`. Columnas: `clave@pisos` separadas por coma (por defecto `win_rate@1/2/3/4/5`; p. ej. `win_rate@3/4/5,towers@1/3/5,dmg_by_towers_pct@1/3/5,relic_hp_end@3/5`).

## Victoria por piso (publicado, heroes-48)

200 corridas, `sweep.gd` con el play por defecto (CSV `docs/balance/heroes48_defecto_runs.csv`; la tabla de personajes-46 está en `BALANCE_HISTORIA.md`). Grupos: todos los pares (15), tríos (20) y grupos de 4 (15); «pares 4» = los 6 pares de los 4 héroes de antes. % de corridas que ganan el piso 1 / 2 / 3 / 4 / 5:

| Dificultad | Grupo | Antes (personajes-46) | Ahora (heroes-48, opción A) |
|---|---|---|---|
| Normal | pares 4 | 100 / 100 / 73 / 69 / 56 | 100 / 100 / 73 / 69 / 56 |
| Normal | pares (15) | 100 / 100 / 63 / 59 / 42 | 100 / 100 / 70 / 66 / 51 |
| Normal | tríos (co-op 3) | 100 / 100 / 95 / 88 / 62 | 100 / 100 / 98 / 94 / 71 |
| Normal | de a 4 (co-op 4) | 100 / 100 / 100 / 100 / 84 | 100 / 100 / 100 / 100 / 87 |
| Difícil | pares 4 | 100 / 100 / 73 / 65 / 34 | 100 / 100 / 73 / 65 / 34 |
| Difícil | pares (15) | 100 / 100 / 63 / 56 / 25 | 100 / 100 / 69 / 62 / 31 |
| Difícil | tríos (co-op 3) | 100 / 100 / 92 / 77 / 26 | 100 / 100 / 97 / 86 / 31 |
| Difícil | de a 4 (co-op 4) | 100 / 100 / 100 / 95 / 38 | 100 / 100 / 100 / 97 / 42 |

Por héroe (`test_balance`, 50 corridas, grupos de 2 a 4), puntos contra la media. Normal: Guerrero +2,3, Mago −1,3, Pícaro +0,9, Paladín −0,8, Ballestero −1,2, Clériga +0,1. Difícil: +2,3 / −1,5 / +0,4 / −1,0 / −1,5 / +1,2 (tope 10).

### Opciones de heroes-48 (Ballestero y Clériga)

Meta: Normal pares (15) a 5 puntos o menos de pares 4. Todas con el Ballestero en 3 de daño y alcance 200; pisos 3/4/5, 200 corridas (`sweep.gd -- 200 - '{}' 'win_rate@1/3/4/5' '<data json>' by_party`; `test_balance` con `tests/tools/balance_con.gd`). El piso 1 da 100 en todas.

| Opción | Pares (15) | warrior+ranger | mage+ranger | rogue+ranger | tank+ranger | ranger+cleric | warrior+cleric | mage+cleric | rogue+cleric | tank+cleric | De a 4 (piso 5) | `test_balance` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Antes | 63/59/42 | 55/52/26 | 50/49/28 | 55/52/32 | 42/38/18 | 45/44/15 | 75/70/48 | 51/49/29 | 70/69/58 | 62/54/38 | 84 | OK |
| **A (aplicada, elegida por el dueño)**: Ballestero vida 29, cada 0,8 s; Clériga vida 30, Luz 6 | 70/66/51 | 74/73/58 | 62/59/41 | 74/69/57 | 62/57/33 | 63/61/45 | 79/74/55 | 55/51/35 | 74/73/63 | 67/61/39 | 87 | OK |
| B: 30, 0,8 s; Clériga 31, Plegaria cada 3,5 s | 71/67/52 | 77/75/59 | 66/62/43 | 75/69/57 | 63/57/35 | 66/64/52 | 87/82/64 | 56/52/36 | 76/75/65 | 67/62/42 | 89 | OK |
| C: 31, 0,85 s; Clériga 32, Luz 6 | 71/67/51 | 74/72/55 | 61/59/40 | 74/68/56 | 61/56/33 | 65/64/48 | 85/80/61 | 56/52/36 | 76/74/66 | 67/62/42 | 88 | OK |

No llegan a la meta: 23 + 0,8 s + Red 6 s → 66/63/47; lo mismo + Plegaria 2,5 s + Luz 10 → 68/64/49; 26 + 0,8 s + Clériga 27 → 69/65/49; 28/29 + Red 6 s + Luz 7 → 70/66/50. Llegan pero rozan el tope de 0,90 de a 4: 28/29 (OK justo), 29/30 sin tocar la Luz (falla), 27/28 + Plegaria 2,5 s (falla). Alargar la Red de Caza casi no mueve el modelo.

Modelo de lo nuevo (personajes-46): Plegaria y Luz Sanadora como vida por segundo que se resta del daño recibido mientras pelean juntos; Red de Caza como enemigos más lentos al acercarse (solo le sirve a un héroe a distancia); Botín de Caza, 1 Hierro por enemigo que remata ese héroe; el Calabacero pega su disparo cada `shot_interval` sin aproximación; el Curandero cura al resto de la oleada mientras vive (se pelea último). `armor_ehp_mult` cuenta el disparo del Calabacero.

Obras (juego-41): 3-5 por piso; sacan el 17-22 % de la vida enemiga en el piso 1 y el 9-18 % en los pisos 3-5. La Reliquia termina la extracción con 96-100 % de vida.

## Datos que fija `test_balance`

| Dato | Valor | Dónde |
|---|---|---|
| Comida al matar al jefe (pisos 3 y 5) | 15 | `FloorConfig.boss_food_reward` |
| Comida al bajar | +30 desde el piso 4 | `food_bonus_on_descend` / `food_bonus_from_floor` |
| Comida extra al bajar por jugadores (1-4) | 0 / 0 / 10 / 20 | `PlayerScaling.descent_food` |
| Vida del Señor Demonio (piso 5) | 150 | `FloorTheme` del piso 5 |
| Difícil | daño ×1,1, recursos iniciales ×1, jefes sin multiplicadores (`scales_bosses` false) | `DifficultyConfig` |
| Nivel que la Comida no paga | Saber ×2 por cada Comida | `UpgradeConfig.alt_resource` / `alt_cost_mult` |
| Rescate de prisionero | 8 Comida / 10 Hierro / 15 Saber, +5 por piso | `RoomTypeRule.recruit_costs` |
| Cura del retrato | 0,15 Comida por punto | `UpgradeConfig.heal_cost_per_hp` |
| Sala de Descanso | 2 de vida/s, gratis; no con enemigos dentro ni en la extracción | `heal_per_tick`, `heal_food_per_tick` 0 |
| Vida de la Reliquia | las Brasas del grupo (provisorio: 1 cada 4 de daño, entera con 40, cofre 2) | `FloorConfig.relic_*`, `chest_embers` |

## Umbrales de `test_balance` (50 corridas)

- **Combate base:** enemigo del piso 1 muere en 2-4 golpes (todo héroe × todo tipo); oleada del piso 1 quita ≤ 33,4 % de la vida; salto entre pisos ≤ 20 puntos y piso 5 ≤ 70 % de vida perdida; Reliquia: 1 saqueador la rompe en 15-45 s, 3 en ≥ 6 s; rompe-torres quitan 30-99,9 % a una Defensa sin ganarle; ningún héroe domina a otro (vida efectiva, DPS, rango) a nivel 0 y 5; roles de heroes-9 (Paladín aguanta más, Pícaro más frágil y más DPS).
- **Economía:** cada recurso tiene ingreso y gasto por piso; `run_ratio` final en [0,2; 3,0].
- **Escalado co-op:** paridad por héroe dentro de `[PARITY_MIN, PARITY_MAX]` de `BalanceSim`; el tope de enemigos crece con el grupo.
- **Corridas:** todo par gana el piso 1 ≥ 90 %; ningún héroe se aparta > 10 puntos de la media (grupos de 2-4); Difícil nunca gana más que Normal (pares).
  - Normal pares: pisos 3 / 4 / 5 ≥ 62 / 55 / 38 %, piso 3 ≤ 85 %; del que llega al 4 gana ≥ 50 %, al 5 ≥ 30 %.
  - Normal los 4 (co-op 4): piso 4 ≥ 60 %, piso 5 ≤ 90 %.
  - Difícil pares: piso 3 ≥ 55 %, piso 4 entre 40 y 70 %, piso 5 ≤ 35 %.
- **Obras (`_check_run_towers`, `_check_obras_model`):** con torres hay ≥ 1 en el piso 1 y sin torres 0; el jefe junto a las Obras gana > 20 puntos más que a oscuras (Normal y Difícil); las Obras sacan > 5 % del daño; vida de la Reliquia al final en (0, 1]; Ballesta a oscuras no tira, Catapulta crece con la oleada hasta `SPLASH_HITS`, Pinchos a oscuras sí, segundo precio de `BuildingCostCurve`, cura gratis con 0 de Comida llena la vida.
- **Jefe (`_check_boss_play`, Guerrero + Paladín, Difícil, junto a las Obras):** jefe antes de la extracción llega con más vida; curarse con Comida antes ≥ 0,8 de vida; esquivar todo gana más.
- **Rescate e Investigación (`_check_recruits`):** rescatar hasta 2 da > 2,3 héroes en el piso 3 y no pierde; pagar niveles con Saber no pierde; el «qué pasaría si» `research` compra > 4 entradas y deja menos Saber; por defecto se compra solo la Ballesta.

## Supuestos del jugador de referencia (`BalanceSim.BOSS_PLAY`)

Todos sin datos de gente; son lo primero a revisar con un playtest.

| Clave | Por defecto | Qué supone |
|---|---|---|
| `dodge` / `dodge_sec` | 0,5 / 2 s | sale de la mitad de las Embestidas del jefe; 2 s sin contacto por esquive (calibrado con `shot_jefe.gd esquiva`) |
| `heal` + `rest_first` | `"comida"` + true | antes del jefe y de la extracción descansa gratis si se reveló una sala de Descanso y después cura con el retrato lo que falte; no modela el tiempo de ir a la sala |
| `boss_first` | true | el jefe despierta al revelar la salida y se pelea antes de las oleadas de extracción |
| `items` | true | cofres, Altares y premio de fin de piso dan equipo (stream de RNG propio) |
| `research` / `lab_first` | [] / true | solo se investiga la Ballesta; `RESEARCH_ORDER` es el orden de un jugador si se pide |
| `level_lore` | −1 | niveles en Saber ×2 cuando falta Comida (`UpgradeConfig`) |
| `BOSS_NEAR_TOWERS` | 0,5 | la mitad de las veces lleva al jefe a la sala mejor defendida (lejos 52 %, cerca 90 % en Normal pares piso 3) |
| `SPLASH_HITS` | 3 | la Catapulta pega a hasta 3 enemigos |
| `ALTAR_KEEP_HP` | 0,5 | usa un Altar si el héroe más sano conserva la mitad de la vida |
| `relic_left` | 0 | chance por piso de que la Reliquia quede sola en la sala inicial mientras se explora: los saqueadores de cada oleada de puerta van a ella (`_raid_relic`), solo los frenan las Obras de esa sala |
| `relic_back_sec` | INF | segundos que tarda el grupo en volver a la sala inicial tras una oleada de puerta; hasta entonces el saqueador le pega a la Reliquia, después la oleada entera se pelea ahí (`_fight`, la Reliquia sigue en juego). INF = nadie vuelve (la cota de juego-44) |

Obras: Defensa en la sala de la Reliquia y en cada sala que enciende; tras el jefe, Defensa (encendida) o Pinchos (a oscuras) en cada sala del camino a la salida. «Qué pasaría si» apagados por defecto: `free_food`, `no_doors`, `no_extr`, `no_boss`, `free_levels`, `players`, `extra_food*`, `recruit*`, `full_hp`.

## Reliquia sola durante la exploración (juego-44)

`sweep.gd -- 200 '{"relic_left": x}'`. Victoria por piso (%), `die_relic` (% de los que juegan el piso) y vida de la Reliquia al final:

| relic_left | Grupo | Victoria 1/2/3 | Victoria 3/4/5 | die_relic 3/5 | Reliquia 3/5 |
|---|---|---|---|---|---|
| 0 (publicado) | Normal pares | 100 / 100 / 73 | 73 / 68 / 55 | 0 / 0 | 1,0 / 1,0 |
| 0,5 | Normal pares | 61 / 34 / 14 | 14 / 6 / 3 | 43 / 46 | 0,6 / 0,5 |
| 0,5 | Normal los 4 | 55 / 31 / 14 | 14 / 7 / 4 | 56 / 43 | 0,4 / 0,6 |
| 0,5 | Difícil pares | 58 / 32 / 13 | 13 / 6 / 2 | 44 / 46 | 0,6 / 0,5 |
| 1 | Normal pares | 24 / 4 / 0 | 0 / 0 / 0 | 92 / 17 | 0,1 / 0,0 |
| 1 | Difícil pares | 16 / 2 / 0 | 0 / 0 / 0 | 100 / 0 | 0,0 / 0,0 |

Lectura: con la Reliquia sola, una oleada de puerta con un saqueador la rompe casi siempre en los pisos 1-2, porque todavía no hay Ballesta investigada y la sala inicial no tiene Defensa. Con dos Ballestas encendidas en la sala no la toca (`test_balance`). Es la cota pesimista: nadie vuelve a defenderla. El juego real depende de que el grupo vuelva a tiempo (1 saqueador tarda 15-45 s). Las tablas publicadas (`relic_left` 0) suponen que el grupo siempre la defiende. Falta medir en un playtest cuánto tarda en volver; el modelo no tiene ese tiempo.

## Volver a la Reliquia (juego-45)

`sweep.gd -- 200 '{"relic_left": 1, "relic_back_sec": x}'` (la Reliquia queda sola en todos los pisos). Victoria por piso (%), `die_relic` (% de los que juegan el piso) y vida de la Reliquia al final:

| relic_back_sec | Grupo | Victoria 1/2/3/5 | die_relic 1/3/5 | Reliquia 1/3/5 |
|---|---|---|---|---|
| — (`relic_left` 0, publicado) | Normal pares | 100 / 100 / 73 / 55 | 0 / 0 / 0 | 1,0 / 1,0 / 1,0 |
| 0 | Normal pares | 100 / 100 / 74 / 51 | 0 / 0 / 0 | 0,9 / 0,9 / 0,8 |
| 2 (solo caminar) | Normal pares | 100 / 100 / 74 / 42 | 0 / 0 / 1 | 0,9 / 0,8 / 0,7 |
| **5 (estimado)** | Normal pares | 100 / 95 / 63 / 14 | 1 / 10 / 22 | 0,7 / 0,5 / 0,5 |
| 5 | Normal los 4 | 97 / 77 / 51 / 4 | 4 / 33 / 53 | 0,6 / 0,3 / 0,2 |
| 5 | Difícil pares | 91 / 59 / 22 / 1 | 10 / 50 / 39 | 0,5 / 0,2 / 0,3 |
| 10 | Normal pares | 80 / 50 / 21 / 1 | 21 / 40 / 60 | 0,5 / 0,3 / 0,2 |
| 20 | Normal pares | 56 / 21 / 5 / 0 | 44 / 64 / 25 | 0,3 / 0,1 / 0,1 |
| INF (juego-44) | Normal pares | 24 / 4 / 0 / 0 | — / 92 / 17 | — / 0,1 / 0,0 |

**Estimación (supuesto, sin playtest):** 5 s = 2 s de caminata + 3 s de reacción. La caminata media de una sala a la inicial es 1,8-2,1 s según el piso (máximo 4,8-6,2 s): `_room_path` × `ROOM_WALK_PX` (288 px) / `MoveAction.DEFAULT_SPEED_PX` (420), sobre 50 mapas por piso. Los 3 s de ver el aviso y dar la orden son una suposición. En el modelo el saqueador llega en `ROOM_WALK_PX` / su velocidad (~2-3 s); en el juego tarda 4,4-6,7 s (`relic_rows`, `raider_min_arrival_sec`), así que el modelo es pesimista.

Lectura: con 5 s el piso 1 de Normal pares queda en 100 % (≥ 90), así que no hace falta cambiar datos para él. El daño se acumula: la Reliquia no se cura entre oleadas y la misma lleva la extracción, por eso los pisos 3 y 5 caen (63 y 14 contra 73 y 55). Entre 5 y 10 s el piso 1 baja a 80 %: el número depende mucho de cuánto tarda el jugador en volver, y eso solo lo dice un playtest.

## Catapulta (juego-44)

`sweep.gd -- 200 '{"research": ["catapulta"]}'` (la Catapulta reemplaza a la Ballesta en cada sala). Victoria 3/4/5 (%):

| Datos | Normal pares | Normal los 4 | Difícil pares | Difícil los 4 |
|---|---|---|---|---|
| Ballesta sola (sin investigar Catapulta) | 73 / 68 / 55 | 100 / 100 / 85 | 73 / 63 / 32 | 100 / 96 / 34 |
| Catapulta vieja (8 Hierro, 18 Saber, 25 daño) | 65 / 58 / 42 | 100 / 100 / 81 | 63 / 50 / 22 | 100 / 92 / 32 |
| A: 5 Hierro | 67 / 59 / 44 | 100 / 100 / 84 | 64 / 52 / 24 | 100 / 94 / 36 |
| B: 10 Saber | 68 / 60 / 44 | 100 / 100 / 82 | 66 / 53 / 22 | 100 / 92 / 32 |
| C: 35 daño | 65 / 59 / 44 | 100 / 100 / 83 | 63 / 52 / 24 | 100 / 93 / 36 |
| **A+B+C (aplicado)** | 69 / 64 / 50 | 100 / 100 / 88 | 68 / 58 / 29 | 100 / 95 / 44 |

El dueño eligió A+B+C (versión 1.11). En pares sigue 4-5 puntos debajo de la Ballesta: el Saber y el Scriptorium que pide la investigación pesan más que el daño. En co-op 3-4 y en Difícil los 4 ya la supera.

## Abierto

- **Reliquia sola:** `relic_back_sec` 5 s es una estimación; con ella los pisos 3 y 5 de Normal pares caen 10 y 41 puntos porque la Reliquia no se cura y llega gastada a la extracción. Falta medir en un playtest cuánto se aleja el grupo de la Reliquia y cuánto tarda en volver.
- **No modelado:** enemigos más fuertes de las salas Élite; el Brasero; rompe-torres que tiran Obras; el tiempo de volver a la sala de Descanso.
- **Catapulta:** −4/−5 en pares tras juego-44; el costo que queda es la investigación (Saber + Scriptorium).
- **Playtest:** si un jugador lleva al jefe a sus Defensas la mitad de las veces, esquiva la mitad de las Embestidas y vuelve a descansar antes del jefe.

## La Reliquia vive de las Brasas (reliquia-49, variantes sin elegir)

`sweep.gd -- 200` con `data json` y los enemigos ya repartidos (9/8/7); sin los 12 objetos nuevos. «Sola» = `relic_left` 1 y `relic_back_sec` 5. El jugador de referencia guarda 10 Brasas antes de encender (`ember_reserve`) y ahora cobra el bono de Brasas al bajar, que el modelo no contaba. `extraction_burns` false es solo del modelo: el juego todavía no lo tiene.

- A «Suave»: 1 Brasa cada 4 de daño (sin tope por golpe), 30 Brasas = entera, 6 por sala, 2 por cofre, la extracción quita.
- B «Media»: 1 cada 2, tope 3 por golpe, entera con 40, 7 por sala, 4 por cofre, la extracción quita.
- C «Dura»: 3 cada 4, tope 4, entera con 50, 8 por sala, 5 por cofre, la extracción no quita.
- D «Fija»: 1 Brasa por golpe siempre, entera con 40, 8 por sala, 4 por cofre, la extracción no quita.

| Variante | Modo | Grupo | Victoria 1/2/3/4/5 | die_relic 1/3/5 | Brasas al final 1/3/5 |
|---|---|---|---|---|---|
| A | acompañada | Normal pares | 100 / 100 / 72 / 68 / 53 | 0 / 0 / 0 | 15.5 / 20.1 / 20.3 |
| A | acompañada | Normal de a 4 | 100 / 100 / 100 / 100 / 89 | 0 / 0 / 0 | 15.1 / 19.9 / 20.9 |
| A | acompañada | Difícil pares | 100 / 100 / 70 / 62 / 33 | 0 / 0 / 0 | 15.3 / 19.8 / 20.4 |
| A | sola | Normal pares | 97 / 89 / 61 / 10 / 3 | 4 / 3 / 71 | 14.3 / 15.5 / 4.7 |
| A | sola | Normal de a 4 | 73 / 38 / 28 / 3 / 1 | 28 / 26 / 67 | 9.6 / 10.0 / 4.7 |
| A | sola | Difícil pares | 92 / 41 / 16 / 3 / 0 | 8 / 43 / 80 | 12.7 / 7.7 / 1.5 |
| B | acompañada | Normal pares | 100 / 100 / 72 / 68 / 53 | 0 / 0 / 0 | 18.9 / 19.7 / 21.1 |
| B | acompañada | Normal de a 4 | 100 / 100 / 100 / 100 / 89 | 0 / 0 / 0 | 18.6 / 19.4 / 21.6 |
| B | acompañada | Difícil pares | 100 / 100 / 70 / 63 / 34 | 0 / 0 / 0 | 18.1 / 19.6 / 21.1 |
| B | sola | Normal pares | 71 / 28 / 8 / 1 / 0 | 30 / 61 / 32 | 10.3 / 6.0 / 3.5 |
| B | sola | Normal de a 4 | 36 / 8 / 3 / 0 / 0 | 64 / 74 / 7 | 5.2 / 3.8 / 0.0 |
| B | sola | Difícil pares | 28 / 4 / 1 / 0 / 0 | 72 / 77 / 7 | 4.1 / 3.3 / 0.0 |
| C | acompañada | Normal pares | 100 / 100 / 72 / 69 / 53 | 0 / 0 / 0 | 16.7 / 20.9 / 22.2 |
| C | acompañada | Normal de a 4 | 100 / 100 / 100 / 100 / 90 | 0 / 0 / 0 | 16.7 / 21.5 / 22.8 |
| C | acompañada | Difícil pares | 100 / 100 / 71 / 64 / 34 | 0 / 0 / 0 | 16.8 / 21.1 / 22.1 |
| C | sola | Normal pares | 46 / 13 / 3 / 0 / 0 | 54 / 75 / 13 | 6.9 / 4.3 / 0.9 |
| C | sola | Normal de a 4 | 38 / 6 / 1 / 0 / 0 | 62 / 85 / 0 | 5.9 / 2.9 / 0.0 |
| C | sola | Difícil pares | 19 / 2 / 0 / 0 / 0 | 82 / 77 / 7 | 3.0 / 1.8 / 0.0 |
| D | acompañada | Normal pares | 100 / 100 / 72 / 69 / 53 | 0 / 0 / 0 | 17.1 / 21.1 / 22.1 |
| D | acompañada | Normal de a 4 | 100 / 100 / 100 / 100 / 90 | 0 / 0 / 0 | 19.5 / 21.4 / 22.4 |
| D | acompañada | Difícil pares | 100 / 100 / 64 / 57 / 29 | 0 / 0 / 0 | 17.2 / 21.1 / 22.0 |
| D | sola | Normal pares | 98 / 93 / 65 / 37 / 23 | 2 / 2 / 20 | 15.8 / 17.1 / 12.7 |
| D | sola | Normal de a 4 | 83 / 50 / 40 / 4 / 1 | 18 / 20 / 76 | 12.4 / 12.1 / 4.2 |
| D | sola | Difícil pares | 94 / 85 / 52 / 20 / 7 | 7 / 5 / 20 | 14.3 / 15.9 / 12.4 |

Antes (1.13, `reliquia49_antes_runs.csv`): acompañada, Normal pares 100/100/70/66/51, de a 4 100/100/100/100/87, Difícil pares 100/100/69/62/31; sola, Normal pares 99/96/63/32/18 y Difícil pares 90/66/29/8/2. **D hay que repetirla:** los 12 objetos nuevos se generaron mientras corría (sus filas de Difícil, sobre todo, no son comparables); A, B y C no se tocaron. **Falta:** que el dueño elija, y la tabla de después. El modelo tira los tipos por peso del grupo del piso y el juego por `raider_ratio` (5 a 60 % de saqueadores): con `"role_ratio": true` se mide como el juego (sin medir todavía).
