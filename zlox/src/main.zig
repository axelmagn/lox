const std = @import("std");

const debug = @import("debug.zig");
const global = @import("global.zig");
const vm = @import("vm.zig");

const Chunk = @import("chunk.zig").Chunk;

pub fn main(init: std.process.Init) !u8 {
    global.init(init);

    vm.init();
    defer vm.deinit();

    const args = try init.minimal.args.toSlice(global.arena());
    switch (args.len) {
        1 => try repl(),
        2 => try run_file(args[1]),
        else => {
            try global.stderr().print("Usage: zlox [path]\n", .{});
            try global.stderr().flush();
            std.process.exit(64);
        },
    }
    try global.flush();
    return 0;
}

fn repl() !void {
    var buf: [1024]u8 = undefined;
    const stdout = global.stdout();
    const stdin = global.stdin();
    while (true) {
        try stdout.print("> ", .{});
        try stdout.flush();

        if (try stdin.takeDelimiter('\n')) |stdin_line| {
            const len = stdin_line.len;
            std.mem.copyForwards(u8, buf[0..len], stdin_line);
            buf[len] = 0;
            const line: [:0]u8 = buf[0..len:0];
            try vm.interpret(line);
        } else {
            try stdout.print("\n", .{});
            try stdout.flush();
            break;
        }
    }
}

fn run_file(path: []const u8) !void {
    const source = try read_file(path);
    vm.interpret(source) catch |err| {
        switch (err) {
            error.compile_error => std.process.exit(65),
            error.runtime_error => std.process.exit(75),
        }
    };
}

fn read_file(path: []const u8) ![:0]u8 {
    const io = global.io();
    const arena = global.arena();
    const buf = std.Io.Dir.cwd().readFileAllocOptions(io, path, arena, .unlimited, .of(u8), 0);
    return buf;
}
