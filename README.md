# Fuse

Garmin Connect IQ watch face for the Forerunner 970.

Built with AI assistance (GitHub Copilot).

## Requirements

- [Connect IQ SDK](https://developer.garmin.com/connect-iq/sdk/) 9.3+ installed with the SDK Manager, plus the `fr970` device
- A developer key named `developer_key` in the project root. Never commit it.

Put the SDK tools on your `PATH` (macOS):

```sh
export PATH="$(cat "$HOME/Library/Application Support/Garmin/ConnectIQ/current-sdk.cfg")bin:$PATH"
```

## Build

```sh
monkeyc -f monkey.jungle -d fr970 -y developer_key -o bin/fuse.prg
```

## Simulate

```sh
connectiq
monkeydo bin/fuse.prg fr970
```

Start `connectiq` (the simulator) first and wait for it to open.

## Install

The FR970 connects over MTP, so it does not mount as a drive on macOS. Use [OpenMTP](https://openmtp.ganeshrvel.com/):

1. Connect the watch over USB.
2. Copy `bin/fuse.prg` to `GARMIN/APPS` on the watch.
3. Disconnect the watch, then select Fuse in the watch face list.

## Settings

Change these in Garmin Connect (phone) or on the watch (hold the face, then select Customize).

- **Accent Color** and **Chart Color**
- **Chart Window**: 4 h or 12 h of history
- **Ring**: Off, Steps, Floors, Intensity Minutes, Body Battery, Watch Battery
- **Top Zone** and **Bottom Zone**: 3 metrics or 1 chart
- **Charts**: Heart Rate, Body Battery, Stress, SpO2, Elevation, Temperature, Steps (7 days), Load Ratio (7 days)
- **Show Seconds** and **Date Above Time**

Load Ratio uses intensity minutes, because Connect IQ has no training load API. It needs about 1 week of data after install.

## Fonts

- [Barlow Condensed](https://fonts.google.com/specimen/Barlow+Condensed), SIL Open Font License (`resources/fonts/OFL.txt`)
- [Material Symbols](https://fonts.google.com/icons), Apache License 2.0 (`resources/fonts/MaterialSymbols-LICENSE.txt`)

`tools/generate-fonts.py` converts them to bitmap fonts with [fontbm](https://github.com/vladimirgamalyan/fontbm).
