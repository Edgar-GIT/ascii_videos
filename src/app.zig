const std = @import("std");
const deps = @import("deps.zig");
const errors = @import("errors.zig");
const source = @import("media/source.zig");
const youtube = @import("media/youtube.zig");
const probe = @import("media/probe.zig");
const decoder = @import("media/decoder.zig");
const ascii = @import("render/ascii.zig");
const terminal = @import("platform/terminal.zig");

pub const AppError = errors.AppError;

pub fn run(allocator: std.mem.Allocator) !void {
    const stdin_reader = std.fs.File.stdin().deprecatedReader();
    var stdout_buffer: [262144]u8 = undefined;
    var stdout_writer = std.fs.File.stdout().writer(&stdout_buffer);
    var tools = try deps.prepare(allocator, &stdout_writer);
    defer tools.deinit(allocator);

    try printMenu(&stdout_writer);

    const selected_kind = try readSourceKind(allocator, &stdin_reader, &stdout_writer);
    const raw_input = try readSourceInput(allocator, &stdin_reader, &stdout_writer, selected_kind);
    defer allocator.free(raw_input);

    const resolved_input = try resolveInput(allocator, tools.ytdlp, selected_kind, raw_input);
    defer if (resolved_input.ptr != raw_input.ptr) allocator.free(resolved_input);

    if (source.isVideo(selected_kind)) {
        const info = try probe.video(allocator, tools.ffprobe, resolved_input);
        try playVideo(allocator, &stdout_writer, tools.ffmpeg, resolved_input, info);
        return;
    }

    const info = try probe.image(allocator, tools.ffprobe, resolved_input);
    try showImage(allocator, &stdin_reader, &stdout_writer, tools.ffmpeg, resolved_input, info);
}

fn printMenu(writer: anytype) !void {
    try writer.interface.writeAll(
        "ASCII Cinema\n" ++
            "1. YouTube video URL\n" ++
            "2. Local video file\n" ++
            "3. Local image file\n" ++
            "4. Web image URL\n\n",
    );
    try writer.interface.flush();
}

fn readSourceKind(allocator: std.mem.Allocator, reader: anytype, writer: anytype) !source.Kind {
    try writer.interface.writeAll("Select a source [1-4]: ");
    try writer.interface.flush();

    const line = try reader.readUntilDelimiterOrEofAlloc(allocator, '\n', 32);
    defer if (line) |value| allocator.free(value);

    const trimmed = std.mem.trim(u8, line orelse return AppError.InvalidSelection, " \t\r\n");
    if (trimmed.len == 0) return AppError.InvalidSelection;

    return switch (trimmed[0]) {
        '1' => .youtube_video,
        '2' => .local_video,
        '3' => .local_image,
        '4' => .web_image,
        else => AppError.InvalidSelection,
    };
}

fn readSourceInput(
    allocator: std.mem.Allocator,
    reader: anytype,
    writer: anytype,
    kind: source.Kind,
) ![]u8 {
    const prompt = switch (kind) {
        .youtube_video => "Paste the YouTube video URL: ",
        .local_video => "Paste the local video path: ",
        .local_image => "Paste the local image path: ",
        .web_image => "Paste the web image URL: ",
    };

    try writer.interface.writeAll(prompt);
    try writer.interface.flush();

    const line = try reader.readUntilDelimiterOrEofAlloc(allocator, '\n', 8192);
    const raw = line orelse return AppError.EmptyInput;
    errdefer allocator.free(raw);

    const trimmed = std.mem.trim(u8, raw, " \t\r\n");
    if (trimmed.len == 0) return AppError.EmptyInput;

    const normalized = try normalizeInput(allocator, trimmed);
    allocator.free(raw);
    return normalized;
}

fn normalizeInput(allocator: std.mem.Allocator, value: []const u8) ![]u8 {
    if (value.len >= 2) {
        const first = value[0];
        const last = value[value.len - 1];
        if ((first == '"' and last == '"') or (first == '\'' and last == '\'')) {
            return allocator.dupe(u8, value[1 .. value.len - 1]);
        }
    }
    return allocator.dupe(u8, value);
}

fn resolveInput(
    allocator: std.mem.Allocator,
    ytdlp_path: []const u8,
    kind: source.Kind,
    raw_input: []u8,
) ![]u8 {
    return switch (kind) {
        .youtube_video => youtube.resolveVideoStream(allocator, ytdlp_path, raw_input) catch |err| switch (err) {
            error.FileNotFound => AppError.MissingYtDlp,
            error.ExternalCommandFailed => AppError.ExternalCommandFailed,
            else => err,
        },
        else => raw_input,
    };
}

fn playVideo(
    allocator: std.mem.Allocator,
    writer: anytype,
    ffmpeg_path: []const u8,
    input: []const u8,
    info: probe.VideoInfo,
) !void {
    const size = terminal.getSize();
    const dims = ascii.fitToTerminal(info.width, info.height, size.cols, size.rows);

    var renderer = try ascii.Renderer.init(allocator, dims.width, dims.height);
    defer renderer.deinit(allocator);

    var stream = decoder.Decoder.initVideo(allocator, ffmpeg_path, input, dims.width, dims.height) catch |err| switch (err) {
        error.FileNotFound => return AppError.MissingFfmpeg,
        else => return err,
    };
    defer stream.deinit(allocator);

    const frame = try allocator.alloc(u8, renderer.frameBytes());
    defer allocator.free(frame);

    try terminal.enter(writer);
    defer terminal.leave(writer);

    const frame_duration_ns = fpsToFrameDuration(info.fps);
    const start = std.time.Instant.now() catch null;
    var frame_index: u64 = 0;

    while (true) {
        const has_frame = try stream.readFrame(frame);
        if (!has_frame) break;

        try renderer.renderFrame(writer, frame);

        if (start) |origin| {
            frame_index += 1;
            const target_ns = frame_index * frame_duration_ns;
            const now = std.time.Instant.now() catch continue;
            const elapsed = now.since(origin);
            if (target_ns > elapsed) {
                std.Thread.sleep(target_ns - elapsed);
            }
        }
    }

    stream.finish() catch |err| switch (err) {
        error.ExternalCommandFailed => return AppError.PlaybackFailed,
        else => return err,
    };
}

fn showImage(
    allocator: std.mem.Allocator,
    reader: anytype,
    writer: anytype,
    ffmpeg_path: []const u8,
    input: []const u8,
    info: probe.ImageInfo,
) !void {
    const size = terminal.getSize();
    const usable_rows: u16 = if (size.rows > 1) size.rows - 1 else 1;
    const dims = ascii.fitToTerminal(info.width, info.height, size.cols, usable_rows);

    var renderer = try ascii.Renderer.init(allocator, dims.width, dims.height);
    defer renderer.deinit(allocator);

    var stream = decoder.Decoder.initImage(allocator, ffmpeg_path, input, dims.width, dims.height) catch |err| switch (err) {
        error.FileNotFound => return AppError.MissingFfmpeg,
        else => return err,
    };
    defer stream.deinit(allocator);

    const frame = try allocator.alloc(u8, renderer.frameBytes());
    defer allocator.free(frame);

    try terminal.enter(writer);
    defer terminal.leave(writer);

    const has_frame = try stream.readFrame(frame);
    if (!has_frame) return AppError.PlaybackFailed;

    try renderer.renderFrame(writer, frame);
    try writer.interface.writeAll("\nPress Enter to exit...");
    try writer.interface.flush();

    stream.finish() catch |err| switch (err) {
        error.ExternalCommandFailed => return AppError.PlaybackFailed,
        else => return err,
    };

    const line = try reader.readUntilDelimiterOrEofAlloc(allocator, '\n', 32);
    if (line) |value| allocator.free(value);
}

fn fpsToFrameDuration(fps: f64) u64 {
    const effective_fps = if (fps > 0.1) fps else 30.0;
    const duration = @as(f64, @floatFromInt(std.time.ns_per_s)) / effective_fps;
    return @intFromFloat(@max(duration, 1.0));
}

test "fps fallback is stable" {
    try std.testing.expect(fpsToFrameDuration(0.0) > 0);
}
