# BALANCE.md — estado actual

Números vigentes del balance (al cierre de reliquia-50). Salen de `tools/BalanceSim.gd` sobre los `.tres` y las fórmulas reales; `tests/test_balance.gd` los convierte en asserts. Historial por sesión (tablas, barridos, «qué pasaría si», decisiones del dueño): `docs/archive/BALANCE_HISTORIA.md`. CSV en `docs/balance/` (`.gdignore`).

```
godot --headless --path . --script res://tests/test_balance.gd                     # objetivos como asserts (~20 s)
godot --headless --path . --script res://tests/tools/sweep.gd -- [corridas] [tag] [play json] [columnas] [data json] [by_party]
godot --headless --path . --script res://tools/balance_sim.gd -- after             # tablas por héroe/enemigo → docs/balance/after_*.csv
```

`data json` (heroes-48) = «qué pasaría si» sobre los `.tres` sin tocarlos (`{"characters/ranger.base_hp": 23}`); `by_party` = una fila por par, solo Normal. `sweep.gd`: pares (media de 6), tríos (co-op 3, media de 4) y los 4 (co-op 4), Normal y Difícil; 200 corridas por defecto (~1 min). `tag` escribe `docs/balance/<tag>_runs.csv` (`-` = no). El json acepta las claves de `BOSS_PLAY` más `"towers": false` y `"boss_near": x`. Columnas: `clave@pisos` separadas por coma (por defecto `win_rate@1/2/3/4/5`; p. ej. `win_rate@3/4/5,towers@1/3/5,dmg_by_towers_pct@1/3/5,relic_hp_end@3/5`).

## Victoria por piso (publicado, reliquia-50)

200 corridas, `sweep.gd` con el play por defecto (CSV `docs/balance/reliquia50_despues_runs.csv`). Grupos: pares (15), tríos (20) y de a 4 (15); «pares 4» = los 6 pares de los 4 héroes de antes. % de corridas que ganan el piso 1 / 2 / 3 / 4 / 5:

| Dificultad | Grupo | Antes (1.13, `reliquia49_antes`) | Ahora (1.15, `reliquia50_despues`) | Ahora, Reliquia sola |
|---|---|---|---|---|
| Normal | pares 4 | 100 / 100 / 73 / 69 / 56 | 100 / 100 / 63 / 59 / 35 | 98 / 92 / 60 / 25 / 8 |
| Normal | pares | 100 / 100 / 71 / 67 / 52 | 100 / 100 / 65 / 61 / 38 | 97 / 91 / 58 / 25 / 9 |
| Normal | tríos | 100 / 100 / 98 / 94 / 71 | 100 / 100 / 97 / 87 / 44 | 90 / 62 / 50 / 9 / 3 |
| Normal | de a 4 | 100 / 100 / 100 / 100 / 87 | 100 / 100 / 100 / 98 / 64 | 71 / 34 / 23 / 2 / 0 |
| Difícil | pares 4 | 100 / 100 / 73 / 65 / 34 | 100 / 100 / 63 / 50 / 16 | 95 / 84 / 46 / 11 / 1 |
| Difícil | pares | 100 / 100 / 70 / 63 / 32 | 100 / 100 / 64 / 54 / 17 | 94 / 83 / 48 / 13 / 3 |
| Difícil | tríos | 100 / 100 / 97 / 86 / 31 | 100 / 100 / 92 / 64 / 11 | 77 / 43 / 29 / 4 / 1 |
| Difícil | de a 4 | 100 / 100 / 100 / 97 / 42 | 100 / 100 / 98 / 81 / 17 | 56 / 18 / 9 / 1 / 0 |

Por héroe, medido en heroes-48 (`test_balance`, 50 corridas, grupos de 2 a 4), puntos contra la media. Normal: Guerrero +2,3, Mago −1,3, Pícaro +0,9, Paladín −0,8, Ballestero −1,2, Clériga +0,1. Difícil: +2,3 / −1,5 / +0,4 / −1,0 / −1,5 / +1,2 (tope 10).

Obras (juego-41): 3-5 por piso; sacan el 17-22 % de la vida enemiga en el piso 1 y el 9-18 % en los pisos 3-5.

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
| Vida de la Reliquia | las Brasas del grupo (1 por golpe, entera con 40, 8 por sala, 4 por cofre; la extracción no quita) | `FloorConfig.relic_*`, `chest_embers` |

Umbrales de `test_balance` y supuestos del jugador de referencia (`BOSS_PLAY`): `docs/BALANCE_MODELO.md`.

Tablas de heroes-48 (opciones A/B/C), Reliquia sola (juego-44/45) y Catapulta: `BALANCE_HISTORIA.md`.

## Abierto

- **Reliquia sola:** `relic_back_sec` 5 s es una estimación; con ella Normal pares cae a 58 / 25 / 9 en los pisos 3 a 5. Falta un playtest. El modelo tira los tipos por peso; con `"role_ratio": true` (como el juego) Normal pares da 66 / 63 / 45 acompañada y 63 / 34 / 8 sola.
- **No modelado:** enemigos más fuertes de las salas Élite; el Brasero; rompe-torres que tiran Obras; el tiempo de volver a la sala de Descanso.
- **Catapulta:** −4/−5 en pares tras juego-44; el costo que queda es la investigación (Saber + Scriptorium).
- **Playtest:** si un jugador lleva al jefe a sus Defensas la mitad de las veces, esquiva la mitad de las Embestidas y vuelve a descansar antes del jefe.

## La Reliquia vive de las Brasas (reliquia-50, variante D del dueño)

Cada golpe quita 1 Brasa, sea cual sea el daño, el piso, la dificultad y los jugadores (`relic_embers_per_damage` 0, `relic_max_embers_per_hit` 1); entera con 40, 8 por sala, 4 por cofre; durante la extracción no quita (`Relic.take_damage`; en el modelo `extraction_burns` false). Consecuencias: `relic_hp_mult` de Difícil y de co-op ya no cambia nada, y la partida empieza con 20 Brasas, o sea con la Reliquia a la mitad y dos grietas. «Sola» supone `relic_left` 1 y `relic_back_sec` 5.

## Oleadas por fuerza (reliquia-50, intensidad 1,25 del dueño)

Fuerza de un tipo = vida × daño de un golpe (`EnemyType.strength`). Una oleada vale cantidad × fuerza media del piso (`FloorConfig.mean_strength`: pesos de `enemy_pool` por rol, roles por `raider_ratio`) × `DoorRollConfig.strength_budget` (1,25). Si lo que salió vale menos, entran extras de a uno en la sala con menos fuerza mientras entren en ese presupuesto, hasta `max_extra_per_room` (2) y el tope del piso; nunca menos que la cantidad tirada. Misma regla en puertas, extracción (`EnemyManager._spawn_group`) y `BalanceSim._roll_wave`; los 12 objetos de reliquia-49 entran en el modelo por `LootTable`. Normal pares queda en 38 en el piso 5, justo en el mínimo de `test_balance`: cualquier dato que endurezca el juego lo rompe. Variantes medidas (A, B, C, D; 1,0 / 1,25 / 1,5): `BALANCE_HISTORIA.md`.

## Objetos de clase (reliquia-50)

| Objeto | Antes | Ahora | Contra |
|---|---|---|---|
| Carcaj de hueso | −0,1 s, 14 % | −0,2 s, 33 % | Amuleto de colmillo 35 % |
| Capa de cazador | 6 vida, 34 % | 8 vida, 44 % | Coraza de hierro 42 % |
| Hábito bendito | 6 vida + 1 armadura, 82 % | 3 vida + 1 armadura, 67 % | Coraza de acero (épica) 76 % |
