const std = @import("std");
const errors = @import("../errors.zig");

pub const Capture = struct {
    stdout: []u8,
    stderr: []u8,
    term: std.process.Child.Term,

    pub fn deinit(self: *Capture, allocator: std.mem.Allocator) void {
        allocator.free(self.stdout);
        allocator.free(self.stderr);
    }
};

pub fn runCapture(
    allocator: std.mem.Allocator,
    argv: []const []const u8,
    max_output_bytes: usize,
) !Capture {
    const result = try std.process.Child.run(.{
        .allocator = allocator,
        .argv = argv,
        .max_output_bytes = max_output_bytes,
        .expand_arg0 = .expand,
    });

    return .{
        .stdout = result.stdout,
        .stderr = result.stderr,
        .term = result.term,
    };
}

pub fn ensureSuccess(term: std.process.Child.Term) !void {
    switch (term) {
        .Exited => |code| if (code != 0) return errors.AppError.ExternalCommandFailed,
        else => return errors.AppError.ExternalCommandFailed,
    }
}

pub fn firstNonEmptyLine(bytes: []const u8) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, bytes, '\n');
    while (lines.next()) |line| {
        const trimmed = std.mem.trim(u8, line, " \t\r\n");
        if (trimmed.len != 0) return trimmed;
    }
    return null;
}
