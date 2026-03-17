const std = @import("std");
const process = @import("../util/process.zig");
const errors = @import("../errors.zig");

pub const VideoInfo = struct {
    width: u32,
    height: u32,
    fps: f64,
};

pub const ImageInfo = struct {
    width: u32,
    height: u32,
};

pub fn video(allocator: std.mem.Allocator, ffprobe_path: []const u8, input: []const u8) !VideoInfo {
    const argv = [_][]const u8{
        ffprobe_path,
        "-v",
        "error",
        "-select_streams",
        "v:0",
        "-show_entries",
        "stream=width,height,avg_frame_rate",
        "-of",
        "csv=p=0:s=x",
        input,
    };

    var capture = process.runCapture(allocator, &argv, 64 * 1024) catch |err| switch (err) {
        error.FileNotFound => return errors.AppError.MissingFfprobe,
        else => return err,
    };
    defer capture.deinit(allocator);

    try process.ensureSuccess(capture.term);

    const line = process.firstNonEmptyLine(capture.stdout) orelse return errors.AppError.ExternalCommandFailed;
    var parts = std.mem.splitScalar(u8, line, 'x');

    const width_text = parts.next() orelse return errors.AppError.ExternalCommandFailed;
    const height_text = parts.next() orelse return errors.AppError.ExternalCommandFailed;
    const fps_text = parts.next() orelse return errors.AppError.ExternalCommandFailed;

    return .{
        .width = try std.fmt.parseInt(u32, width_text, 10),
        .height = try std.fmt.parseInt(u32, height_text, 10),
        .fps = try parseRate(fps_text),
    };
}

pub fn image(allocator: std.mem.Allocator, ffprobe_path: []const u8, input: []const u8) !ImageInfo {
    const argv = [_][]const u8{
        ffprobe_path,
        "-v",
        "error",
        "-select_streams",
        "v:0",
        "-show_entries",
        "stream=width,height",
        "-of",
        "csv=p=0:s=x",
        input,
    };

    var capture = process.runCapture(allocator, &argv, 64 * 1024) catch |err| switch (err) {
        error.FileNotFound => return errors.AppError.MissingFfprobe,
        else => return err,
    };
    defer capture.deinit(allocator);

    try process.ensureSuccess(capture.term);

    const line = process.firstNonEmptyLine(capture.stdout) orelse return errors.AppError.ExternalCommandFailed;
    var parts = std.mem.splitScalar(u8, line, 'x');

    const width_text = parts.next() orelse return errors.AppError.ExternalCommandFailed;
    const height_text = parts.next() orelse return errors.AppError.ExternalCommandFailed;

    return .{
        .width = try std.fmt.parseInt(u32, width_text, 10),
        .height = try std.fmt.parseInt(u32, height_text, 10),
    };
}

fn parseRate(value: []const u8) !f64 {
    if (std.mem.indexOfScalar(u8, value, '/')) |sep| {
        const numerator = try std.fmt.parseFloat(f64, value[0..sep]);
        const denominator = try std.fmt.parseFloat(f64, value[sep + 1 ..]);
        if (denominator == 0.0) return 0.0;
        return numerator / denominator;
    }

    return std.fmt.parseFloat(f64, value);
}

test "rate parser accepts rational input" {
    try std.testing.expectApproxEqAbs(29.97002997002997, try parseRate("30000/1001"), 0.0001);
}
