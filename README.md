# Fuse

Garmin Connect IQ watch face for the Forerunner 970.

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
