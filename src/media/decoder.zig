const std = @import("std");
const errors = @import("../errors.zig");
const process = @import("../util/process.zig");

pub const Decoder = struct {
    child: std.process.Child,
    argv: []const []const u8,
    filter: []u8,
    finished: bool = false,

    pub fn initVideo(
        allocator: std.mem.Allocator,
        ffmpeg_path: []const u8,
        input: []const u8,
        width: u32,
        height: u32,
    ) !Decoder {
        return init(allocator, ffmpeg_path, input, width, height, true);
    }

    pub fn initImage(
        allocator: std.mem.Allocator,
        ffmpeg_path: []const u8,
        input: []const u8,
        width: u32,
        height: u32,
    ) !Decoder {
        return init(allocator, ffmpeg_path, input, width, height, false);
    }

    pub fn readFrame(self: *Decoder, frame: []u8) !bool {
        const stdout_file = self.child.stdout orelse return false;
        const count = try stdout_file.readAll(frame);
        if (count == 0) return false;
        if (count != frame.len) return errors.AppError.PlaybackFailed;
        return true;
    }

    pub fn finish(self: *Decoder) !void {
        if (self.finished) return;
        self.finished = true;
        const term = try self.child.wait();
        try process.ensureSuccess(term);
    }

    pub fn deinit(self: *Decoder, allocator: std.mem.Allocator) void {
        if (!self.finished) {
            _ = self.child.kill() catch {};
        }
        allocator.free(self.argv);
        allocator.free(self.filter);
    }

    fn init(
        allocator: std.mem.Allocator,
        ffmpeg_path: []const u8,
        input: []const u8,
        width: u32,
        height: u32,
        is_video: bool,
    ) !Decoder {
        const filter = try std.fmt.allocPrint(allocator, "scale={d}:{d}:flags=lanczos", .{ width, height });
        errdefer allocator.free(filter);

        var argv_list: std.ArrayList([]const u8) = .empty;
        defer argv_list.deinit(allocator);

        try argv_list.append(allocator, ffmpeg_path);
        try argv_list.append(allocator, "-hide_banner");
        try argv_list.append(allocator, "-loglevel");
        try argv_list.append(allocator, "error");
        try argv_list.append(allocator, "-nostdin");
        try argv_list.append(allocator, "-threads");
        try argv_list.append(allocator, "0");
        try argv_list.append(allocator, "-i");
        try argv_list.append(allocator, input);
        try argv_list.append(allocator, "-an");
        try argv_list.append(allocator, "-sn");
        try argv_list.append(allocator, "-vf");
        try argv_list.append(allocator, filter);

        if (!is_video) {
            try argv_list.append(allocator, "-frames:v");
            try argv_list.append(allocator, "1");
        }

        try argv_list.append(allocator, "-pix_fmt");
        try argv_list.append(allocator, "rgb24");
        try argv_list.append(allocator, "-f");
        try argv_list.append(allocator, "rawvideo");
        try argv_list.append(allocator, "-");

        const argv = try argv_list.toOwnedSlice(allocator);
        errdefer allocator.free(argv);

        var child = std.process.Child.init(argv, allocator);
        child.stdin_behavior = .Ignore;
        child.stdout_behavior = .Pipe;
        child.stderr_behavior = .Ignore;
        child.expand_arg0 = .expand;

        try child.spawn();

        return .{
            .child = child,
            .argv = argv,
            .filter = filter,
        };
    }
};
