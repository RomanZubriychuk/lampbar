# LampBar

A macOS menu bar app for Yongnuo lamps over Bluetooth, tested with the YN150WY and YN360 mini.

    swift test
    ./build.sh
    cp -R build/LampBar.app ~/Applications/   # quit LampBar and delete the old copy first

New lamps nearby are listed in the menu and connect only after you press Add. Right-click a lamp to forget it.

While the app runs, the `lamp` tool inside it (`LampBar.app/Contents/Helpers/lamp`) controls the same lamps.
Run it without arguments to see the commands.

Effects follow the order of the YONGNUO app (YN360 mini) and the YN150 Ultra Bi manual (YN150). Lamps do not report
effects, so the app cannot confirm them. The preset temperatures are typical values, not the ones from the YONGNUO app.

`swift scripts/make-icon.swift` draws `AppIcon.icns` again.

Scenes are stored in `~/Library/Application Support/LampBar/scenes.json`.

The lamp commands come from the reverse engineering notes of
[yn360-ble](https://github.com/hudsonbrendon/yn360-ble/blob/HEAD/HARDWARE.md) (MIT).
