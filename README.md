# Mixi

<img src="icon.png" width="96" alt="Mixi icon">

Per-app volume for macOS, in the menu bar. One slider and one mute button per app that is playing sound. Nothing else.

![Mixi](screenshot.png)

- Remembers your volumes and can open at login
- macOS 14.2+, no dependencies, no driver to install
- Apps left at 100% are not touched at all
- English and Mongolian interface

## Install

Built for Apple silicon and Intel. Not yet tested on an Intel Mac.

1. Download `Mixi.zip` from [Releases](../../releases), unzip, move `Mixi.app` to Applications.
2. The app is not notarized. On first launch macOS blocks it: open **System Settings → Privacy & Security** and click **Open Anyway**.
3. When you move a slider, macOS asks for audio capture permission. Click **Allow**. Audio is never recorded or sent anywhere.

Or build it yourself (Command Line Tools are enough): `./build.sh`

## Status

Early version. Capturing another app's audio has been tested on macOS 26. Not yet verified by hand: switching output devices, and sound recovering if Mixi crashes. Please open an issue if something is off.

## Монголоор

App бүрийн дууг тусад нь тохируулна: menu bar дээрх icon дээр дараад slider-ыг хөдөлгө. Жишээ нь хурлын дууг чанга, хөгжмөө намуун байлгана.

## More small Mac tools

- [TextCrop](https://github.com/4nand1/textcrop): copy text from anywhere on screen
- [Shahagch](https://github.com/4nand1/shahagch): shrink files to fit an upload limit
- [Usgeer](https://github.com/4nand1/usgeer): Mongolian amount in words
- [Bileg](https://github.com/4nand1/bileg): Mongolian lunar calendar

MIT
