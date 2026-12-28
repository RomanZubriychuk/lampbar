# LampBar

A macOS menu bar app that controls Yongnuo lamps over Bluetooth: power, brightness, colour temperature,
presets, effects and saved scenes. It also comes with a command line tool for scripts.

This is an unofficial project and is not connected with Yongnuo.

## Lamps

| Lamp | Works |
|---|---|
| YN150WY (YN150 bi-colour) | White light 3200-5600K, 12 effects |
| YN360 mini | White light 2700-7500K, 31 effects |

Other Yongnuo lamps may work for white light if they use the same protocol, but nobody has tried them.
RGB colour is not supported yet.

## Install

You need macOS 14 or later and Xcode.

    git clone https://github.com/RomanZubriychuk/lampbar.git
    cd lampbar
    ./build.sh
    mkdir -p ~/Applications
    cp -R build/LampBar.app ~/Applications/
    open ~/Applications/LampBar.app

To update, quit LampBar and delete the old copy first.

1. Allow Bluetooth when macOS asks.
2. Close the YONGNUO app on your phone, because it can keep the lamps busy.
3. Click the light bulb in the menu bar and press Add next to your lamp.

Right-click a lamp to forget it.

Some effects flash quickly. Take care if anyone nearby is sensitive to flashing light.

## Command line

While the app runs, the `lamp` tool inside it controls the same lamps:

    ~/Applications/LampBar.app/Contents/Helpers/lamp status
    ~/Applications/LampBar.app/Contents/Helpers/lamp set 150 brightness=40 preset=tungsten
    ~/Applications/LampBar.app/Contents/Helpers/lamp set 360 effect=candlelight speed=3
    ~/Applications/LampBar.app/Contents/Helpers/lamp save Evening
    ~/Applications/LampBar.app/Contents/Helpers/lamp scene Evening

Run it without arguments to see all commands.

## Good to know

- Lamps do not report effects, so the app cannot confirm that one is playing.
- Effects follow the order of the YONGNUO app (YN360 mini) and the YN150 Ultra Bi manual (YN150).
  Only a few have been checked on the lamps. Please open an issue if a name does not match.
- The preset temperatures are typical values, not the ones from the YONGNUO app.
- Scenes are stored in `~/Library/Application Support/LampBar/scenes.json`.

## Development

    swift test
    swift scripts/make-icon.swift   # draws AppIcon.icns again

The lamp commands come from the reverse engineering notes of
[yn360-ble](https://github.com/hudsonbrendon/yn360-ble/blob/HEAD/HARDWARE.md) (MIT).

## License

MIT, see [LICENSE](LICENSE).
