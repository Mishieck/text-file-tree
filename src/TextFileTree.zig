//! A struct for iterating through the paths of a text file tree.
//! It supports ASCII and Unicode file trees.

const std = @import("std");
const Self = @This();

/// A list of strings used for indentations for a text file tree.
pub const IndentationList = []const []const u8;

/// A character used to separate path segments in a shortened file tree path.
/// For, example in `home/username`, the separater `/` is used.
pub const SEPARATOR = '/';

/// A list of strings used for indenting ASCII file trees.
pub const ASCII_INDENTATION_LIST = &[_][]const u8{ "    ", "|   ", "|-- " };

/// A list of strings used for indenting Unicode file trees.
pub const UNICODE_INDENTATION_LIST = &[_][]const u8{
    "    ",
    "│   ",
    "├── ",
    "└── ",
};

/// A list of strings used for indenting using spaces.
pub const SPACE_INDENTATION_LIST = &[_][]const u8{"    "};

/// A list of strings used for indenting using tabs.
pub const TAB_INDENTATION_LIST = &[_][]const u8{"\t"};

/// A list of strings used for indenting using spaces or tabs.
pub const WHITESPACE_INDENTATION_LIST = &[_][]const u8{ "    ", "\t" };

allocator: std.mem.Allocator,

/// The text file tree.
tree: []const u8,
indentation_list: IndentationList,

pub fn init(
    allocator: std.mem.Allocator,
    indentation_list: IndentationList,
    tree: []const u8,
) Self {
    return .{
        .allocator = allocator,
        .tree = tree,
        .indentation_list = indentation_list,
    };
}

pub fn iterate(self: Self) Iterator {
    return Iterator.init(self.allocator, self.indentation_list, self.tree);
}

/// An iterator of file paths in the text file tree. It iterates through every
/// path on each line of the file tree. Every path is constructred from the root
/// path segment to the leaf segment.
pub const Iterator = struct {
    allocator: std.mem.Allocator,
    lines: std.mem.SplitIterator(u8, .scalar),
    stack: std.ArrayList([]const u8),
    path_buf: std.ArrayList([]const u8),
    indentation_list: IndentationList,

    /// Creates the `TextFileTree.Iterator` struct. You must call `deinit` when
    /// you are done using it.
    pub fn init(
        allocator: std.mem.Allocator,
        indentation_list: IndentationList,
        input: []const u8,
    ) Iterator {
        return .{
            .allocator = allocator,
            .lines = std.mem.splitScalar(u8, input, '\n'),
            .stack = std.ArrayList([]const u8){},
            .path_buf = std.ArrayList([]const u8){},
            .indentation_list = indentation_list,
        };
    }

    /// Frees the memory used by `TextFileTree.Iterator`.
    pub fn deinit(self: *Iterator) void {
        self.stack.deinit(self.allocator);
        self.path_buf.deinit(self.allocator);
    }

    /// Gets the next path in the iterator. You must free the path from memory
    /// when you are done using it.
    pub fn next(self: *Iterator) !?[]const u8 {
        while (self.lines.next()) |line_raw| {
            const line = std.mem.trimRight(u8, line_raw, "\r"); // In case of \r\n
            if (line.len == 0) continue;

            const dimensions = try self.computeIndentationDimensions(line);
            defer self.allocator.free(dimensions);

            const depth = dimensions[0];
            const length = dimensions[1];
            const name = extractName(line, length);

            if (depth >= self.stack.items.len) {
                try self.stack.append(self.allocator, name);
            } else {
                self.stack.items[depth] = name;
            }

            return try self.buildPath(depth);
        }

        return null;
    }

    /// Computes the depth and indentation length of a line in the tree.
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

    /// Gets the path segment of a line in the tree.
    fn extractName(line: []const u8, indentation_length: usize) []const u8 {
        return line[indentation_length..];
    }

    /// Constructs a full path from the root to the leaf of the current line.
    fn buildPath(self: *Iterator, depth: usize) ![]const u8 {
        self.path_buf.clearRetainingCapacity();

        for (self.stack.items[0 .. depth + 1]) |segment| {
            var sub_segments = std.mem.splitScalar(u8, segment, SEPARATOR);

            while (sub_segments.next()) |sub_segment| {
                try self.path_buf.append(self.allocator, sub_segment);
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

    const space_tree =
        \\home/username
        \\    .config/nvim
        \\    .local/bin
        \\        helix
        \\        nvim
        \\    bin
        \\        vim
        \\        nano
    ;

    const tab_tree =
        "home/username\n" ++
        "\t.config/nvim\n" ++
        "\t.local/bin\n" ++
        "\t\thelix\n" ++
        "\t\tnvim\n" ++
        "\tbin\n" ++
        "\t\tvim\n" ++
        "\t\tnano\n";

    try testTree(allocator, ASCII_INDENTATION_LIST, ascii_tree);
    try testTree(allocator, UNICODE_INDENTATION_LIST, unicode_tree);
    try testTree(allocator, SPACE_INDENTATION_LIST, space_tree);
    try testTree(allocator, TAB_INDENTATION_LIST, tab_tree);
    try testTree(allocator, WHITESPACE_INDENTATION_LIST, space_tree);
    try testTree(allocator, WHITESPACE_INDENTATION_LIST, tab_tree);
}

/// Tests if a given tree will have the expected paths returned by the iterator.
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
