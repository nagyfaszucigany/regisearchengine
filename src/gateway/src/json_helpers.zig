const std = @import("std");

pub fn getEnv(allocator: std.mem.Allocator, key: []const u8) ![]const u8 {
    const v = std.posix.getenv(key) orelse return error.MissingEnv;
    return allocator.dupe(u8, std.mem.span(v));
}

pub fn getEnvDefault(allocator: std.mem.Allocator, key: []const u8, default_value: []const u8) ![]const u8 {
    const v = std.posix.getenv(key) orelse return allocator.dupe(u8, default_value);
    return allocator.dupe(u8, std.mem.span(v));
}

pub fn getEnvIntDefault(key: []const u8, default_value: i64) i64 {
    const v = std.posix.getenv(key) orelse return default_value;
    return std.fmt.parseInt(i64, std.mem.span(v), 10) catch default_value;
}

pub fn nowMillis() i64 {
    return @intCast(std.time.milliTimestamp());
}

pub fn jsonStringify(allocator: std.mem.Allocator, value: anytype) ![]u8 {
    var buf = std.ArrayList(u8).init(allocator);
    errdefer buf.deinit();
    try std.json.stringify(value, .{}, buf.writer());
    return buf.toOwnedSlice();
}
