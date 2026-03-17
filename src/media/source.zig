pub const Kind = enum(u8) {
    youtube_video = 1,
    local_video = 2,
    local_image = 3,
    web_image = 4,
};

pub fn isVideo(kind: Kind) bool {
    return switch (kind) {
        .youtube_video, .local_video => true,
        else => false,
    };
}

pub fn isImage(kind: Kind) bool {
    return switch (kind) {
        .local_image, .web_image => true,
        else => false,
    };
}
