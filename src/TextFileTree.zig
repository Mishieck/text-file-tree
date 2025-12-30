const std = @import("std");
const Self = @This();

pub const IndentationList = []const []const u8;

pub const SEPARATOR = '/';
pub const ASCII_INDENTATION_LIST = &[_][]const u8{ "    ", "|   ", "|-- " };

pub const UNICODE_INDENTATION_LIST = &[_][]const u8{
    "    ",
    "│   ",
    "├── ",
    "└── ",
};

allocator: std.mem.Allocator,
tree: []const u8,
indentation_list: IndentationList,

pub fn init(
    allocator: std.mem.Allocator,
    indentation_list: IndentationList,
    input: []const u8,
) Self {
    return .{
        .allocator = allocator,
        .tree = input,
        .indentation_list = indentation_list,
    };
}

pub fn iterate(self: Self) Iterator {
    return Iterator.init(self.allocator, self.indentation_list, self.tree);
}

pub const Iterator = struct {
    allocator: std.mem.Allocator,
    lines: std.mem.SplitIterator(u8, .scalar),
    stack: std.ArrayList([]const u8),
    path_buf: std.ArrayList([]const u8),
    indentation_list: IndentationList,

    pub fn init(
        allocator: std.mem.Allocator,
        indentation_list: IndentationList,
        input: []const u8,
    ) Iterator {
        return .{
            .allocator = allocator,
            .lines = std.mem.splitScalar(u8, input, '\n'),
            .stack = std.ArrayList([]const u8).init(allocator),
            .path_buf = std.ArrayList([]const u8).init(allocator),
            .indentation_list = indentation_list,
        };
    }

    pub fn deinit(self: *Iterator) void {
        self.stack.deinit();
        self.path_buf.deinit();
    }

    pub fn next(self: *Iterator) !?[]const u8 {
        while (self.lines.next()) |line_raw| {
            const line = std.mem.trimRight(u8, line_raw, "\r"); // In case of \n\r
            if (line.len == 0) continue;

            const dimensions = try self.computeIndentationDimensions(line);
            defer self.allocator.free(dimensions);

            const depth = dimensions[0];
            const length = dimensions[1];
            const name = extractName(line, length);

            if (depth >= self.stack.items.len) {
                try self.stack.append(name);
            } else {
                self.stack.items[depth] = name;
            }

            return try self.buildPath(depth);
        }

        return null;
    }

    fn computeIndentationDimensions(self: Iterator, line: []const u8) ![]usize {
        var depth: usize = 0;
        var length: usize = 0;
        var found = true;

        while (found) {
            found = false;

            for (self.indentation_list) |indentation| {
                const indent_len = indentation.len;
                const last_index = length + indent_len;
                if (last_index > line.len) continue;

                if (std.mem.eql(u8, indentation, line[length..last_index])) {
                    depth += 1;
                    length = last_index;
                    found = true;
                }
            }
        }

        return try self.allocator.dupe(usize, &[_]usize{ depth, length });
    }

    fn extractName(line: []const u8, indentation_length: usize) []const u8 {
        return line[indentation_length..];
    }

    fn buildPath(self: *Iterator, depth: usize) ![]const u8 {
        self.path_buf.clearRetainingCapacity();

        for (self.stack.items[0 .. depth + 1]) |segment| {
            var sub_segments = std.mem.splitScalar(u8, segment, SEPARATOR);

            while (sub_segments.next()) |sub_segment| {
                try self.path_buf.append(sub_segment);
            }
        }

        return try std.fs.path.join(self.allocator, self.path_buf.items);
    }
};

test "TextFileTree" {
    const allocator = std.testing.allocator;

    const ascii_tree =
        \\home/username
        \\|-- .config/nvim
        \\|-- .local/bin
        \\|   |-- helix
        \\|   |-- nvim
        \\|-- bin
        \\    |-- vim
        \\    |-- nano
    ;

    const unicode_tree =
        \\home/username
        \\├── .config/nvim
        \\├── .local/bin
        \\│   ├── helix
        \\│   └── nvim
        \\└── bin
        \\    ├── vim
        \\    └── nano
    ;

    try testTree(allocator, ASCII_INDENTATION_LIST, ascii_tree);
    try testTree(allocator, UNICODE_INDENTATION_LIST, unicode_tree);
}

fn testTree(
    allocator: std.mem.Allocator,
    indentation_list: IndentationList,
    tree: []const u8,
) !void {
    const paths = Self.init(allocator, indentation_list, tree);

    var iterator = paths.iterate();
    defer iterator.deinit();

    const expected_frgments = &[_][]const []const u8{
        &[_][]const u8{ "home", "username" },
        &[_][]const u8{ "home", "username", ".config", "nvim" },
        &[_][]const u8{ "home", "username", ".local", "bin" },
        &[_][]const u8{ "home", "username", ".local", "bin", "helix" },
        &[_][]const u8{ "home", "username", ".local", "bin", "nvim" },
        &[_][]const u8{ "home", "username", "bin" },
        &[_][]const u8{ "home", "username", "bin", "vim" },
        &[_][]const u8{ "home", "username", "bin", "nano" },
    };

    var i: usize = 0;

    while (try iterator.next()) |actual_path| {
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
