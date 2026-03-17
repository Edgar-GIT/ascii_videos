const std = @import("std");
const app = @import("app.zig");

pub fn main() !void {
    var gpa_state: std.heap.GeneralPurposeAllocator(.{}) = .{};
    defer {
        _ = gpa_state.deinit();
    }

    const allocator = gpa_state.allocator();

    app.run(allocator) catch |err| {
        var stderr_buffer: [4096]u8 = undefined;
        var stderr_writer = std.fs.File.stderr().writer(&stderr_buffer);
        try stderr_writer.interface.writeAll(errorMessage(err));
        try stderr_writer.interface.writeAll("\n");
        try stderr_writer.interface.flush();
        return err;
    };
}

fn errorMessage(err: anyerror) []const u8 {
    return switch (err) {
        error.InvalidSelection => "Error: invalid source selection.",
        error.EmptyInput => "Error: empty input.",
        error.MissingFfmpeg => "Error: ffmpeg could not be found or installed automatically.",
        error.MissingFfprobe => "Error: ffprobe could not be found or installed automatically.",
        error.MissingYtDlp => "Error: yt-dlp could not be found or installed automatically.",
        error.DependencyBootstrapFailed => "Error: automatic dependency installation failed.",
        error.UnsupportedDependencyBootstrap => "Error: automatic dependency installation is only supported for Windows/Linux x86_64 in this build.",
        else => "Error: unexpected failure.",
    };
}
