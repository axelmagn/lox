const std = @import("std");
const global = @import("global.zig");
const debug = @import("debug.zig");
const compiler = @import("compiler.zig");
const Chunk = @import("chunk.zig").Chunk;
const OpCode = @import("chunk.zig").OpCode;
const Value = @import("value.zig").Value;
const values_equal = @import("value.zig").values_equal;
const as_number = @import("value.zig").as_number;
const number_val = @import("value.zig").number_val;
const bool_val = @import("value.zig").bool_val;

const print_value = @import("value.zig").print;

// NOTE: we use a static VM global.
// it is not pub, so it lives here instead of `global.zig`
var vm: VM = undefined;

pub const VM = struct {
    chunk: *Chunk,
    ip: [*]u8,
    stack_top: usize,
    stack: [stack_max]Value,

    const stack_max = 256;
};

pub const InterpretError = error{
    compile_error,
    runtime_error,
};

pub fn init() void {
    reset_stack();
}
pub fn deinit() void {}

pub fn interpret(source: [:0]const u8) InterpretError!void {
    var chunk: Chunk = .init();
    defer chunk.deinit();

    compiler.compile(source, &chunk) catch return error.compile_error;

    vm.chunk = &chunk;
    vm.ip = vm.chunk.code.ptr;

    global.stdout().print("\n== run ==", .{}) catch unreachable;
    global.stdout().flush() catch unreachable;
    run() catch return error.runtime_error;
}

pub fn push(value: Value) void {
    std.debug.assert(vm.stack_top < VM.stack_max);
    vm.stack[vm.stack_top] = value;
    vm.stack_top += 1;
}

pub fn pop() Value {
    std.debug.assert(vm.stack_top > 0);
    vm.stack_top -= 1;
    return vm.stack[vm.stack_top];
}

pub fn peek(distance: usize) Value {
    return vm.stack[vm.stack_top - 1 - distance];
}

fn is_falsey(value: Value) bool {
    return value == .nil or
        (value == .bool and !value.bool) or
        (value == .number and value.number == 0);
}

fn run() !void {
    while (true) {
        if (debug.trace_execution) {
            try global.stdout().print(" ", .{});
            for (0..vm.stack_top) |idx| {
                const slot = &vm.stack[idx];
                try global.stdout().print("[ ", .{});
                try print_value(slot.*);
                try global.stdout().print(" ]", .{});
            }
            try global.stdout().print("\n", .{});
            _ = try debug.disassemble_instruction(
                vm.chunk.*,
                @intCast(vm.ip - vm.chunk.code.ptr),
            );
        }

        switch (read_op()) {
            .constant => {
                const constant = read_constant();
                push(constant);
            },
            .nil => push(.nil),
            .true => push(.{ .bool = true }),
            .false => push(.{ .bool = false }),
            .equal => {
                const b = pop();
                const a = pop();
                push(bool_val(values_equal(a, b)));
            },
            .greater => try binary_op(bool_val, greater),
            .less => try binary_op(bool_val, less),
            .add => try binary_op(number_val, add),
            .subtract => try binary_op(number_val, sub),
            .multiply => try binary_op(number_val, mul),
            .divide => try binary_op(number_val, div),
            .not => push(bool_val(is_falsey(pop()))),
            .negate => {
                if (peek(0) != .number) {
                    runtime_error("Operand must be a number.", .{});
                    return InterpretError.runtime_error;
                }
                const value = pop();
                push(.{ .number = -value.number });
            },
            .@"return" => {
                try print_value(pop());
                try global.stdout().print("\n", .{});
                return;
            },
            _ => return error.bad_instruction,
        }

        try global.stderr().flush();
        try global.stdout().flush();
    }
}

inline fn read_byte() u8 {
    defer vm.ip += 1;
    return vm.ip[0];
}

inline fn read_op() OpCode {
    defer vm.ip += 1;
    return @fromBackingInt(@intCast(vm.ip[0]));
}

inline fn read_constant() Value {
    return vm.chunk.constants.values[read_byte()];
}

inline fn reset_stack() void {
    vm.stack_top = 0;
}

fn runtime_error(comptime format: []const u8, args: anytype) void {
    const stderr = global.stderr();
    stderr.print(format, args) catch unreachable;
    stderr.print("\n", .{}) catch unreachable;

    const instruction = vm.ip - vm.chunk.code.ptr - 1;
    const line = vm.chunk.lines[instruction];
    stderr.print("[line {d}] in script\n", .{line}) catch unreachable;
    stderr.flush() catch unreachable;
}

fn binary_op(value_cons: anytype, op: anytype) !void {
    if (peek(0) != .number or peek(1) != .number) {
        runtime_error("operands must be numbers.", .{});
        return InterpretError.runtime_error;
    }
    const b = as_number(pop());
    const a = as_number(pop());
    push(value_cons(op(a, b)));
}

fn greater(a: anytype, b: anytype) bool {
    return a > b;
}

fn less(a: anytype, b: anytype) bool {
    return a < b;
}

fn add(a: anytype, b: anytype) @TypeOf(a) {
    return a + b;
}

fn sub(a: anytype, b: anytype) @TypeOf(a) {
    return a - b;
}

fn mul(a: anytype, b: anytype) @TypeOf(a) {
    return a * b;
}

fn div(a: anytype, b: anytype) @TypeOf(a) {
    return a / b;
}
