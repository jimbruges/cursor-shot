# CursorShot

A macOS menu bar app that records a cropped region around your cursor at a fixed aspect ratio with variable zoom. Perfect for recording focused tutorials, demos, and walkthroughs without capturing your entire screen.

## Features

- **Cursor-tracking crop** - Records a fixed-aspect-ratio region that follows your cursor
- **Fn+Scroll zoom** - Zoom in/out of the recording area in real time
- **Fn+Click record** - Start and stop recording with a global hotkey
- **Click animations** - Bounce or circle indicator on click (configurable)
- **Multiple cursor modes** - Hidden, system cursor from screen capture, or drawn overlay
- **Configurable output** - 720p/1080p/4K, 9:16/16:9/1:1/3:4/4:3 aspect ratios
- **Cursor smoothing** - Adjustable EMA smoothing for buttery-smooth tracking
- **Live overlay** - Always-visible crop region border so you know what's being recorded

## Installation

### Download

Grab the latest `.dmg` from [Releases](../../releases) and drag CursorShot to your Applications folder.

**First launch:** macOS will block the app because it's not notarized. To open it:

1. Try to open CursorShot — macOS will show a "cannot be opened" dialog
2. Go to **System Settings > Privacy & Security**
3. Scroll down — you'll see "CursorShot was blocked from opening"
4. Click **Open Anyway**
5. Enter your password to confirm

Or skip all that with Terminal:
```bash
xattr -cr /Applications/CursorShot.app
open /Applications/CursorShot.app
```

### Build from source

```bash
git clone https://github.com/YOUR_USERNAME/cursorshot.git
cd cursorshot
./build.sh
```

Then drag `.build/CursorShot.app` to Applications.

## Usage

| Action | Control |
|---|---|
| Start/stop recording | Fn+Click, or click menu bar icon |
| Zoom in/out | Fn+Scroll |
| Click animation | Plain click (bounce or circle) |
| Settings | Click menu bar icon > Settings |

## Permissions

On first launch, CursorShot will request:

- **Screen Recording** - Required to capture your screen (System Settings > Privacy & Security > Screen Recording)
- **Accessibility** - Required for cursor type detection in "Drawn Over Crop" mode (System Settings > Privacy & Security > Accessibility)

## Settings

| Setting | Options |
|---|---|
| Aspect Ratio | 9:16, 16:9, 1:1, 3:4, 4:3 |
| Output Resolution | 720p, 1080p, 4K |
| Cursor Position | Center, Top, Bottom, Left, Right |
| Cursor | Hidden, From Screen Capture, Drawn Over Crop |
| Click Animation | None, Circle, Bounce |
| Cursor Smoothing | 0-100% (0 = instant tracking) |
| Save Location | Any directory (defaults to Desktop) |

## Requirements

- macOS 15.0+
- Swift 6.0+ (for building from source)

## License

[MIT](LICENSE)
