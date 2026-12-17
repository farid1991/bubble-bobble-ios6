# Bubble Bobble — 32-bit iOS 6 Theos Port

A native iOS port of the *Bubble Bobble* (NES) static recompilation, based on [Junior-Jones/Bubble-Bobble-NES-Static-Recomp](https://github.com/Junior-Jones/Bubble-Bobble-NES-Static-Recomp).

This project targets legacy 32-bit iOS devices running iOS 6.0+, using Theos and the iOS 6.1 SDK.

## Supported Build Configuration

| Component | Configuration |
|---|---|
| Build system | Theos |
| SDK | **iPhoneOS 6.1 SDK** |
| Minimum deployment target | iOS 6.0 |
| Architectures | armv7, armv7s |
| Compiler | Clang / LLVM |
| Objective-C | ARC |
| C | C11 |
| Video | OpenGL ES 1.1 (CoreGraphics fallback) |
| Audio | AudioQueue, 48 kHz mono |
| Package format | Debian (.deb), optional unsigned .ipa |

**Important:** iOS 6.1 SDK is currently the only tested and supported SDK. Newer SDKs (iOS 7.1, 9.3, 10.3, etc.) may work with adjustments but are not officially supported yet.

## Supported Devices

The build targets 32-bit ARM architectures:

- **armv7:** iPhone 3GS, iPhone 4, iPhone 4S, iPod touch 4G/5G, iPad 2/3, iPad mini 1.
- **armv7s:** iPhone 5, iPad 4.

The original iPad (1st generation) is not supported because it cannot run iOS 6.

## Requirements

- Linux host
- Git
- Existing Theos installation
- iPhoneOS6.1.sdk installed in `$THEOS/sdks/`
- 32-bit ARM iOS toolchain
- A legally obtained *Bubble Bobble (USA)* `.nes` ROM
- SSH access to the target device (optional, for direct installation)

The build script automatically detects Theos in:

- `$THEOS`
- `~/theos`
- `/opt/theos`

## Building

### 1. Get this repository

```bash
git clone https://github.com/farid1991/bubble-bobble-ios6.git
cd bubble-bobble-ios6
```

### 2. Build
```bash
chmod +x build_all.sh
./build_all.sh
```

The script handles:
- Checking build tools and Theos.
- Checking the iOS 6.1 SDK.
- Downloading upstream Bubble-Bobble-NES-Static-Recomp sources into `build-ios6/`.
- Applying the iOS 6 Objective-C port, resources and Theos metadata.
- Applying the fast scanline/tile PPU renderer patch.
- Building the application for armv7 and armv7s.

### 3. Build options
Environment variables can be used to change the build:
```bash
ARCHS="armv7" ./build_all.sh          # armv7 only
BB_IOS_USE_GLES=0 ./build_all.sh      # CoreGraphics video instead of OpenGL ES 1.1
MAKE_IPA=1 ./build_all.sh             # also create an unsigned .ipa
ROM_PATH=/path/to/rom.nes ./build_all.sh   # bundle your ROM into the app
```

Other overrides: `SDK_VERSION`, `DEPLOY_TARGET`, `WORK_DIR`, `UPSTREAM_URL` and `UPSTREAM_REF`.

The generated Debian package is placed in `build-ios6/Bubble-Bobble-NES-Static-Recomp/packages/`.
The unsigned .ipa, when requested, is placed in `build-ios6/`.

To install directly on a connected device over SSH, run from the upstream checkout:
```bash
cd build-ios6/Bubble-Bobble-NES-Static-Recomp
make package install FINALPACKAGE=1 THEOS_DEVICE_IP=192.168.1.x
```


## SDK Compatibility
The current Makefile uses:
```
ARCHS = armv7 armv7s
TARGET = iphone:clang:6.1:6.0
```

The iOS 6.1 SDK is the reference build environment.

Although newer SDKs may retain 32-bit ARM support, they can introduce differences in framework availability, compiler behavior, linking and runtime compatibility.

Experimental newer SDK builds may require Makefile adjustments and additional testing on actual iOS 6 devices.


## Installing the ROM
The upstream project does not include copyrighted game assets. Copy your legally obtained ROM into the application's Documents directory:
- `bubble_bobble.nes`

The app also accepts `Bubble Bobble (USA).nes` or any other `.nes` file in Documents, and checks `/var/mobile/Media/BubbleBobble/bubble_bobble.nes` as a fallback. A ROM bundled with `ROM_PATH` is used if none of these are found.

The application is installed under /Applications, so iTunes File Sharing is not available by default.

You can transfer the ROM using:
- `Filza / iFile`
- `SSH / SCP`

The Documents directory is located under:
```
/var/mobile/Documents/
```


## Controls
- On-screen analog stick, **A**, **B**, **SELECT** and **START**.
- **PAUSE** and **SOUND** (mute) buttons.
- In landscape the picture is slightly reduced so the stick and buttons sit in the side gutters instead of covering the game.
- Save states are not supported.


## Upstream Projects
This project downloads its upstream dependency during build:
- [Bubble-Bobble-NES-Static-Recomp](https://github.com/Junior-Jones/Bubble-Bobble-NES-Static-Recomp)

Its source code is not included directly in this repository. The build script retrieves the required repository.

Please refer to the upstream repository for its licensing terms.


## AI Assistance Disclaimer

This project was developed with assistance from AI tools, including:

- ChatGPT by OpenAI
- Claude by Anthropic

AI tools were used to assist with code development, debugging, compatibility fixes, build configuration, and documentation.

All generated or suggested changes are subject to human review, testing, and verification. AI assistance does not imply endorsement by OpenAI or Anthropic.


## License
See the upstream project and its license for source-code licensing information.
