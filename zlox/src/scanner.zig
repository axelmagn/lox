const std = @import("std");

var scanner: Scanner = undefined;

pub const Scanner = struct {
    start: [*]const u8,
    current: [*]const u8,
    line: i32,
};

pub const Token = struct {
    type: TokenType,
    slice: []const u8,
    line: i32,
};

pub const TokenType = enum {
    // single-character tokens
    left_paren,
    right_paren,
    left_brace,
    right_brace,
    comma,
    dot,
    minus,
    plus,
    semicolon,
    slash,
    star,
    // one or two character tokens
    bang,
    bang_equal,
    equal,
    equal_equal,
    greater,
    greater_equal,
    less,
    less_equal,
    // literals
    identifier,
    string,
    number,
    // keywords
    @"and",
    class,
    @"else",
    false,
    @"for",
    fun,
    @"if",
    nil,
    @"or",
    print,
    @"return",
    super,
    this,
    true,
    @"var",
    @"while",
    // other
    @"error",
    eof,
};

pub fn init(source: []const u8) void {
    scanner.start = source.ptr;
    scanner.current = source.ptr;
    scanner.line = 1;
}

pub fn scan_token() Token {
    skip_whitespace();
    std.debug.assert(scanner.current[0] != ' ');
    std.debug.assert(scanner.current[0] != '\t');
    std.debug.assert(scanner.current[0] != '\n');

    scanner.start = scanner.current;

    if (is_at_end()) return make_token(.eof);

    const c = advance();

    if (is_alpha(c)) return identifier();
    if (is_digit(c)) return number();

    return switch (c) {
        '(' => make_token(.left_paren),
        ')' => make_token(.right_paren),
        '{' => make_token(.left_brace),
        '}' => make_token(.right_brace),
        ';' => make_token(.semicolon),
        ',' => make_token(.comma),
        '.' => make_token(.dot),
        '-' => make_token(.minus),
        '+' => make_token(.plus),
        '/' => make_token(.slash),
        '*' => make_token(.star),
        '!' => make_token(if (match('=')) .bang_equal else .bang),
        '=' => make_token(if (match('=')) .equal_equal else .equal),
        '<' => make_token(if (match('=')) .less_equal else .less),
        '>' => make_token(if (match('=')) .greater_equal else .greater),
        '"' => string(),
        else => {
            std.debug.print("unexpected character: 0x{x}\n", .{c});
            return error_token("Unexpected character.");
        },
    };
}

fn is_at_end() bool {
    return scanner.current[0] == 0;
}

fn advance() u8 {
    defer scanner.current += 1;
    return scanner.current[0];
}

fn peek() u8 {
    return scanner.current[0];
}

fn peek_next() u8 {
    if (is_at_end()) return 0;
    return scanner.current[1];
}

fn match(expected: u8) bool {
    if (is_at_end()) return false;
    if (scanner.current[0] != expected) return false;
    scanner.current += 1;
    return true;
}

fn make_token(token_type: TokenType) Token {
    return .{
        .type = token_type,
        .slice = scanner.start[0 .. scanner.current - scanner.start],
        .line = scanner.line,
    };
}

fn error_token(message: []const u8) Token {
    return .{
        .type = .@"error",
        .slice = message,
        .line = scanner.line,
    };
}

fn skip_whitespace() void {
    while (true) {
        const c = peek();
        switch (c) {
            ' ', '\r', '\t' => _ = advance(),
            '/' => {
                if (peek_next() == '/') {
                    while (peek() != '\n' and !is_at_end()) _ = advance();
                }
            },
            '\n' => {
                scanner.line += 1;
                _ = advance();
            },
            else => return,
        }
    }
}

fn check_keyword(start: usize, length: usize, rest: [*]const u8, token_type: TokenType) TokenType {
    if (scanner.current - scanner.start == start + length) {
        if (std.mem.eql(u8, scanner.start[start .. start + length], rest[0..length])) {
            return token_type;
        }
    }
    return .identifier;
}

fn identifier() Token {
    while (is_alpha(peek()) or is_digit(peek())) _ = advance();
    return make_token(identifier_type());
}

fn identifier_type() TokenType {
    return switch (scanner.start[0]) {
        'a' => check_keyword(1, 2, "nd", .@"and"),
        'c' => check_keyword(1, 4, "lass", .class),
        'e' => check_keyword(1, 3, "lse", .@"else"),
        'f' => blk: {
            if (scanner.current - scanner.start > 1) {
                break :blk switch (scanner.start[1]) {
                    'a' => check_keyword(2, 3, "lse", .false),
                    'o' => check_keyword(2, 1, "r", .@"for"),
                    'u' => check_keyword(2, 1, "n", .fun),
                    else => .identifier,
                };
            }
            break :blk .identifier;
        },
        'i' => check_keyword(1, 1, "f", .@"if"),
        'n' => check_keyword(1, 2, "il", .nil),
        'o' => check_keyword(1, 1, "r", .@"or"),
        'p' => check_keyword(1, 4, "rint", .print),
        'r' => check_keyword(1, 5, "eturn", .@"return"),
        's' => check_keyword(1, 4, "uper", .super),
        't' => blk: {
            if (scanner.current - scanner.start > 1) {
                break :blk switch (scanner.start[1]) {
                    'h' => check_keyword(2, 2, "is", .this),
                    'r' => check_keyword(2, 2, "ue", .true),
                    else => .identifier,
                };
            }
            break :blk .identifier;
        },
        'v' => check_keyword(1, 2, "ar", .@"var"),
        'w' => check_keyword(1, 4, "hile", .@"while"),
        else => .identifier,
    };
}

fn number() Token {
    while (is_digit(peek())) _ = advance();

    // look for a fractional part
    if (peek() == '.' and is_digit(peek_next())) {
        // consume to "."
        _ = advance();
        while (is_digit(peek())) _ = advance();
    }

    return make_token(.number);
}

fn string() Token {
    while (peek() != '"' and !is_at_end()) {
        if (peek() == '\n') scanner.line += 1;
        _ = advance();
    }

    if (is_at_end()) return error_token("unterminated string.");

    // the closing quote
    _ = advance();
    return make_token(.string);
}

fn is_alpha(c: u8) bool {
    return (c >= 'a' and c <= 'z') or
        (c >= 'A' and c <= 'Z') or
        (c == '_');
}

fn is_digit(c: u8) bool {
    return c >= '0' and c <= '9';
}
