# Asset licences

Everything except the weapon sounds was made for this project. There are no third-party models,
textures, fonts or images.

| Asset | Source |
|---|---|
| Weapons and enemies, `StrikeAR/Resources/Models/*.usdz` | `Scripts/assets/generate_weapons.py` and `generate_monsters.py`, made with Blender |
| `StrikeAR/Resources/Thumbnails/*.png` | Rendered from the same models by the same scripts |
| Attachments, light, smoke and debris | Drawn in code: `WeaponModel.swift`, `SpriteAtlas.swift`, `EffectsPool.swift` |
| App icon | `Scripts/assets/generate_icon.py` |
| Interface icons and logo | Drawn in `StrikeAR/DesignSystem/GameIcon.swift` |
| Weapon sounds, `StrikeAR/Resources/Sounds/*.wav` | CC0 recordings, processed by `Scripts/assets/build_sounds.py`. See [SOURCES.md](StrikeAR/Resources/Sounds/SOURCES.md) |
| Other sounds | Synthesized at launch by `SoundSynth.swift` |
| Text | iOS system font |

The weapons are fictional. They have outer shapes only: no working mechanism and no real
manufacturer's design or name.

Build tool, not shipped in the app: [XcodeGen](https://github.com/yonaskolb/XcodeGen) (MIT).
