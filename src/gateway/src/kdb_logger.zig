const std = @import("std");

pub const KdbLogger = struct {
    allocator: std.mem.Allocator,
    host: []const u8,
    port: u16,
    user: []const u8,
    pass: []const u8,
    stream: ?std.net.Stream = null,
    queue: std.fifo.LinearFifo([]u8, .Dynamic),

    pub fn init(allocator: std.mem.Allocator, host: []const u8, port: u16) KdbLogger {
        return .{
            .allocator = allocator,
            .host = host,
            .port = port,
            .user = "",
            .pass = "",
            .queue = std.fifo.LinearFifo([]u8, .Dynamic).init(allocator),
        };
    }

    pub fn initWithAuth(allocator: std.mem.Allocator, host: []const u8, port: u16, user: []const u8, pass: []const u8) KdbLogger {
        return .{
            .allocator = allocator,
            .host = host,
            .port = port,
            .user = user,
            .pass = pass,
            .queue = std.fifo.LinearFifo([]u8, .Dynamic).init(allocator),
        };
    }

    pub fn deinit(self: *KdbLogger) void {
        if (self.stream) |s| s.close();
        while (self.queue.readItem()) |item| self.allocator.free(item);
        self.queue.deinit();
    }

    pub fn enqueueJsonLines(self: *KdbLogger, raw: []const u8) !void {
        const msg = try self.allocator.dupe(u8, raw);
        try self.queue.writeItem(msg);
    }

    fn connect(self: *KdbLogger) !void {
        if (self.stream) |s| {
            s.close();
            self.stream = null;
        }
        const addr = try std.net.Address.resolveIp(self.host, self.port);
        var s = try std.net.tcpConnectToAddress(addr);
        errdefer s.close();

        var auth_buf = std.ArrayList(u8).init(self.allocator);
        defer auth_buf.deinit();

        if (self.user.len != 0 or self.pass.len != 0) {
            try auth_buf.appendSlice(self.user);
            try auth_buf.append(':');
            try auth_buf.appendSlice(self.pass);
        }
        try auth_buf.append(3);
        try auth_buf.append(0);

        try s.writer().writeAll(auth_buf.items);
        try s.writer().flush();

        var cap: [1]u8 = undefined;
        _ = try s.reader().readAll(&cap);
        self.stream = s;
    }

    fn qEscape(self: *KdbLogger, in: []const u8, out: *std.ArrayList(u8)) !void {
        _ = self;
        for (in) |c| {
            switch (c) {
                '\\' => try out.appendSlice("\\\\"),
                '"' => try out.appendSlice("\\\""),
                '\n' => try out.appendSlice("\\n"),
                '\r' => try out.appendSlice("\\r"),
                '\t' => try out.appendSlice("\\t"),
                0 => try out.appendSlice("\\0"),
                else => {
                    if (c < 0x20) {
                        var tmp: [4]u8 = undefined;
                        const n = std.fmt.bufPrint(&tmp, "\\x{X:0>2}", .{c}) catch 0;
                        try out.appendSlice(tmp[0..n]);
                    } else {
                        try out.append(c);
                    }
                },
            }
        }
    }

    fn buildIpcMessage(self: *KdbLogger, msg_type: u8, qexpr: []const u8) ![]u8 {
        _ = self;
        const payload_len: u32 = @intCast(1 + 1 + 4 + qexpr.len);
        const total_len: u32 = 8 + payload_len;

        var out = try self.allocator.alloc(u8, total_len);
        errdefer self.allocator.free(out);

        out[0] = 1;
        out[1] = msg_type;
        out[2] = 0;
        out[3] = 0;
        std.mem.writeInt(u32, out[4..8], total_len, .little);

        var i: usize = 8;
        out[i] = 10;
        i += 1;
        out[i] = 0;
        i += 1;
        std.mem.writeInt(u32, out[i..i + 4], @intCast(qexpr.len), .little);
        i += 4;
        @memcpy(out[i..][0..qexpr.len], qexpr);
        return out;
    }

    pub fn flush(self: *KdbLogger) void {
        if (self.queue.count == 0) return;

        var raw = std.ArrayList(u8).init(self.allocator);
        defer raw.deinit();

        while (self.queue.readItem()) |item| {
            raw.appendSlice(item) catch {
                self.allocator.free(item);
                continue;
            };
            raw.append('\n') catch {};
            self.allocator.free(item);
            if (raw.items.len >= 256 * 1024) break;
        }

        var qexpr = std.ArrayList(u8).init(self.allocator);
        defer qexpr.deinit();

        qexpr.appendSlice(".ingest[\"") catch return;
        self.qEscape(raw.items, &qexpr) catch return;
        qexpr.appendSlice("\"]") catch return;

        if (self.stream == null) {
            self.connect() catch return;
        }
        const s = self.stream orelse return;

        const msg = self.buildIpcMessage(0, qexpr.items) catch return;
        defer self.allocator.free(msg);

        s.writer().writeAll(msg) catch {
            s.close();
            self.stream = null;
            return;
        };
        s.writer().flush() catch {
            s.close();
            self.stream = null;
            return;
        };
    }
};
