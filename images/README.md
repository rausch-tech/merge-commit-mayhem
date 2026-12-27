# Images

Composite spritesheets + single-asset images für MCM. Generiert per AI nach den Prompts in `merge_conflict_mayhem_project/docs/05_asset_pack_master_prompt.md`, außer `ingame.png` (Screenshot des 3D-Clients).

## Quellen für verkleinerte Kopien

Die Clients laden diese Sheets nicht direkt, sondern Kopien daraus:

| Datei                      | 2D-Client (`static/images/2d/`) | Godot-Client (`godot-3d/assets/ui/icons/`) |
| -------------------------- | ------------------------------- | ------------------------------------------ |
| `logo.png`                 | `logo.webp`                     | -                                          |
| `figuren.png`              | `characters.webp`               | -                                          |
| `sabotage_icons.png`       | `sabotages.webp`                | Icons                                      |
| `ui_icon_set.png`          | `icons.webp`                    | Icons                                      |
| `role_badges.png`          | `badges.webp`                   | Icons                                      |
| `action_ability_icons.png` | -                               | Icons                                      |

## Direkt genutzt

| Datei        | Verwendung                                                     |
| ------------ | -------------------------------------------------------------- |
| `cover.png`  | Titelbild in `README.md`, Prüfung in `scripts/deploy_smoke.py` |
| `ingame.png` | Vorschaubild der Webseiten beim Teilen von Links               |

## Nicht genutzt, als Ausgangsmaterial behalten

| Datei                   | Inhalt                        |
| ----------------------- | ----------------------------- |
| `buttons.png`           | UI-Buttons                    |
| `pansels_ui_frames.png` | Panel- und Frame-Hintergründe |
| `room_labels.png`       | Schilder für Räume            |

## Hinweise

- **Keine Bildbearbeitung committen ohne Notiz.** Diese Sheets sind die einzige Quelle. Wenn du sie zerschnipselst (z. B. einzelne Tiles als separate PNGs), benenn die Originale nicht um.
- **Sprite-Coords stehen im Code**, nicht in den Sheets. `static/sprites.js` bezieht sich auf die gepackten Atlanten in `static/images/2d/`, nicht auf die Originale hier. Wenn du einen Atlas neu erzeugst, prüf, ob die `SPRITES`-Einträge noch passen.
- **Lizenz:** AI-generiert von Sven für dieses Projekt. Keine externe Verwendung ohne Rücksprache.
