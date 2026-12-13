const std = @import("std");
const common = @import("common.zig");
const debug = @import("debug.zig");
const scanner = @import("scanner.zig");
const Token = scanner.Token;
const TokenType = scanner.TokenType;
const global = @import("global.zig");
const Chunk = @import("chunk.zig").Chunk;
const OpCode = @import("chunk.zig").OpCode;
const Value = @import("value.zig").Value;

var parser: struct {
    current: Token = undefined,
    previous: Token = undefined,
    had_error: bool = false,
    panic_mode: bool = false,
} = .{};

const Precedence = enum(u8) {
    none = 0,
    assignment, // =
    @"or", // or
    @"and", // and
    equality, // == =!
    comparison, // < > <= >=
    term, // + -
    factor, // * /
    unary, // ! -
    call, // . ()
    primary,
};

const ParseRule = struct {
    prefix: ?*const fn () void = null,
    infix: ?*const fn () void = null,
    precedence: Precedence = .none,
};

// TODO: parse rules
const rules = blk: {
    const tuples = .{
        .{ .left_paren, grouping, null, .none },
        .{ .right_paren, null, null, .none },
        .{ .left_brace, null, null, .none },
        .{ .right_brace, null, null, .none },
        .{ .comma, null, null, .none },
        .{ .dot, null, null, .none },
        .{ .minus, unary, binary, .term },
        .{ .plus, null, binary, .term },
        .{ .semicolon, null, null, .none },
        .{ .slash, null, binary, .factor },
        .{ .star, null, binary, .factor },
        .{ .bang, unary, null, .unary },
        .{ .bang_equal, null, binary, .equality },
        .{ .equal, null, null, .assignment },
        .{ .equal_equal, null, binary, .equality },
        .{ .greater, null, binary, .comparison },
        .{ .greater_equal, null, binary, .comparison },
        .{ .less, null, binary, .comparison },
        .{ .less_equal, null, binary, .comparison },
        .{ .identifier, null, null, .none },
        .{ .string, null, null, .none },
        .{ .number, number, null, .none },
        .{ .@"and", null, null, .none },
        .{ .class, null, null, .none },
        .{ .@"else", null, null, .none },
        .{ .false, literal, null, .none },
        .{ .@"for", null, null, .none },
        .{ .fun, null, null, .none },
        .{ .@"if", null, null, .none },
        .{ .nil, literal, null, .none },
        .{ .@"or", null, null, .none },
        .{ .print, null, null, .none },
        .{ .@"return", null, null, .none },
        .{ .super, null, null, .none },
        .{ .this, null, null, .none },
        .{ .true, literal, null, .none },
        .{ .@"var", null, null, .none },
        .{ .@"while", null, null, .none },
        .{ .@"error", null, null, .none },
        .{ .eof, null, null, .none },
    };

    var out: [tuples.len]ParseRule = @splat(.{});

    for (tuples) |tuple| {
        out[@backingInt(@as(TokenType, tuple[0]))] = ParseRule{
            .prefix = tuple[1],
            .infix = tuple[2],
            .precedence = tuple[3],
        };
    }

    break :blk out;
};

var compiling_chunk: *Chunk = undefined;

pub fn compile(source: [:0]const u8, chunk: *Chunk) !void {
    scanner.init(source);

    compiling_chunk = chunk;

    parser.had_error = false;
    parser.panic_mode = false;

    advance();
    expression(); // PARSE an expression
    consume(.eof, "Expect end of expression.");

    end_compiler();
    if (parser.had_error) {
        return error.compile_err;
    }
}

fn end_compiler() void {
    emit_return();

    if (common.print_code) {
        if (!parser.had_error) {
            debug.disassemble_chunk(current_chunk().*, "code") catch unreachable;
        }
    }
}

fn advance() void {
    parser.previous = parser.current;

    while (true) {
        parser.current = scanner.scan_token();
        if (parser.current.type != .@"error") break;
        error_at_current(parser.current.slice);
    }
}

fn consume(token_type: TokenType, message: []const u8) void {
    if (parser.current.type == token_type) {
        advance();
        return;
    }

    error_at_current(message);
}

fn current_chunk() *Chunk {
    return compiling_chunk;
}

// ----------------------------------------------------------------------
// PARSERS
// ----------------------------------------------------------------------

fn expression() void {
    parse_precedence(.assignment);
}

fn parse_precedence(precedence: Precedence) void {
    advance();
    const prefix_rule = get_rule(parser.previous.type).prefix;
    if (prefix_rule == null) {
        error_("Expect expression.");
        return;
    }
    prefix_rule.?();

    while (@backingInt(precedence) <= @backingInt(get_rule(parser.current.type).precedence)) {
        advance();
        const infix_rule = get_rule(parser.previous.type).infix;
        infix_rule.?();
    }
}

fn get_rule(token_type: TokenType) *const ParseRule {
    return &rules[@backingInt(token_type)];
}

fn number() void {
    std.debug.assert(parser.previous.type == .number);
    const value = std.fmt.parseFloat(f64, parser.previous.slice) catch
        std.debug.panic("could not parse number token: {s}", .{parser.previous.slice});
    emit_constant(.{ .number = value });
}

fn grouping() void {
    expression();
    consume(.right_paren, "Expect ')' after expression.");
}

fn literal() void {
    switch (parser.previous.type) {
        .nil => emit_op(.nil),
        .false => emit_op(.false),
        .true => emit_op(.true),
        else => unreachable,
    }
}

fn unary() void {
    const operator_type = parser.previous.type;

    // compile the operand
    parse_precedence(.unary);

    // emit the operator instruction
    switch (operator_type) {
        .bang => emit_op(.not),
        .minus => emit_op(.negate),
        else => std.debug.panic("unexpected unary operator token: {any}", .{operator_type}),
    }
}

fn binary() void {
    const operator_type = parser.previous.type;
    const rule = get_rule(operator_type);
    const next_prec: Precedence = @fromBackingInt(@intCast(@backingInt(rule.precedence) + 1));
    parse_precedence(next_prec);

    switch (operator_type) {
        .bang_equal => emit_op_op(.equal, .not),
        .equal_equal => emit_op(.equal),
        .greater => emit_op(.greater),
        .greater_equal => emit_op_op(.less, .not),
        .less => emit_op(.less),
        .less_equal => emit_op_op(.greater, .not),
        .plus => emit_op(.add),
        .minus => emit_op(.subtract),
        .star => emit_op(.multiply),
        .slash => emit_op(.divide),
        else => std.debug.panic("unexpected binary operator: {any}", .{operator_type}),
    }
}

// ----------------------------------------------------------------------
// emitters
// ----------------------------------------------------------------------

fn emit_byte(byte: u8) void {
    current_chunk().write_byte(byte, @intCast(parser.previous.line)) catch unreachable;
}

fn emit_op(op: OpCode) void {
    emit_byte(@backingInt(op));
}

fn emit_op_op(op1: OpCode, op2: OpCode) void {
    emit_op(op1);
    emit_op(op2);
}

fn emit_return() void {
    emit_op(.@"return");
}

fn emit_bytes(byte1: u8, byte2: u8) void {
    emit_byte(byte1);
    emit_byte(byte2);
}

fn emit_op_byte(op: OpCode, byte: u8) void {
    emit_op(op);
    emit_byte(byte);
}

fn emit_constant(value: Value) void {
    emit_op_byte(.constant, make_constant(value));
}

/// store a constant in the chunk and return its index
fn make_constant(value: Value) u8 {
    const constant = current_chunk().add_constant(value) catch {
        error_("too many constants in one chunk");
        return 0;
    };
    return constant;
}

// ----------------------------------------------------------------------
// Errors
// ----------------------------------------------------------------------

fn error_at_current(message: []const u8) void {
    error_at(&parser.current, message);
}

fn error_(message: []const u8) void {
    error_at(&parser.previous, message);
}

fn error_at(token: *Token, message: []const u8) void {
    if (parser.panic_mode) return;
    parser.panic_mode = true;
    const stderr = global.stderr();

    stderr.print("[line {d}] Error", .{token.line}) catch unreachable;

    if (token.type == .eof) {
        stderr.print(" at end", .{}) catch unreachable;
    } else if (token.type == .eof) {
        // nothing
    } else {
        stderr.print(" at '{s}'", .{token.slice}) catch unreachable;
    }

    stderr.print(": {s}\n", .{message}) catch unreachable;
    stderr.flush() catch unreachable;
    parser.had_error = true;
}
