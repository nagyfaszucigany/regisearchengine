const std = @import("std");
const CerebrasClient = @import("cerebras_client.zig").CerebrasClient;
const ModalClient = @import("modal_client.zig").ModalClient;
const DragonflyPool = @import("dragonfly_client.zig").DragonflyPool;
const sha = @import("sha256.zig");
const helpers = @import("json_helpers.zig");

pub const SearchRequest = struct {
    query: []const u8,
    deep_research: ?bool = null,
    disable_reasoning: ?bool = null,
    clear_thinking: ?bool = null,
};

pub const RoutedModel = enum { Summarizer, Reasoning };

pub const Router = struct {
    allocator: std.mem.Allocator,
    cerebras: *CerebrasClient,
    modal: *ModalClient,
    cache: *DragonflyPool,

    pub fn init(allocator: std.mem.Allocator, cerebras: *CerebrasClient, modal: *ModalClient, cache: *DragonflyPool) Router {
        return .{ .allocator = allocator, .cerebras = cerebras, .modal = modal, .cache = cache };
    }

    pub fn isComplex(req: SearchRequest) bool {
        if (req.deep_research orelse false) return true;
        if (req.query.len > 200) return true;
        const q = std.ascii.lowerStringAlloc(std.heap.page_allocator, req.query) catch return false;
        defer std.heap.page_allocator.free(q);
        const keys = [_][]const u8{ "compare", " vs ", "implement", "code", "analyze", "explain deeply" };
        for (keys) |k| if (std.mem.indexOf(u8, q, k) != null) return true;
        return false;
    }

    pub fn cacheKey(self: *Router, req: SearchRequest) ![]u8 {
        return try sha.sha256Hex(self.allocator, req.query);
    }

    pub const RagDoc = struct { id: i64, score: f32, title: []const u8, url: []const u8, text: []const u8 };

    fn parseModalResults(self: *Router, json_bytes: []const u8) ![]RagDoc {
        var tree = try std.json.parseFromSlice(std.json.Value, self.allocator, json_bytes, .{});
        defer tree.deinit();
        const root = tree.value;
        const results_v = root.object.get("results") orelse return error.BadModal;
        const arr = results_v.array.items;
        var out = try self.allocator.alloc(RagDoc, arr.len);
        errdefer {
            for (out) |d| {
                self.allocator.free(d.title);
                self.allocator.free(d.url);
                self.allocator.free(d.text);
            }
            self.allocator.free(out);
        }

        var i: usize = 0;
        while (i < out.len) : (i += 1) {
            const o = arr[i].object;
            const id_v = o.get("id") orelse return error.BadModal;
            const score_v = o.get("score") orelse return error.BadModal;
            const title_v = o.get("title") orelse return error.BadModal;
            const url_v = o.get("url") orelse return error.BadModal;
            const text_v = o.get("text") orelse return error.BadModal;
            out[i] = .{
                .id = @intCast(id_v.integer),
                .score = @floatCast(score_v.float),
                .title = try self.allocator.dupe(u8, title_v.string),
                .url = try self.allocator.dupe(u8, url_v.string),
                .text = try self.allocator.dupe(u8, text_v.string),
            };
        }
        return out;
    }

    fn qwenFilter(self: *Router, query: []const u8, docs: []const RagDoc) ![]i64 {
        var list = std.ArrayList(u8).init(self.allocator);
        defer list.deinit();
        for (docs) |d| {
            const snippet = if (d.text.len > 1200) d.text[0..1200] else d.text;
            try list.writer().print("{d}: {s}\nURL: {s}\nTEXT: {s}\n\n", .{ d.id, d.title, d.url, snippet });
        }
        const prompt = try std.fmt.allocPrint(self.allocator,
            "You are a retrieval filter. Given a user query and candidate documents, output a JSON array of 3 to 5 document IDs (numbers only) that are most relevant. No extra text.\n\nQuery:\n{s}\n\nCandidates:\n{s}\n",
            .{ query, list.items });
        defer self.allocator.free(prompt);

        const msgs = [_]CerebrasClient.ChatMessage{
            .{ .role = "system", .content = "Return only JSON." },
            .{ .role = "user", .content = prompt },
        };

        const resp = try self.cerebras.chatOnce(.{
            .model = "qwen3235ba22binstruct2507",
            .stream = false,
            .temperature = 0.1,
            .max_completion_tokens = 256,
            .messages = &msgs,
        });
        defer self.allocator.free(resp);

        // Parse OpenAI response: choices[0].message.content
        var tree = try std.json.parseFromSlice(std.json.Value, self.allocator, resp, .{});
        defer tree.deinit();
        const content = tree.value.object.get("choices").?.array.items[0].object.get("message").?.object.get("content").?.string;

        // content is JSON array
        var id_tree = try std.json.parseFromSlice(std.json.Value, self.allocator, content, .{});
        defer id_tree.deinit();
        const items = id_tree.value.array.items;
        const n = @min(items.len, 5);
        var ids = try self.allocator.alloc(i64, n);
        for (ids, 0..) |*dst, i| dst.* = @intCast(items[i].integer);
        return ids;
    }

    fn buildRagContext(self: *Router, docs: []const RagDoc, selected_ids: []const i64, max_chars: usize) ![]u8 {
        var map = std.AutoHashMap(i64, RagDoc).init(self.allocator);
        defer map.deinit();
        for (docs) |d| try map.put(d.id, d);

        var out = std.ArrayList(u8).init(self.allocator);
        errdefer out.deinit();

        for (selected_ids) |id| {
            if (map.get(id)) |d| {
                try out.writer().print("### Doc {d}\nTitle: {s}\nURL: {s}\nScore: {d:.4}\n\n{s}\n\n", .{ d.id, d.title, d.url, d.score, d.text });
                if (out.items.len >= max_chars) break;
            }
        }
        if (out.items.len > max_chars) out.shrinkRetainingCapacity(max_chars);
        return out.toOwnedSlice();
    }

    pub fn route(self: *Router, req: SearchRequest, on_token: anytype, on_done: anytype) !void {
        const complex = isComplex(req);
        const ttl: u32 = if (complex) 6 * 3600 else 3600;

        const key_hex = try self.cacheKey(req);
        defer self.allocator.free(key_hex);

        const cache_key = try std.fmt.allocPrint(self.allocator, "cache:query:{s}", .{key_hex});
        defer self.allocator.free(cache_key);

        if (try self.cache.get(cache_key)) |cached| {
            defer self.allocator.free(cached);
            try on_token(cached);
            try on_done();
            return;
        }

        const embed = try self.modal.encode(req.query);
        defer self.allocator.free(embed);
        const search = try self.modal.search(embed, 100, if (complex) 16 else 8);
        defer self.allocator.free(search);
        const docs = try self.parseModalResults(search);
        defer {
            for (docs) |d| {
                self.allocator.free(d.title);
                self.allocator.free(d.url);
                self.allocator.free(d.text);
            }
            self.allocator.free(docs);
        }

        const selected = try self.qwenFilter(req.query, docs);
        defer self.allocator.free(selected);

        const ctx = try self.buildRagContext(docs, selected, 40_000);
        defer self.allocator.free(ctx);

        const model = if (complex) "qwen3235ba22bthinking2507" else "gptoss120b";

        const sys = "You are a concise but precise neural search engine. Use the provided context as grounding. If a claim is not supported by context, say so. Provide links when available.";
        const user_prompt = try std.fmt.allocPrint(self.allocator,
            "User query:\n{s}\n\nContext:\n{s}\n\nAnswer:",
            .{ req.query, ctx });
        defer self.allocator.free(user_prompt);

        const msgs = [_]CerebrasClient.ChatMessage{
            .{ .role = "system", .content = sys },
            .{ .role = "user", .content = user_prompt },
        };

        var full_acc = std.ArrayList(u8).init(self.allocator);
        errdefer full_acc.deinit();

        try self.cerebras.chatStream(.{
            .model = model,
            .stream = true,
            .temperature = if (complex) 0.35 else 0.3,
            .max_completion_tokens = if (complex) 40_000 else 8_000,
            .messages = &msgs,
            .disable_reasoning = req.disable_reasoning,
            .clear_thinking = req.clear_thinking,
        }, struct {
            allocator: std.mem.Allocator,
            acc: *std.ArrayList(u8),
            on_token: @TypeOf(on_token),
            pub fn call(self_: @This(), token: []const u8) !void {
                try self_.acc.appendSlice(token);
                try self_.on_token(token);
            }
        }{ .allocator = self.allocator, .acc = &full_acc, .on_token = on_token }.call);

        const final = try full_acc.toOwnedSlice();
        defer self.allocator.free(final);
        try self.cache.setEx(cache_key, ttl, final);
        try on_done();
    }
};

test "router complexity heuristic" {
    const req1: SearchRequest = .{ .query = "hello" };
    try std.testing.expect(!Router.isComplex(req1));
    const req2: SearchRequest = .{ .query = "please compare x vs y and explain deeply" };
    try std.testing.expect(Router.isComplex(req2));
}
