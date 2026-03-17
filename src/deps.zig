const builtin = @import("builtin");
const std = @import("std");
const process = @import("util/process.zig");

pub const Tools = struct {
    ffmpeg: []u8,
    ffprobe: []u8,
    ytdlp: []u8,
    bin_dir: []u8,

    pub fn deinit(self: *Tools, allocator: std.mem.Allocator) void {
        allocator.free(self.ffmpeg);
        allocator.free(self.ffprobe);
        allocator.free(self.ytdlp);
        allocator.free(self.bin_dir);
    }
};

pub fn prepare(allocator: std.mem.Allocator, writer: anytype) !Tools {
    const bin_dir = try toolsBinDir(allocator);
    errdefer allocator.free(bin_dir);

    if (try resolveTools(allocator, bin_dir)) |tools| {
        return tools;
    }

    try writer.interface.print("Installing runtime dependencies into {s}\n", .{bin_dir});
    try writer.interface.flush();

    try bootstrap(allocator, bin_dir);

    return (try resolveTools(allocator, bin_dir)) orelse error.DependencyBootstrapFailed;
}

fn resolveTools(allocator: std.mem.Allocator, bin_dir: []const u8) !?Tools {
    const ffmpeg = try resolveTool(allocator, bin_dir, "ffmpeg", versionArg("ffmpeg"));
    errdefer if (ffmpeg) |value| allocator.free(value);

    const ffprobe = try resolveTool(allocator, bin_dir, "ffprobe", versionArg("ffprobe"));
    errdefer if (ffprobe) |value| allocator.free(value);

    const ytdlp = try resolveTool(allocator, bin_dir, "yt-dlp", versionArg("yt-dlp"));
    errdefer if (ytdlp) |value| allocator.free(value);

    if (ffmpeg == null or ffprobe == null or ytdlp == null) return null;

    return .{
        .ffmpeg = ffmpeg.?,
        .ffprobe = ffprobe.?,
        .ytdlp = ytdlp.?,
        .bin_dir = try allocator.dupe(u8, bin_dir),
    };
}

fn resolveTool(
    allocator: std.mem.Allocator,
    bin_dir: []const u8,
    base_name: []const u8,
    version_arg: []const u8,
) !?[]u8 {
    const local_path = try toolPath(allocator, bin_dir, base_name);
    errdefer allocator.free(local_path);

    if (std.fs.accessAbsolute(local_path, .{})) {
        return local_path;
    } else |_| {}

    const argv = [_][]const u8{ base_name, version_arg };
    var capture = process.runCapture(allocator, &argv, 16 * 1024) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    defer capture.deinit(allocator);

    return try allocator.dupe(u8, base_name);
}

fn toolsBinDir(allocator: std.mem.Allocator) ![]u8 {
    const exe_dir = try std.fs.selfExeDirPathAlloc(allocator);
    defer allocator.free(exe_dir);

    const triplet = try std.fmt.allocPrint(allocator, "{s}-{s}", .{
        @tagName(builtin.os.tag),
        @tagName(builtin.cpu.arch),
    });
    defer allocator.free(triplet);

    return std.fs.path.join(allocator, &.{ exe_dir, "..", "tools", triplet, "bin" });
}

fn toolPath(allocator: std.mem.Allocator, bin_dir: []const u8, base_name: []const u8) ![]u8 {
    const file_name = if (builtin.os.tag == .windows and !std.mem.endsWith(u8, base_name, ".exe"))
        try std.fmt.allocPrint(allocator, "{s}.exe", .{base_name})
    else
        try allocator.dupe(u8, base_name);
    defer allocator.free(file_name);

    return std.fs.path.join(allocator, &.{ bin_dir, file_name });
}

fn versionArg(base_name: []const u8) []const u8 {
    return if (std.mem.eql(u8, base_name, "yt-dlp")) "--version" else "-version";
}

fn bootstrap(allocator: std.mem.Allocator, bin_dir: []const u8) !void {
    return switch (builtin.os.tag) {
        .linux => switch (builtin.cpu.arch) {
            .x86_64 => bootstrapLinux(allocator, bin_dir),
            else => error.UnsupportedDependencyBootstrap,
        },
        .windows => switch (builtin.cpu.arch) {
            .x86_64 => bootstrapWindows(allocator, bin_dir),
            else => error.UnsupportedDependencyBootstrap,
        },
        else => error.UnsupportedDependencyBootstrap,
    };
}

fn bootstrapLinux(allocator: std.mem.Allocator, bin_dir: []const u8) !void {
    const script =
        \\set -eu
        \\BIN_DIR="$1"
        \\TMP_DIR="$BIN_DIR/.tmp"
        \\mkdir -p "$BIN_DIR" "$TMP_DIR"
        \\download() {
        \\  URL="$1"
        \\  OUT="$2"
        \\  if command -v curl >/dev/null 2>&1; then
        \\    curl -L --fail --retry 3 "$URL" -o "$OUT"
        \\  elif command -v wget >/dev/null 2>&1; then
        \\    wget -O "$OUT" "$URL"
        \\  else
        \\    echo "curl or wget is required" >&2
        \\    exit 1
        \\  fi
        \\}
        \\if [ ! -x "$BIN_DIR/yt-dlp" ]; then
        \\  download 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp' "$TMP_DIR/yt-dlp"
        \\  mv "$TMP_DIR/yt-dlp" "$BIN_DIR/yt-dlp"
        \\  chmod +x "$BIN_DIR/yt-dlp"
        \\fi
        \\if [ ! -x "$BIN_DIR/ffmpeg" ] || [ ! -x "$BIN_DIR/ffprobe" ]; then
        \\  ARCHIVE="$TMP_DIR/ffmpeg.tar.xz"
        \\  EXTRACT_DIR="$TMP_DIR/ffmpeg-extract"
        \\  rm -rf "$EXTRACT_DIR"
        \\  mkdir -p "$EXTRACT_DIR"
        \\  download 'https://johnvansickle.com/ffmpeg/releases/ffmpeg-release-amd64-static.tar.xz' "$ARCHIVE"
        \\  tar -xf "$ARCHIVE" -C "$EXTRACT_DIR" --strip-components=1
        \\  cp "$EXTRACT_DIR/ffmpeg" "$BIN_DIR/ffmpeg"
        \\  cp "$EXTRACT_DIR/ffprobe" "$BIN_DIR/ffprobe"
        \\  chmod +x "$BIN_DIR/ffmpeg" "$BIN_DIR/ffprobe"
        \\fi
    ;

    const argv = [_][]const u8{
        "sh",
        "-c",
        script,
        "ascii-cinema-bootstrap",
        bin_dir,
    };

    var capture = process.runCapture(allocator, &argv, 1024 * 1024) catch |err| switch (err) {
        error.FileNotFound => return error.DependencyBootstrapFailed,
        else => return err,
    };
    defer capture.deinit(allocator);

    process.ensureSuccess(capture.term) catch return error.DependencyBootstrapFailed;
}

fn bootstrapWindows(allocator: std.mem.Allocator, bin_dir: []const u8) !void {
    const script =
        \\$ErrorActionPreference = 'Stop'
        \\$BinDir = $args[0]
        \\$TempDir = Join-Path $BinDir '.tmp'
        \\New-Item -ItemType Directory -Force -Path $BinDir | Out-Null
        \\New-Item -ItemType Directory -Force -Path $TempDir | Out-Null
        \\$YtDlpPath = Join-Path $BinDir 'yt-dlp.exe'
        \\$FfmpegPath = Join-Path $BinDir 'ffmpeg.exe'
        \\$FfprobePath = Join-Path $BinDir 'ffprobe.exe'
        \\if (-not (Test-Path $YtDlpPath)) {
        \\  Invoke-WebRequest -Uri 'https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp.exe' -OutFile $YtDlpPath
        \\}
        \\if (-not ((Test-Path $FfmpegPath) -and (Test-Path $FfprobePath))) {
        \\  $ZipPath = Join-Path $TempDir 'ffmpeg.zip'
        \\  $ExtractDir = Join-Path $TempDir 'ffmpeg-extract'
        \\  if (Test-Path $ExtractDir) { Remove-Item -Recurse -Force $ExtractDir }
        \\  Invoke-WebRequest -Uri 'https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip' -OutFile $ZipPath
        \\  Expand-Archive -Path $ZipPath -DestinationPath $ExtractDir -Force
        \\  $FfmpegExe = Get-ChildItem -Path $ExtractDir -Recurse -Filter 'ffmpeg.exe' | Select-Object -First 1
        \\  $FfprobeExe = Get-ChildItem -Path $ExtractDir -Recurse -Filter 'ffprobe.exe' | Select-Object -First 1
        \\  if ($null -eq $FfmpegExe -or $null -eq $FfprobeExe) { throw 'ffmpeg archive missing binaries' }
        \\  Copy-Item $FfmpegExe.FullName $FfmpegPath -Force
        \\  Copy-Item $FfprobeExe.FullName $FfprobePath -Force
        \\}
    ;

    const argv = [_][]const u8{
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-Command",
        script,
        bin_dir,
    };

    var capture = process.runCapture(allocator, &argv, 1024 * 1024) catch |err| switch (err) {
        error.FileNotFound => return error.DependencyBootstrapFailed,
        else => return err,
    };
    defer capture.deinit(allocator);

    process.ensureSuccess(capture.term) catch return error.DependencyBootstrapFailed;
}
