# ASCII Cinema

ASCII Cinema is a terminal media player written in Zig that turns videos and images into high-detail ASCII frames with truecolor ANSI output.

![Preview](./ft1.png)

It supports:

- YouTube video URLs through `yt-dlp`
- Local video files
- Local image files
- Web image URLs
- Linux and Windows builds through `build.zig`

## Requirements

- Zig `0.15.2` or newer
- A terminal with ANSI truecolor support

## Build

```bash
zig build -Doptimize=ReleaseFast
```

## Run

```bash
zig build run -Doptimize=ReleaseFast
```

On first run, the application automatically bootstraps its runtime dependencies into a local tools directory next to the built executable.

The application shows a menu, asks for the source type, then asks for the path or URL.

## Notes

- Video playback is rendered directly in the terminal with a dense ASCII gradient and per-cell RGB color.
- Image playback renders a single frame and waits for `Enter`.
- YouTube support resolves the best available video stream URL with `yt-dlp`, then decodes it with `ffmpeg`.
- Audio playback is intentionally not included.
- Linux bootstrap downloads a local static `ffmpeg` bundle and a `yt-dlp` binary.
- Windows bootstrap downloads `yt-dlp.exe` and a local `ffmpeg` bundle.

## Cross-platform

The project is designed for:

- Linux
- Windows

The executable is built from the same Zig codebase with `build.zig`.

## Runtime dependencies

The project attempts to install and use these automatically on first run:

- `ffmpeg`
- `ffprobe`
- `yt-dlp`

If automatic bootstrap is unavailable on your machine, install them manually and keep them available in `PATH`.
