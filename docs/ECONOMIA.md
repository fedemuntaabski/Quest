# Economía (session economia-8)

Cuatro recursos, cada uno con un rol y al menos un sumidero. Números: `docs/archive/BALANCE_HISTORIA.md` "Economía".

| Recurso | Produce | Gasta | Para qué |
|---|---|---|---|
| **Hierro** | Puertas (bono aleatorio), **Forja** (+3/puerta), cofres de sala Botín | Construir obras (costo creciente), **reparar** obras | Construye |
| **Saber** | Puertas (bono), **Scriptorium** (+3/puerta), sala Élite, pasiva del Mago | **Investigar** (obras y bonos) | Investiga |
| **Comida** | Puertas (bono), **Granja** (+3/puerta) | **Subir de nivel** héroes (si falta, el doble en Saber), **curar** héroes (`CharacterPopup`) | Nivel y vida |
| **Brasas** | Salas descubiertas (8 en el piso 1, +0,5 por piso), cofres (4), +10 al bajar, sala secreta, pasiva del Pícaro | **Encender** salas (costo +2 por sala encendida; siempre deja 1) y los **golpes a la Reliquia** (1 cada uno, no en la extracción) | Luz y vida de la Reliquia |

"Ciclo" = una puerta abierta. El contador `+N` del HUD (`ResourceManager.get_turn_yield`) suma lo que pagan los talleres por ciclo.

## Obras (`resources/buildings/*.tres`, `BuildingDef`)
| Obra | Slot | Tier | Costo base | Efecto |
|---|---|---|---|---|
| Forja / Granja / Scriptorium | Mayor (1 por sala) | 1 | 6 | +3 Hierro / Comida / Saber por puerta |
| Ballesta | Menor | 1 (investigar) | 4 | 15 de daño / 1 s |
| Brasero (antes Trampa) | Menor | 1 (investigar) | 3 | Ralentiza 50 % 3 s |
| Catapulta | Menor | 2 (investigar, req. Ballesta) | 5 | 35 de daño en área, 1 golpe / 3 s (juego-44) |
| Trampa de pinchos | Menor | 1 | 3 | 10 de daño al enemigo que entra; funciona sin luz |

- **Costo creciente**: `BuildingCostCurve` (`resources/buildings/building_cost_curve.tres`): `base + round(base * step * ya_construidos_de_ese_tipo)`, `step` 0.25. Cuenta por piso (`RoomManager.count_buildings`).
- **Desmontar** devuelve el 50 % de lo que costó (`Building.paid_cost`). **Reparar**: `base * repair_pct * HP_faltante/HP_max` Hierro (mín. 1). Ambos desde el popup que abre el click sobre una obra construido (`BuildingPopup`).

## Investigación
- `BuildingResearch` (`ResearchEntry` con `tier` 1-3, `UNLOCK_BUILDING`) en `research_config.tres`, junto a los 5 bonos. Bloqueados al inicio: Ballesta (8), Brasero (6), Catapulta (10, req. Ballesta; 18 hasta juego-44). Granja/Forja/Scriptorium/Pinchos nacen libres.
- Estado de la run: `ResourceManager.researched` (Dictionary de ids), se reinicia en `Main._begin_new_run`, sobrevive a los pisos.
- Investigar es instantáneo y **exige un Scriptorium construido y activo** ("Construí un Scriptorium").
- Menú de construcción: pestañas **Mayores / Menores / Investigación** (atajos B / V / R, 1-9 elige tarjeta). Un obra bloqueado muestra candado, "Requiere: X" y el costo en Saber.

## Brechas encontradas y cierre
- Comida solo subía de nivel → ahora también cura (`PlayerStats.heal_hero`, 0.15 Comida por HP faltante).
- Saber era un árbol finito sin requisito → ahora hay que construir Scriptorium (la Saber deja de ser "gratis": hay que invertir Hierro antes).
- Hierro construía a costo plano (sin sumidero tardío) → costo creciente + reparar.
- `lore_workshop` (desbloqueaba Gen. Saber) contradecía "investigar requiere Scriptorium" → el Scriptorium nace libre.

## No verificado en el motor (ventana real)
Ver `CLAUDE.md` "Session economia-8": layout de las 3 pestañas y del popup, ícono placeholder en tarjetas, click sobre obra vs. click de sala, atajos B/V/R, pinchos sobre un `Enemy` real (solo hay test de catapulta), tooltip.
