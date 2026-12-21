# Nano Banana / Gemini Web Prompts — Fehlende Enhanced-HQ-Assets (28 Assets)

Diese Prompts sind direkt für die **Gemini-Webanwendung** (Nano Banana / Imagen) optimiert, damit du dein Web-Kontingent nutzen kannst.
Alle **20 bisherigen Assets** (`menu_bg`, `loading_bg`, `summary_bg`, `tile_shallows`, `building_dock`, `building_foundation`, `unit_bigdaddy`, `unit_photon_man`, `unit_nuke_trooper`, `unit_composite_bowman`, `unit_chariot`, `unit_chariot_archer`, `unit_horse_archer`, `unit_war_elephant`, alle 5 Schiffe, `building_town_center_age0`) sind bereits fertig.

### Import-Anleitung (1 Befehl pro Bild)
Speichere jedes generierte Bild einfach z. B. unter `~/Downloads/<dateiname>.png` und importiere es mit dem vorhandenen Alpha-Prozessor:
```bash
python3 tools/process_enhanced_sprite.py ~/Downloads/building_town_center_age1.png \
  godot-client/assets/themes/hq/building_town_center_age1.png --mode sprite --width 240
```
*(Bei `watch_tower` `--height 168..184`, bei `resource_lion` `--height 68` verwenden.)*

### Einheitlicher Stil-Suffix (bereits in jedem Prompt enthalten)
- **Perspektive:** 2:1 isometric RTS game sprite (Age of Empires: Definitive Edition painterly style), 3/4 top-down camera, sunlit warm Mediterranean light from upper-left, soft ground contact shadow, crisp readable silhouettes.
- **Hintergrund:** Solid pure flat white `#FFFFFF` background, zero scenery, zero text, zero UI frame, full object centered with margin.

---

## 1. Fehlendes Wildtier (1 Asset)

### `resource_lion.png` (`--height 68`)
> Classic painted 2:1 isometric RTS game sprite of a wild African-Mediterranean male lion standing alert facing south-east, golden-tan fur, dark tawny mane, muscular body, Age of Empires Definitive Edition art style, warm sunlit upper-left lighting, centered on a solid pure flat white #FFFFFF background, no ground terrain, no text, no border.

---

## 2. Dorfzentrum (`building_town_center`, 3 fehlende Zeitalter — `--width 240`)

### `building_town_center_age1.png` (Werkzeugzeit)
> Classic painted 2:1 isometric RTS game sprite of a Tool Age ancient Mediterranean Town Center, rustic timber and mudbrick courtyard with thatched roofs, stone hearth fire, wooden storage racks and woven banners in neutral blue accent, Age of Empires Definitive Edition painterly style, sunlit from upper-left, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_town_center_age2.png` (Bronzezeit)
> Classic painted 2:1 isometric RTS game sprite of a Bronze Age Greek-Egyptian Town Center, carved sandstone colonnade courtyard, terracotta tiled roof, bronze braziers, marble steps and blue civic banners, Age of Empires Definitive Edition painterly style, sunlit from upper-left, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_town_center_age3.png` (Eisenzeit)
> Classic painted 2:1 isometric RTS game sprite of an Iron Age imperial marble Town Center, grand pedimented temple hall with fluted Ionic columns, gilded roof trim, courtyard fountain, carved lions and royal blue banners, Age of Empires Definitive Edition painterly style, sunlit from upper-left, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

---

## 3. Wohnhaus (`building_house`, 4 Zeitalter — `--width 148`)

### `building_house_age0.png` (Steinzeit)
> Classic painted 2:1 isometric RTS game sprite of a small Stone Age circular hut made of mud, sticks and golden thatch roof with animal hide door flap, Age of Empires Definitive Edition painterly style, sunlit from upper-left, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_house_age1.png` (Werkzeugzeit)
> Classic painted 2:1 isometric RTS game sprite of a Tool Age small rectangular mudbrick dwelling with timber beams, flat reed roof, clay pots and small blue cloth awning, Age of Empires Definitive Edition painterly style, sunlit from upper-left, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_house_age2.png` (Bronzezeit)
> Classic painted 2:1 isometric RTS game sprite of a Bronze Age Mediterranean stone house with whitewashed plaster walls, sloped terracotta roof tiles, wooden shutters and small courtyard arch, Age of Empires Definitive Edition painterly style, sunlit from upper-left, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_house_age3.png` (Eisenzeit)
> Classic painted 2:1 isometric RTS game sprite of an Iron Age classical Roman-Greek two-story villa house with dressed marble base, red clay roof, columned porch and balcony, Age of Empires Definitive Edition painterly style, sunlit from upper-left, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

---

## 4. Kaserne (`building_barracks`, 4 Zeitalter — `--width 215`)

### `building_barracks_age0.png` (Steinzeit)
> Classic painted 2:1 isometric RTS game sprite of a Stone Age primitive training compound, wooden palisade fence, hide tents, wooden club racks and campfire sparring dirt ring, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_barracks_age1.png` (Werkzeugzeit)
> Classic painted 2:1 isometric RTS game sprite of a Tool Age rustic timber-and-mudbrick barracks with thatched gable roof, training dummies, spear rack and shield wall, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_barracks_age2.png` (Bronzezeit)
> Classic painted 2:1 isometric RTS game sprite of a Bronze Age fortified stone barracks with crenelated sandstone walls, wooden watch balcony, terracotta roof, weapon courtyard and blue banners, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_barracks_age3.png` (Eisenzeit)
> Classic painted 2:1 isometric RTS game sprite of an Iron Age grand marble-and-granite legion barracks with imposing arched gateway, heavy bronze-studded doors, red-tiled roofs and blue war standards, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

---

## 5. Tempel (`building_temple`, 4 Zeitalter — `--width 215`)

### `building_temple_age0.png` (Steinzeit)
> Classic painted 2:1 isometric RTS game sprite of a Stone Age megalithic stone shrine circle with standing monoliths, ritual campfire and carved totems, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_temple_age1.png` (Werkzeugzeit)
> Classic painted 2:1 isometric RTS game sprite of a Tool Age stepped mudbrick altar temple with timber awning, smoking incense braziers and carved stone idol, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_temple_age2.png` (Bronzezeit)
> Classic painted 2:1 isometric RTS game sprite of a Bronze Age ancient sanctuary temple with sandstone pylons, turquoise-blue painted frieze, sacred courtyard obelisks and golden brazier, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_temple_age3.png` (Eisenzeit)
> Classic painted 2:1 isometric RTS game sprite of an Iron Age classical white marble temple inspired by the Parthenon, Doric colonnade, triangular pediment with gilded relief, wide stairs and sunlit blue ceremonial banners, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

---

## 6. Marktplatz (`building_market`, 4 Zeitalter — `--width 215`)

### `building_market_age0.png` (Steinzeit)
> Classic painted 2:1 isometric RTS game sprite of a Stone Age barter clearing with hide-covered wooden stalls, baskets of grain, clay amphorae and animal pelts, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_market_age1.png` (Werkzeugzeit)
> Classic painted 2:1 isometric RTS game sprite of a Tool Age open-air wooden market square with colorful cloth canopies (blue, ochre, crimson), grain sacks, amphorae and wooden crate stacks, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_market_age2.png` (Bronzezeit)
> Classic painted 2:1 isometric RTS game sprite of a Bronze Age bustling Mediterranean agora market with sandstone arcades, striped blue-and-gold awnings, olive jars, spice tables and carpet rolls, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_market_age3.png` (Eisenzeit)
> Classic painted 2:1 isometric RTS game sprite of an Iron Age grand marble-pillared commercial forum with vaulted terracotta roof, merchant stalls, bronze scales, fountain and silk banners, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

---

## 7. Wachturm (`building_watch_tower`, 4 Zeitalter — `--height 168..184`)

### `building_watch_tower_age0.png` (`--height 168`)
> Classic painted 2:1 isometric RTS game sprite of a Stone Age crude wooden lookout platform on four timber stilts with rope ladder and torch, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_watch_tower_age1.png` (`--height 172`)
> Classic painted 2:1 isometric RTS game sprite of a Tool Age reinforced timber watch tower with mudbrick base, crenellated wooden parapet and lookout awning, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_watch_tower_age2.png` (`--height 178`)
> Classic painted 2:1 isometric RTS game sprite of a Bronze Age square sandstone guard tower with narrow arrow slits, stone battlements and terracotta cap roof, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_watch_tower_age3.png` (`--height 184`)
> Classic painted 2:1 isometric RTS game sprite of an Iron Age tall fortified marble-and-granite ballista tower with heavy bronze cresting, wide battlement deck and rooftop torsion ballista, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

---

## 8. Steinmauer (`building_stone_wall`, 4 Zeitalter — `--width 92`)

### `building_stone_wall_age0.png` (Steinzeit)
> Classic painted 2:1 isometric RTS game sprite of a single short segment of Stone Age sharpened wooden stake palisade wall bound with rope, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_stone_wall_age1.png` (Werkzeugzeit)
> Classic painted 2:1 isometric RTS game sprite of a single short segment of Tool Age stacked dry-stone and mudbrick low defensive wall with timber bracing, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_stone_wall_age2.png` (Bronzezeit)
> Classic painted 2:1 isometric RTS game sprite of a single short segment of Bronze Age cut sandstone defensive wall with crenellated top battlements, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.

### `building_stone_wall_age3.png` (Eisenzeit)
> Classic painted 2:1 isometric RTS game sprite of a single short segment of Iron Age massive reinforced limestone-and-marble fortification wall with heavy overhanging battlements and bronze trim, Age of Empires Definitive Edition painterly style, centered on a solid pure flat white #FFFFFF background, no terrain, no text.
