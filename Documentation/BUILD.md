# Building

`StrikeAR.xcodeproj` is generated from `project.yml` and not committed. Do not edit it; change
`project.yml` and generate again.

## On a Mac

Needs Xcode 26.

```sh
Scripts/bootstrap.sh          # downloads XcodeGen 2.46.0 and checks its checksum
Scripts/generate-project.sh   # creates StrikeAR.xcodeproj
open StrikeAR.xcodeproj
```

| Script | Result |
|---|---|
| `Scripts/test-core.sh` | Tests the game logic. Also runs on Linux. |
| `Scripts/build-simulator.sh` | Builds for the Simulator and runs all app tests. Set `SIMULATOR` for another model. |
| `Scripts/build-device.sh` | Compiles Release for iPhone without signing. Cannot be installed. |
| `Scripts/package-unsigned-ipa.sh` | Packs that build as an unsigned IPA for signing yourself. |
| `Scripts/export-ipa.sh` | Makes a signed IPA. See [SIGNING.md](SIGNING.md). |

None of these except the last needs an Apple account.

## Without a Mac

`.github/workflows/ios-ci.yml` runs on every push to `main` and `claude/**`. It tests the game logic on
Linux, packs the unsigned IPA on macOS, then tests the app in four Simulators, one after the other. The IPA
is there before the Simulator tests, so check their result before trusting it. Errors appear as annotations.
Screenshots from the UI tests are in the job logs. A failed job also keeps `TestResults.xcresult`.

On a public repository standard runners are free
([GitHub](https://docs.github.com/en/billing/concepts/product-billing/github-actions)).
macOS minutes cost about ten times as much as Linux minutes on a private repository. When this was
written, GitHub Free included $12 of usage a month, or roughly 190 macOS minutes
([allowance](https://docs.github.com/en/billing/reference/product-usage-included),
[prices](https://docs.github.com/en/billing/reference/actions-runner-pricing)).

## Regenerating assets

Both scripts are optional; their output is committed.

```sh
pip install bpy==5.1.2 numpy pillow
python Scripts/assets/generate_weapons.py --help
python Scripts/assets/generate_icon.py StrikeAR/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png
```
