# BALANCE_MODELO.md — qué comprueba y qué supone el modelo

Separado de `BALANCE.md` en reliquia-50 (texto sin cambios).

## Umbrales de `test_balance` (50 corridas)

- **Combate base:** enemigo del piso 1 muere en 2-4 golpes (todo héroe × todo tipo); oleada del piso 1 quita ≤ 33,4 % de la vida; salto entre pisos ≤ 20 puntos y piso 5 ≤ 70 % de vida perdida; Reliquia: 1 saqueador la rompe en 15-45 s, 3 en ≥ 6 s; rompe-torres quitan 30-99,9 % a una Defensa sin ganarle; ningún héroe domina a otro (vida efectiva, DPS, rango) a nivel 0 y 5; roles de heroes-9 (Paladín aguanta más, Pícaro más frágil y más DPS).
- **Economía:** cada recurso tiene ingreso y gasto por piso; `run_ratio` final en [0,2; 3,0].
- **Escalado co-op:** paridad por héroe dentro de `[PARITY_MIN, PARITY_MAX]` de `BalanceSim`; el tope de enemigos crece con el grupo.
- **Corridas:** todo par gana el piso 1 ≥ 90 %; ningún héroe se aparta > 10 puntos de la media (grupos de 2-4); Difícil nunca gana más que Normal (pares).
  - Normal pares: pisos 3 / 4 / 5 ≥ 62 / 55 / 40 %, piso 3 ≤ 85 %; del que llega al 4 gana ≥ 50 %, al 5 ≥ 30 %.
  - Normal los 4 (co-op 4): piso 4 ≥ 60 %, piso 5 ≤ 90 %.
  - Difícil pares: piso 3 ≥ 55 %, piso 4 entre 40 y 70 %, piso 5 entre 18 y 35 %.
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
| `role_ratio` + `raider_share` | true + `RAIDER_SHARE` | (balance-51) cada enemigo es saqueador con la chance medida en el juego, 0 / 7,6 / 5,9 / 9,8 / 11,6 % por piso; antes se tiraba por peso (`role_ratio` false). `raider_share` [] = el % configurado. ponytail: también vale para la extracción, donde no se midió |
| `relic_left` | 0 | chance por piso de que la Reliquia quede sola en la sala inicial mientras se explora: los saqueadores de cada oleada de puerta van a ella (`_raid_relic`), solo los frenan las Obras de esa sala. El primer golpe llega a los `RAID_ARRIVAL_SEC` (7,8 / 7,8 / 8,0 / 7,7 / 7,4 s, media de 30 semillas, `soak_runs.gd -- 30 raid`; balance-51, antes `ROOM_WALK_PX`); supone que todos llegan, en la medición lo hizo el 77-87 % |
| `relic_back_sec` | INF | segundos que tarda el grupo en volver a la sala inicial tras una oleada de puerta; hasta entonces el saqueador le pega a la Reliquia, después la oleada entera se pelea ahí (`_fight`, la Reliquia sigue en juego). INF = nadie vuelve (la cota de juego-44) |

Obras: Defensa en la sala de la Reliquia y en cada sala que enciende; tras el jefe, Defensa (encendida) o Pinchos (a oscuras) en cada sala del camino a la salida. «Qué pasaría si» apagados por defecto: `free_food`, `no_doors`, `no_extr`, `no_boss`, `free_levels`, `players`, `extra_food*`, `recruit*`, `full_hp`.

Modelo de lo nuevo (personajes-46): Plegaria y Luz Sanadora como vida por segundo que se resta del daño recibido mientras pelean juntos; Red de Caza como enemigos más lentos al acercarse (solo le sirve a un héroe a distancia); Botín de Caza, 1 Hierro por enemigo que remata ese héroe; el Calabacero pega su disparo cada `shot_interval` sin aproximación; el Curandero cura al resto de la oleada mientras vive (se pelea último). `armor_ehp_mult` cuenta el disparo del Calabacero.
