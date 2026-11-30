# BALANCE.md — estado actual

Números vigentes del balance (al cierre de balance-51). Salen de `tools/BalanceSim.gd` sobre los `.tres` y las fórmulas reales; `tests/test_balance.gd` los convierte en asserts. Historial por sesión (tablas, barridos, «qué pasaría si», decisiones del dueño): `docs/archive/BALANCE_HISTORIA.md`. CSV en `docs/balance/` (`.gdignore`).

```
godot --headless --path . --script res://tests/test_balance.gd                     # objetivos como asserts (~20 s)
godot --headless --path . --script res://tests/tools/sweep.gd -- [corridas] [tag] [play json] [columnas] [data json] [by_party]
godot --headless --path . --script res://tools/balance_sim.gd -- after             # tablas por héroe/enemigo → docs/balance/after_*.csv
```

`data json` (heroes-48) = «qué pasaría si» sobre los `.tres` sin tocarlos (`{"characters/ranger.base_hp": 23}`); `by_party` = una fila por par, solo Normal. `sweep.gd`: pares (media de 6), tríos (co-op 3, media de 4) y los 4 (co-op 4), Normal y Difícil; 200 corridas por defecto (~1 min). `tag` escribe `docs/balance/<tag>_runs.csv` (`-` = no). El json acepta las claves de `BOSS_PLAY` más `"towers": false` y `"boss_near": x`. Columnas: `clave@pisos` separadas por coma (por defecto `win_rate@1/2/3/4/5`; p. ej. `win_rate@3/4/5,towers@1/3/5,dmg_by_towers_pct@1/3/5,relic_hp_end@3/5`).

## Victoria por piso (publicado, balance-51)

200 corridas, `sweep.gd` con el play por defecto (CSV `docs/balance/balance51_despues_runs.csv`). Grupos: pares (15), tríos (20) y de a 4 (15); «pares 4» = los 6 pares de los 4 héroes de antes. % de corridas que ganan el piso 1 / 2 / 3 / 4 / 5:

| Dificultad | Grupo | Antes (1.15, por peso, `reliquia50_despues`) | Antes (1.15, proporción medida) | Ahora (1.16) | Ahora, Reliquia sola |
|---|---|---|---|---|---|
| Normal | pares 4 | 100 / 100 / 63 / 59 / 35 | 100 / 100 / 66 / 59 / 37 | 100 / 100 / 66 / 60 / 40 | 100 / 100 / 64 / 57 / 36 |
| Normal | pares | 100 / 100 / 65 / 61 / 38 | 100 / 100 / 66 / 61 / 40 | 100 / 100 / 66 / 62 / 43 | 100 / 100 / 65 / 59 / 40 |
| Normal | tríos | 100 / 100 / 97 / 87 / 44 | 100 / 100 / 97 / 81 / 44 | 100 / 100 / 97 / 85 / 52 | 100 / 100 / 96 / 80 / 43 |
| Normal | de a 4 | 100 / 100 / 100 / 98 / 64 | 100 / 100 / 100 / 95 / 59 | 100 / 100 / 100 / 97 / 66 | 100 / 100 / 100 / 93 / 58 |
| Difícil | pares 4 | 100 / 100 / 63 / 50 / 16 | 100 / 100 / 63 / 47 / 16 | 100 / 100 / 63 / 50 / 22 | 100 / 100 / 62 / 45 / 17 |
| Difícil | pares | 100 / 100 / 64 / 54 / 17 | 100 / 100 / 64 / 52 / 20 | 100 / 100 / 64 / 53 / 25 | 100 / 100 / 63 / 49 / 19 |
| Difícil | tríos | 100 / 100 / 92 / 64 / 11 | 100 / 100 / 90 / 56 / 12 | 100 / 100 / 90 / 61 / 17 | 100 / 100 / 90 / 51 / 11 |
| Difícil | de a 4 | 100 / 100 / 98 / 81 / 17 | 100 / 100 / 98 / 72 / 19 | 100 / 100 / 98 / 80 / 24 | 100 / 100 / 97 / 69 / 17 |

Por héroe (`test_balance`, 50 corridas, grupos de 2 a 4), puntos contra la media. Normal: Guerrero +1,9, Mago −3,0, Pícaro −0,3, Paladín −1,1, Ballestero 0,0, Clériga +2,5. Difícil: +1,5 / −3,3 / −0,9 / −0,7 / −0,9 / +4,2 (tope 10).

Obras (juego-41): 3-5 por piso; sacan el 17-22 % de la vida enemiga en el piso 1 y el 9-18 % en los pisos 3-5.

## Datos que fija `test_balance`

| Dato | Valor | Dónde |
|---|---|---|
| Comida al matar al jefe (pisos 3 y 5) | 15 | `FloorConfig.boss_food_reward` |
| Comida al bajar | +30 desde el piso 4, +10 más en el 5 | `FloorConfig.descent_food` |
| Comida extra al bajar por jugadores (1-4) | 0 / 0 / 10 / 20 | `PlayerScaling.descent_food` |
| Vida del Señor Demonio (piso 5) | 150 | `FloorTheme` del piso 5 |
| Difícil | daño ×1,1, recursos iniciales ×1, jefes sin multiplicadores (`scales_bosses` false) | `DifficultyConfig` |
| Nivel que la Comida no paga | Saber ×2 por cada Comida | `UpgradeConfig.alt_resource` / `alt_cost_mult` |
| Rescate de prisionero | 8 Comida / 10 Hierro / 15 Saber, +5 por piso | `RoomTypeRule.recruit_costs` |
| Cura del retrato | 0,15 Comida por punto | `UpgradeConfig.heal_cost_per_hp` |
| Sala de Descanso | 2 de vida/s, gratis; no con enemigos dentro ni en la extracción | `heal_per_tick`, `heal_food_per_tick` 0 |
| Vida de la Reliquia | las Brasas del grupo (1 por golpe, entera con 20 en el piso 1 y 40 desde el 2, 8 por sala, 4 por cofre; la extracción no quita) | `FloorConfig.relic_*`, `chest_embers` |

Umbrales de `test_balance` y supuestos del jugador de referencia (`BOSS_PLAY`): `docs/BALANCE_MODELO.md`.

Tablas de heroes-48 (opciones A/B/C), Reliquia sola (juego-44/45) y Catapulta: `BALANCE_HISTORIA.md`.

## Abierto

- **Saqueadores:** la regla de los 4 s (`raider_min_arrival_sec`, `EnemyManager._roll_type`) cambia por cazador a casi todo saqueador: en 30 semillas nacen 0 / 8 / 6 / 10 / 12 % por piso contra el 5 / 20 / 35 / 50 / 60 % configurado. Ninguno nace en el piso 1.
- **Reliquia sola:** con 5 s de vuelta casi no pierde Brasas, porque el saqueador tarda 7,4-8 s en pegar; con 15 s (datos de 1.15) Normal pares da 64 / 53 / 28 en los pisos 3 a 5. `relic_back_sec` es un supuesto: falta un playtest.
- **No modelado:** enemigos más fuertes de las salas Élite; el Brasero; rompe-torres que tiran Obras; el tiempo de volver a la sala de Descanso.
- **Catapulta:** −4/−5 en pares tras juego-44; el costo que queda es la investigación (Saber + Scriptorium).
- **Playtest:** si un jugador lleva al jefe a sus Defensas la mitad de las veces, esquiva la mitad de las Embestidas y vuelve a descansar antes del jefe.

## La Reliquia vive de las Brasas (variante D; arranque C de balance-51)

Cada golpe quita 1 Brasa, sea cual sea el daño, el piso, la dificultad y los jugadores (`relic_embers_per_damage` 0, `relic_max_embers_per_hit` 1); 8 por sala, 4 por cofre; durante la extracción no quita (`Relic.take_damage`; en el modelo `extraction_burns` false). Entera con 20 en el piso 1, lo que trae una partida nueva, y con 40 desde el 2 (`relic_full_embers_by_floor`); solo cambia barra y grietas. El multiplicador de vida de la Reliquia por dificultad y jugadores se borró. «Sola» supone `relic_left` 1 y `relic_back_sec` 5.

## Oleadas por fuerza (reliquia-50; piso 5 de balance-51)

Fuerza de un tipo = vida × daño de un golpe (`EnemyType.strength`). Una oleada vale cantidad × fuerza media del piso (`FloorConfig.mean_strength`: pesos de `enemy_pool` por rol, roles por `raider_ratio`) × `DoorRollConfig.strength_budget(piso)` (1,25; 1,0 en el 5). Si lo que salió vale menos, entran extras de a uno en la sala con menos fuerza mientras entren en ese presupuesto, hasta `max_extra_per_room(piso)` (2; 1 en los pisos 4 y 5) y el tope del piso; nunca menos que la cantidad tirada. Misma regla en puertas, extracción (`EnemyManager._spawn_group`) y `BalanceSim._roll_wave`. Elegido con +10 de Comida al bajar al piso 5: único de los medidos que llega a la meta (43+ / ≤ 85 / 20-35) tirando por peso, con `role_ratio` y con la proporción medida (tabla en `BALANCE_HISTORIA.md`).

## Objetos de clase (reliquia-50)

| Objeto | Antes | Ahora | Contra |
|---|---|---|---|
| Carcaj de hueso | −0,1 s, 14 % | −0,2 s, 33 % | Amuleto de colmillo 35 % |
| Capa de cazador | 6 vida, 34 % | 8 vida, 44 % | Coraza de hierro 42 % |
| Hábito bendito | 6 vida + 1 armadura, 82 % | 3 vida + 1 armadura, 67 % | Coraza de acero (épica) 76 % |
