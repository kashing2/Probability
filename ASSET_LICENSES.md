# Asset licences

Everything except the weapon sounds and the bodies of the human characters was made for this project.
There are no third-party textures, fonts or images.

| Asset | Source |
|---|---|
| Weapons and enemies, `StrikeAR/Resources/Models/*.usdz` | `Scripts/assets/generate_weapons.py` and `generate_monsters.py`, made with Blender |
| Infected, soldiers, operator and hostage | Clothes, armour, wounds and textures: `Scripts/assets/generate_humans.py`. Body shape, skeleton and skin weights: MakeHuman base mesh, released under CC0 by its authors, taken from the data in [anny](https://github.com/naver/anny) 0.6.2 |
| Hangar of the lobby, `StrikeAR/Resources/Lobby/` | `Scripts/assets/generate_lobby.py`, made and lit with Blender |
| `StrikeAR/Resources/Thumbnails/*.png` | Rendered from the same models by the same scripts and `render_portraits.py` |
| Attachments, light, smoke and debris | Drawn in code: `WeaponModel.swift`, `SpriteAtlas.swift`, `EffectsPool.swift` |
| App icon | `Scripts/assets/generate_icon.py` |
| Interface icons and logo | Drawn in `StrikeAR/DesignSystem/GameIcon.swift` |
| Weapon sounds, `StrikeAR/Resources/Sounds/*.wav` | CC0 recordings, processed by `Scripts/assets/build_sounds.py`. See [SOURCES.md](StrikeAR/Resources/Sounds/SOURCES.md) |
| Other sounds | Synthesized at launch by `SoundSynth.swift` |
| Text | iOS system font |

The weapons are fictional. They have outer shapes only: no working mechanism and no real
manufacturer's design or name.

Build tool, not shipped in the app: [XcodeGen](https://github.com/yonaskolb/XcodeGen) (MIT).
