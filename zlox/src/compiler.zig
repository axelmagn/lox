const scanner = @import("scanner.zig");
const global = @import("global.zig");

pub fn compile(source: [:0]const u8) !void {
    scanner.init(source);
    var line: i32 = -1;

    const stdout = global.stdout();

    while (true) {
        const token = scanner.scan_token();
        if (token.line != line) {
            try stdout.print("{d:4} ", .{token.line});
            line = token.line;
        } else {
            try stdout.print("  | ", .{});
        }
        try stdout.print("{d:2} '{s}'\n", .{token.type, token.slice});

        if (token.type == .eof) break;
    }
}
