const builtin = @import("builtin");
const std = @import("std");

pub const Size = struct {
    cols: u16,
    rows: u16,
};

pub fn enter(writer: anytype) !void {
    _ = std.fs.File.stdout().getOrEnableAnsiEscapeSupport();
    try writer.interface.writeAll("\x1b[?1049h\x1b[?25l\x1b[2J\x1b[H");
    try writer.interface.flush();
}

pub fn leave(writer: anytype) void {
    writer.interface.writeAll("\x1b[0m\x1b[?25h\x1b[?1049l") catch {};
    writer.interface.flush() catch {};
}

pub fn getSize() Size {
    if (builtin.os.tag == .windows) {
        var info: std.os.windows.CONSOLE_SCREEN_BUFFER_INFO = undefined;
        const stdout_file = std.fs.File.stdout();
        if (std.os.windows.kernel32.GetConsoleScreenBufferInfo(stdout_file.handle, &info) != std.os.windows.FALSE) {
            const cols = info.srWindow.Right - info.srWindow.Left + 1;
            const rows = info.srWindow.Bottom - info.srWindow.Top + 1;
            return .{
                .cols = @intCast(cols),
                .rows = @intCast(rows),
            };
        }

        return .{ .cols = 80, .rows = 25 };
    }

    var winsize: std.posix.winsize = .{
        .row = 0,
        .col = 0,
        .xpixel = 0,
        .ypixel = 0,
    };

    const rc = std.posix.system.ioctl(std.fs.File.stdout().handle, std.posix.T.IOCGWINSZ, @intFromPtr(&winsize));
    if (std.posix.errno(rc) == .SUCCESS and winsize.col > 0 and winsize.row > 0) {
        return .{
            .cols = winsize.col,
            .rows = winsize.row,
        };
    }

    return .{ .cols = 80, .rows = 25 };
}
