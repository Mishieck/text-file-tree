const std = @import("std");
const Self = @This();

const SEPARATOR = '/';
const INDENTATION_LENGTH = 4;
const TRAILING_INDENTATION = "|-- ";

allocator: std.mem.Allocator,
lines: std.mem.SplitIterator(u8, .scalar),
stack: std.ArrayList([]const u8),
path_buf: std.ArrayList([]const u8),

pub fn init(
    allocator: std.mem.Allocator,
    input: []const u8,
) Self {
    return .{
        .allocator = allocator,
        .lines = std.mem.splitScalar(u8, input, '\n'),
        .stack = std.ArrayList([]const u8).init(allocator),
        .path_buf = std.ArrayList([]const u8).init(allocator),
    };
}

pub fn deinit(self: *Self) void {
    self.stack.deinit();
    self.path_buf.deinit();
}

pub fn next(self: *Self) !?[]const u8 {
    while (self.lines.next()) |line_raw| {
        const line = std.mem.trimRight(u8, line_raw, "\r");
        if (line.len == 0) continue;

        const depth = self.computeDepth(line);
        const name = self.extractName(line, depth);

        if (depth >= self.stack.items.len) {
            try self.stack.append(name);
        } else {
            self.stack.items[depth] = name;
        }

        return try self.buildPath(depth);
    }

    return null;
}

fn computeDepth(self: *Self, line: []const u8) usize {
    _ = self;

    const trailing_indentation_index = std.mem.indexOf(
        u8,
        line,
        TRAILING_INDENTATION,
    );

    if (trailing_indentation_index) |index| {
        return (index / INDENTATION_LENGTH) + 1;
    } else {
        return 0;
    }
}

fn extractName(self: *Self, line: []const u8, depth: usize) []const u8 {
    _ = self;
    return line[depth * INDENTATION_LENGTH ..];
}

fn buildPath(self: *Self, depth: usize) ![]const u8 {
    self.path_buf.clearRetainingCapacity();

    for (self.stack.items[0 .. depth + 1]) |segment| {
        var sub_segments = std.mem.splitScalar(u8, segment, SEPARATOR);

        while (sub_segments.next()) |sub_segment| {
            try self.path_buf.append(sub_segment);
        }
    }

    return try std.fs.path.join(self.allocator, self.path_buf.items);
}

test "TextFileTree" {
    const allocator = std.testing.allocator;

    const tree =
        \\home/username
        \\|-- .config/nvim
        \\|-- .local/bin
        \\|   |-- helix
        \\|   |-- nvim
    ;

    var it = Self.init(allocator, tree);
    defer it.deinit();

    const expected_frgments = &[_][]const []const u8{
        &[_][]const u8{ "home", "username" },
        &[_][]const u8{ "home", "username", ".config", "nvim" },
        &[_][]const u8{ "home", "username", ".local", "bin" },
        &[_][]const u8{ "home", "username", ".local", "bin", "helix" },
        &[_][]const u8{ "home", "username", ".local", "bin", "nvim" },
    };

    var i: usize = 0;

    while (try it.next()) |actual_path| {
        const expected_path = try std.fs.path.join(
            allocator,
            expected_frgments[i],
        );

        // std.debug.print("{s} === {s}\n", .{ expected_path, actual_path });
        try std.testing.expectEqualStrings(expected_path, actual_path);
        i += 1;
        allocator.free(expected_path);
        allocator.free(actual_path);
    }
}
