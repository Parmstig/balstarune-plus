# Bålstarune+

Godot 4-versionen av Bålstarune, med kartor över den riktiga Bålsta (från OpenStreetMap).

## Starta

- Öppna mappen i Godot 4.7 (Importera → välj `project.godot`) och tryck **F5**,
- eller kör från terminalen: `godot --path .`

## Styrning

| Tangent | Gör |
|---|---|
| Piltangenter / WASD | gå, välja |
| Z / Enter | prata, läsa skyltar, OK |
| X / Shift / Esc | tillbaka |
| Mellanslag | dansa |
| M | ljud av/på |

Handkontroll fungerar också (styrkors, A, B, Y).

## Områden

1. **Bofinksvägen** – start vid Cozmos hus (påhittad plats). Gå österut till stationen.
2. **Bålsta station** – konduktören, perrongen och portalen.
3. **Glitch-skogen** – skogen vid Bofinksvägen, fast "baklänges" och lila.
4. **Bålsta centrum** – med Centrumrondellen (bossen Rondell nr 48).
5. **Restaurang Kvart i Fem** – cutscene: Cozmo, Shade och Murk går ut och äter (servitrisen Wilma).
6. **Gröna Dalen** – idrottsplatsen, ishallen och simhallen (bossen Ismaskinen).
   Efter Ismaskinen stiger Umbra, Väktaren av Tomrummet, upp ur marken och tar Cozmo med sig ner.
   Shade och Murk letar efter henne och dyker sedan ner efter henne.
7. **The Void (Tomrummet)** – Cozmo är helt ensam, utan skugga. I strid har hon inget svärd, bara DO.
   - **Skuggstaden (Shadow City)**: en hel stad av skuggor utan människor. Lösenordet till Umbras torn är ett skratt.
   - **Umbras torn**, våning 1–4: lobbyn, arkivet med borttappade saker, spegelsalen och trapphuset.
   - **Översta våningen**: Umbra. Där hittar Shade och Murk henne till slut ("Psst. Down here."), och tillsammans
     får de Umbra att släppa henne. Portalen leder tillbaka till Gröna Dalen.
8. **Gamla Bålsta** – Bio Borgen och konditoriet. Cutscene: en gammal film om stationen 1987.
9. **Kalmarsand** – stranden vid Mälaren (bossen Stormåsen).
10. **Draget** – stormarknaden. Sista mötet med Inspektör Klipp.
11. **Pendeltornet** – slutbossen Kung Pendel.

### Inspektör Klipp

Kung Pendels biljettkontrollant. Han dyker upp ibland när man går omkring (i centrum, Gröna Dalen,
Gamla Bålsta och Kalmarsand, högst en gång per område), stoppar Cozmo och vill slåss. När man
vinner (eller skonar honom) ger han upp och springer iväg, men han kommer tillbaka, lite starkare
varje gång. Femte och sista gången är alltid i Draget, och där slutar han. Tips: fråga hur han mår
innan du bjuder på fika.

## Filer

```
project.godot, main.tscn
scripts/
  game.gd     huvudloopen: karta, kamera, hus i 3/4, dialog, titel/slut
  battle.gd   stridssystemet
  art.gd      all grafik för figurer, fiender, bossar, träd och lyktor (ritas i kod)
  terrain.gd  marken: gräs, vägar, gångvägar, järnväg, vatten
  data.gd     föremål, fiender, bossar, områden och repliker
  audio.gd    synth för musik och ljudeffekter
  brush.gd    ritverktyg (rektangel, ellips, polygon, kontur, skuggning)
  util.gd     hjälpfunktioner och tangentbindningar
maps/*.json   kartorna (genererade från OpenStreetMap)
data.gd       även RESTAURANT (restaurangen är handritad, som tornet) och KLIPP (Klipps fem möten)
tools/osm2tiles.py   gör om OpenStreetMap-data till kartor
fonts/        Press Start 2P (SIL Open Font License, se OFL.txt)
```

## Göra om kartorna

`tools/osm2tiles.py` läser en OpenStreetMap-export (`tools/balsta.json`, följer inte med; hämta den via Overpass API)
och skriver `maps/*.json`. Områdenas mittpunkt och storlek står överst i skriptet (`AREAS`).
Bara vissa områden: `python3 tools/osm2tiles.py maps gronadalen,gamla,draget`.

## Licens

- Koden och grafiken: [MIT](LICENSE).
- Kartorna i `maps/`: © [OpenStreetMap-bidragsgivare](https://www.openstreetmap.org/copyright), Open Database License (ODbL).
- Typsnittet Press Start 2P: SIL Open Font License, se `fonts/OFL.txt`.

Figurerna och gatan där Cozmo bor är påhittade.
