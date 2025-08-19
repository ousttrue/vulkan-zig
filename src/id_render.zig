const std = @import("std");
const mem = std.mem;
const Allocator = mem.Allocator;

pub fn isZigPrimitiveType(name: []const u8) bool {
    if (name.len > 1 and (name[0] == 'u' or name[0] == 'i')) {
        for (name[1..]) |c| {
            switch (c) {
                '0'...'9' => {},
                else => break,
            }
        } else return true;
    }

    const primitives = [_][]const u8{
        "void",
        "comptime_float",
        "comptime_int",
        "bool",
        "isize",
        "usize",
        "f16",
        "f32",
        "f64",
        "f128",
        "noreturn",
        "type",
        "anyerror",
        "c_short",
        "c_ushort",
        "c_int",
        "c_uint",
        "c_long",
        "c_ulong",
        "c_longlong",
        "c_ulonglong",
        "c_longdouble",
        // Removed in stage 2 in https://github.com/ziglang/zig/commit/05cf44933d753f7a5a53ab289ea60fd43761de57,
        // but these are still invalid identifiers in stage 1.
        "undefined",
        "true",
        "false",
        "null",
    };

    for (primitives) |reserved| {
        if (mem.eql(u8, reserved, name)) {
            return true;
        }
    }

    return false;
}

pub fn writeIdentifier(writer: std.ArrayList(u8).Writer, id: []const u8) !void {
    // https://github.com/ziglang/zig/issues/2897
    if (isZigPrimitiveType(id)) {
        try writer.print("@\"{}\"", .{std.zig.fmtEscapes(id)});
    } else {
        try writer.print("{}", .{std.zig.fmtId(id)});
    }
}

pub const CaseStyle = enum {
    snake,
    screaming_snake,
    title,
    camel,
};

pub const SegmentIterator = struct {
    text: []const u8,
    offset: usize,

    pub fn init(text: []const u8) SegmentIterator {
        return .{
            .text = text,
            .offset = 0,
        };
    }

    fn nextBoundary(self: SegmentIterator) usize {
        var i = self.offset + 1;

        while (true) {
            if (i == self.text.len or self.text[i] == '_') {
                return i;
            }

            const prev_lower = std.ascii.isLower(self.text[i - 1]);
            const next_lower = std.ascii.isLower(self.text[i]);

            if (prev_lower and !next_lower) {
                return i;
            } else if (i != self.offset + 1 and !prev_lower and next_lower) {
                return i - 1;
            }

            i += 1;
        }
    }

    pub fn next(self: *SegmentIterator) ?[]const u8 {
        while (self.offset < self.text.len and self.text[self.offset] == '_') {
            self.offset += 1;
        }

        if (self.offset == self.text.len) {
            return null;
        }

        const end = self.nextBoundary();
        const word = self.text[self.offset..end];
        self.offset = end;
        return word;
    }

    pub fn rest(self: SegmentIterator) []const u8 {
        if (self.offset >= self.text.len) {
            return &[_]u8{};
        } else {
            return self.text[self.offset..];
        }
    }
};

var _tags: []const []const u8 = undefined;
var _text_cache: std.ArrayList(u8) = undefined;

pub fn init(allocator: Allocator, tags: []const []const u8) void {
    _tags = tags;
    _text_cache = std.ArrayList(u8).init(allocator);
}

pub fn deinit() void {
    _text_cache.deinit();
}

fn renderSnake(screaming: bool, id: []const u8, tag: ?[]const u8) !void {
    var it = SegmentIterator.init(id);
    var first = true;

    while (it.next()) |segment| {
        if (first) {
            first = false;
        } else {
            try _text_cache.append('_');
        }

        for (segment) |c| {
            try _text_cache.append(if (screaming) std.ascii.toUpper(c) else std.ascii.toLower(c));
        }
    }

    if (tag) |name| {
        try _text_cache.append('_');

        for (name) |c| {
            try _text_cache.append(if (screaming) std.ascii.toUpper(c) else std.ascii.toLower(c));
        }
    }
}

fn renderCamel(title: bool, id: []const u8, tag: ?[]const u8) !void {
    var it = SegmentIterator.init(id);
    var lower_first = !title;

    while (it.next()) |segment| {
        var i: usize = 0;
        while (i < segment.len and std.ascii.isDigit(segment[i])) {
            try _text_cache.append(segment[i]);
            i += 1;
        }

        if (i == segment.len) {
            continue;
        }

        if (i == 0 and lower_first) {
            try _text_cache.append(std.ascii.toLower(segment[i]));
        } else {
            try _text_cache.append(std.ascii.toUpper(segment[i]));
        }
        lower_first = false;

        for (segment[i + 1 ..]) |c| {
            try _text_cache.append(std.ascii.toLower(c));
        }
    }

    if (tag) |name| {
        try _text_cache.appendSlice(name);
    }
}

pub fn renderFmt(out: std.ArrayList(u8).Writer, comptime fmt: []const u8, args: anytype) !void {
    _text_cache.items.len = 0;
    try std.fmt.format(_text_cache.writer(), fmt, args);
    try writeIdentifier(out, _text_cache.items);
}

pub fn renderWithCase(out: std.ArrayList(u8).Writer, case_style: CaseStyle, id: []const u8) !void {
    const tag = getAuthorTag(id);
    // The trailing underscore doesn't need to be removed here as its removed by the SegmentIterator.
    const adjusted_id = if (tag) |name| id[0 .. id.len - name.len] else id;

    _text_cache.items.len = 0;

    switch (case_style) {
        .snake => try renderSnake(false, adjusted_id, tag),
        .screaming_snake => try renderSnake(true, adjusted_id, tag),
        .title => try renderCamel(true, adjusted_id, tag),
        .camel => try renderCamel(false, adjusted_id, tag),
    }

    try writeIdentifier(out, _text_cache.items);
}

pub fn getAuthorTag(id: []const u8) ?[]const u8 {
    for (_tags) |tag| {
        if (mem.endsWith(u8, id, tag)) {
            return tag;
        }
    }

    return null;
}

pub fn stripAuthorTag(id: []const u8) []const u8 {
    if (getAuthorTag(id)) |tag| {
        return mem.trimRight(u8, id[0 .. id.len - tag.len], "_");
    }

    return id;
}
