const std = @import("std");
const process = @import("../util/process.zig");
const errors = @import("../errors.zig");

pub fn resolveVideoStream(allocator: std.mem.Allocator, ytdlp_path: []const u8, url: []const u8) ![]u8 {
    const argv = [_][]const u8{
        ytdlp_path,
        "--no-playlist",
        "--no-warnings",
        "-g",
        "-f",
        "bestvideo[ext=mp4]/bestvideo/best",
        url,
    };

    var capture = process.runCapture(allocator, &argv, 1024 * 256) catch |err| switch (err) {
        error.FileNotFound => return error.FileNotFound,
        else => return err,
    };
    defer capture.deinit(allocator);

    try process.ensureSuccess(capture.term);

    const line = process.firstNonEmptyLine(capture.stdout) orelse return errors.AppError.ExternalCommandFailed;
    return allocator.dupe(u8, line);
}
