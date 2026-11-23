const std = @import("std");
const Router = @import("../../src/gateway/src/router.zig").Router;
const SearchRequest = @import("../../src/gateway/src/router.zig").SearchRequest;

test "complexity rules" {
    try std.testing.expect(!Router.isComplex(.{ .query = "simple query" }));
    try std.testing.expect(Router.isComplex(.{ .query = "compare x vs y" }));
    var longq: [256]u8 = undefined;
    @memset(&longq, 'a');
    try std.testing.expect(Router.isComplex(.{ .query = longq[0..] }));
}
