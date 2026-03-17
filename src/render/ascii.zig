const std = @import("std");

const gradient = " .'`^\",:;Il!i~+_-?][}{1)(|/tfjrxnuvczXYUJCLQ0OZmwqpdbkhao*#MW&8%B@$";

pub const Dimensions = struct {
    width: u32,
    height: u32,
};

pub const Renderer = struct {
    width: u32,
    height: u32,
    output: []u8,
    glyph_lut: [256]u8,

    pub fn init(allocator: std.mem.Allocator, width: u32, height: u32) !Renderer {
        const cell_count = @as(usize, width) * @as(usize, height);
        const max_output = (cell_count * 24) + (@as(usize, height) * 2) + 32;
        const output = try allocator.alloc(u8, max_output);

        var glyph_lut: [256]u8 = undefined;
        for (&glyph_lut, 0..) |*entry, index| {
            const scaled = (index * (gradient.len - 1)) / 255;
            entry.* = gradient[scaled];
        }

        return .{
            .width = width,
            .height = height,
            .output = output,
            .glyph_lut = glyph_lut,
        };
    }

    pub fn deinit(self: *Renderer, allocator: std.mem.Allocator) void {
        allocator.free(self.output);
    }

    pub fn frameBytes(self: Renderer) usize {
        return @as(usize, self.width) * @as(usize, self.height) * 3;
    }

    pub fn renderFrame(self: *Renderer, writer: anytype, frame: []const u8) !void {
        var index: usize = 0;
        appendSlice(self.output, &index, "\x1b[H");

        var last_color: u32 = 0;
        var has_color = false;
        const width_usize: usize = @intCast(self.width);
        const height_usize: usize = @intCast(self.height);

        var row: usize = 0;
        while (row < height_usize) : (row += 1) {
            var col: usize = 0;
            while (col < width_usize) : (col += 1) {
                const pixel_index = ((row * width_usize) + col) * 3;
                const r = frame[pixel_index];
                const g = frame[pixel_index + 1];
                const b = frame[pixel_index + 2];
                const color_key = (@as(u32, r) << 16) | (@as(u32, g) << 8) | b;

                if (!has_color or color_key != last_color) {
                    appendAnsiColor(self.output, &index, r, g, b);
                    last_color = color_key;
                    has_color = true;
                }

                const luma = ((@as(u16, r) * 54) + (@as(u16, g) * 183) + (@as(u16, b) * 19)) >> 8;
                self.output[index] = self.glyph_lut[luma];
                index += 1;
            }

            appendSlice(self.output, &index, "\x1b[0m");
            has_color = false;
            if (row + 1 < height_usize) {
                self.output[index] = '\n';
                index += 1;
            }
        }

        appendSlice(self.output, &index, "\x1b[0m");

        try writer.interface.writeAll(self.output[0..index]);
        try writer.interface.flush();
    }
};

pub fn fitToTerminal(source_width: u32, source_height: u32, cols: u16, rows: u16) Dimensions {
    const safe_cols = @max(cols, 1);
    const safe_rows = @max(rows, 1);
    const aspect = @as(f64, @floatFromInt(source_width)) / @as(f64, @floatFromInt(source_height));
    const max_width = @as(f64, @floatFromInt(safe_cols));
    const max_height = @as(f64, @floatFromInt(safe_rows));

    var height = max_height;
    var width = std.math.floor(height * aspect * 2.0);

    if (width > max_width) {
        width = max_width;
        height = std.math.floor(width / (aspect * 2.0));
    }

    if (width < 1.0) width = 1.0;
    if (height < 1.0) height = 1.0;

    return .{
        .width = @intFromFloat(width),
        .height = @intFromFloat(height),
    };
}

fn appendSlice(buffer: []u8, index: *usize, value: []const u8) void {
    @memcpy(buffer[index.* .. index.* + value.len], value);
    index.* += value.len;
}

fn appendAnsiColor(buffer: []u8, index: *usize, r: u8, g: u8, b: u8) void {
    appendSlice(buffer, index, "\x1b[38;2;");
    appendU8(buffer, index, r);
    buffer[index.*] = ';';
    index.* += 1;
    appendU8(buffer, index, g);
    buffer[index.*] = ';';
    index.* += 1;
    appendU8(buffer, index, b);
    buffer[index.*] = 'm';
    index.* += 1;
}

fn appendU8(buffer: []u8, index: *usize, value: u8) void {
    if (value >= 100) {
        buffer[index.*] = '0' + @divTrunc(value, 100);
        buffer[index.* + 1] = '0' + @divTrunc(value % 100, 10);
        buffer[index.* + 2] = '0' + (value % 10);
        index.* += 3;
        return;
    }

    if (value >= 10) {
        buffer[index.*] = '0' + @divTrunc(value, 10);
        buffer[index.* + 1] = '0' + (value % 10);
        index.* += 2;
        return;
    }

    buffer[index.*] = '0' + value;
    index.* += 1;
}

test "fitToTerminal keeps positive dimensions" {
    const dims = fitToTerminal(1920, 1080, 80, 24);
    try std.testing.expect(dims.width > 0);
    try std.testing.expect(dims.height > 0);
}
