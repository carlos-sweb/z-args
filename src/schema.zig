//! `Schema` tier (Runtime Declarative): brings full Tier 3 typed argument
//! parsing (`boolean`, `string`, `int`, `float`, `enum`, defaults, required,
//! `--no-<flag>` negation, `multiple` repeatable options, ordered typed
//! positionals + `rest` collector, `stop_at_first_positional`, cross-flag
//! `requires`/`conflicts`, and `usageAlloc`) to schemas constructed at runtime
//! — ideal for scripting hosts (such as JS runtimes) and config-driven CLIs.
const std = @import("std");
const Allocator = std.mem.Allocator;

/// Supported runtime value types for flags and positionals.
pub const ValueType = enum {
    boolean,
    string,
    int,
    float,
    @"enum",
};

/// Default value for a flag or positional specification.
pub const DefaultValue = union(enum) {
    boolean: bool,
    string: []const u8,
    int: i64,
    float: f64,
};

/// Specification for a named `-short`/`--long` flag or option.
pub const FlagSpec = struct {
    /// Canonical result key (e.g. `"dryRun"` or `"dry_run"`).
    name: []const u8,
    /// Optional single-byte short name (e.g. `'v'` for `-v`).
    short: ?u8 = null,
    /// Optional explicit `--long` spelling. When `null`, auto-derived in
    /// kebab-case from `name` (`dry_run` / `dryRun` -> `dry-run`).
    long: ?[]const u8 = null,
    value_type: ValueType = .boolean,
    help: []const u8 = "",
    value_name: []const u8 = "VALUE",
    default: ?DefaultValue = null,
    required: bool = false,
    /// When true, repeated occurrences accumulate into a `.list` of values.
    multiple: bool = false,
    /// Allowed string values when `value_type == .@"enum"`.
    choices: []const []const u8 = &.{},
};

/// Specification for a positional argument.
pub const PositionalSpec = struct {
    name: []const u8,
    value_type: ValueType = .string,
    help: []const u8 = "",
    default: ?DefaultValue = null,
    required: bool = false,
    /// Collects all remaining positional tokens (must be the last positional).
    rest: bool = false,
    choices: []const []const u8 = &.{},
};

/// Pair of canonical flag names for `requires` (`a` requires `b`) or `conflicts` (`a` conflicts with `b`).
pub const Rule = struct {
    a: []const u8,
    b: []const u8,
};

/// Complete runtime CLI schema.
pub const Schema = struct {
    banner: []const u8 = "",
    /// When true, the first positional stops flag parsing so all subsequent
    /// tokens remain positionals.
    stop_at_first_positional: bool = false,
    flags: []const FlagSpec = &.{},
    positionals: []const PositionalSpec = &.{},
    requires: []const Rule = &.{},
    conflicts: []const Rule = &.{},
};

/// A coerced value stored inside `Result`.
pub const ParsedValue = union(enum) {
    boolean: bool,
    string: []const u8,
    int: i64,
    float: f64,
    list: []ParsedValue,

    pub fn deinit(self: ParsedValue, allocator: Allocator) void {
        switch (self) {
            .list => |items| {
                for (items) |it| it.deinit(allocator);
                allocator.free(items);
            },
            else => {},
        }
    }
};

/// Structured diagnostics populated on error when non-null.
pub const Diagnostics = struct {
    field: ?[]const u8 = null,
    short: ?u8 = null,
    long: ?[]const u8 = null,
    raw: ?[]const u8 = null,
    related: ?[]const u8 = null,
};

/// Schema validation, argument parsing, rule checking, and allocation errors.
pub const Error = error{
    InvalidSchema,
    UnknownOption,
    MissingValue,
    UnexpectedValue,
    InvalidValue,
    MissingRequiredFlag,
    MissingRequiredPositional,
    TooManyPositionals,
    MissingRequirement,
    ConflictingOptions,
    OutOfMemory,
};

/// Parsed outcome of `Schema.parse` / `Schema.parseSlice`.
/// String slices borrow the input `args` and `schema` storage; release
/// containers and owned lists with `Result.deinit(allocator)`.
pub const Result = struct {
    values: std.StringHashMapUnmanaged(ParsedValue) = .empty,
    positionals: std.StringHashMapUnmanaged(ParsedValue) = .empty,
    raw_positionals: std.ArrayList([]const u8) = .empty,
    rest: std.ArrayList([]const u8) = .empty,
    given: std.StringHashMapUnmanaged(void) = .empty,

    pub fn get(self: *const Result, name: []const u8) ?ParsedValue {
        return self.values.get(name);
    }

    pub fn getPositional(self: *const Result, name: []const u8) ?ParsedValue {
        return self.positionals.get(name);
    }

    pub fn wasGiven(self: *const Result, name: []const u8) bool {
        return self.given.contains(name);
    }

    pub fn deinit(self: *Result, allocator: Allocator) void {
        var vit = self.values.valueIterator();
        while (vit.next()) |v| v.deinit(allocator);
        self.values.deinit(allocator);

        var pit = self.positionals.valueIterator();
        while (pit.next()) |v| v.deinit(allocator);
        self.positionals.deinit(allocator);

        self.raw_positionals.deinit(allocator);
        self.rest.deinit(allocator);
        self.given.deinit(allocator);
    }
};

/// Derive kebab-case long option name from `name` (`dry_run` -> `dry-run`, `dryRun` -> `dry-run`).
pub fn kebabAlloc(allocator: Allocator, name: []const u8) Allocator.Error![]u8 {
    var out: std.ArrayList(u8) = .empty;
    errdefer out.deinit(allocator);
    for (name, 0..) |c, idx| {
        if (c == '_') {
            try out.append(allocator, '-');
        } else if (c >= 'A' and c <= 'Z') {
            if (idx > 0 and name[idx - 1] != '-' and name[idx - 1] != '_') {
                try out.append(allocator, '-');
            }
            try out.append(allocator, c + 32);
        } else {
            try out.append(allocator, c);
        }
    }
    return out.toOwnedSlice(allocator);
}

fn validateSchema(schema: Schema, long_names: []const []const u8, diagnostics: ?*Diagnostics) Error!void {
    // Validate flags: non-empty name, enum choices, default type match, no duplicate short/long.
    for (schema.flags, 0..) |f, i| {
        if (f.name.len == 0) {
            if (diagnostics) |d| d.* = .{ .field = f.name };
            return Error.InvalidSchema;
        }
        if (f.value_type == .@"enum" and f.choices.len == 0) {
            if (diagnostics) |d| d.* = .{ .field = f.name };
            return Error.InvalidSchema;
        }
        if (f.default) |def| {
            const ok = switch (f.value_type) {
                .boolean => def == .boolean,
                .string => def == .string,
                .int => def == .int,
                .float => def == .float or def == .int,
                .@"enum" => def == .string and containsChoice(f.choices, def.string),
            };
            if (!ok) {
                if (diagnostics) |d| d.* = .{ .field = f.name };
                return Error.InvalidSchema;
            }
        }
        for (0..i) |j| {
            const prev = schema.flags[j];
            if (std.mem.eql(u8, prev.name, f.name)) {
                if (diagnostics) |d| d.* = .{ .field = f.name };
                return Error.InvalidSchema;
            }
            if (f.short != null and prev.short == f.short) {
                if (diagnostics) |d| d.* = .{ .field = f.name, .short = f.short };
                return Error.InvalidSchema;
            }
            if (long_names[i].len > 0 and std.mem.eql(u8, long_names[j], long_names[i])) {
                if (diagnostics) |d| d.* = .{ .field = f.name, .long = f.long };
                return Error.InvalidSchema;
            }
        }
    }

    // Validate positionals: no required after optional, rest must be last, enum choices valid.
    var seen_optional = false;
    var seen_rest = false;
    for (schema.positionals, 0..) |pos, i| {
        if (pos.name.len == 0) {
            if (diagnostics) |d| d.* = .{ .field = pos.name };
            return Error.InvalidSchema;
        }
        if (seen_rest) {
            if (diagnostics) |d| d.* = .{ .field = pos.name };
            return Error.InvalidSchema;
        }
        if (pos.value_type == .@"enum" and pos.choices.len == 0) {
            if (diagnostics) |d| d.* = .{ .field = pos.name };
            return Error.InvalidSchema;
        }
        if (pos.default) |def| {
            const ok = switch (pos.value_type) {
                .boolean => def == .boolean,
                .string => def == .string,
                .int => def == .int,
                .float => def == .float or def == .int,
                .@"enum" => def == .string and containsChoice(pos.choices, def.string),
            };
            if (!ok) {
                if (diagnostics) |d| d.* = .{ .field = pos.name };
                return Error.InvalidSchema;
            }
        }
        if (pos.rest) {
            seen_rest = true;
        } else if (!pos.required or pos.default != null) {
            seen_optional = true;
        } else if (seen_optional) {
            if (diagnostics) |d| d.* = .{ .field = pos.name };
            return Error.InvalidSchema;
        }
        for (0..i) |j| {
            if (std.mem.eql(u8, schema.positionals[j].name, pos.name)) {
                if (diagnostics) |d| d.* = .{ .field = pos.name };
                return Error.InvalidSchema;
            }
        }
    }
}

fn containsChoice(choices: []const []const u8, val: []const u8) bool {
    for (choices) |c| {
        if (std.mem.eql(u8, c, val)) return true;
    }
    return false;
}

fn coerceRaw(value_type: ValueType, choices: []const []const u8, raw: []const u8) Error!ParsedValue {
    return switch (value_type) {
        .string => .{ .string = raw },
        .boolean => {
            if (std.mem.eql(u8, raw, "true")) return .{ .boolean = true };
            if (std.mem.eql(u8, raw, "false")) return .{ .boolean = false };
            return Error.InvalidValue;
        },
        .int => .{ .int = std.fmt.parseInt(i64, raw, 10) catch return Error.InvalidValue },
        .float => blk: {
            const f = std.fmt.parseFloat(f64, raw) catch return Error.InvalidValue;
            if (!std.math.isFinite(f)) return Error.InvalidValue;
            break :blk .{ .float = f };
        },
        .@"enum" => if (containsChoice(choices, raw)) .{ .string = raw } else Error.InvalidValue,
    };
}

fn defaultToParsed(value_type: ValueType, def: DefaultValue) ParsedValue {
    return switch (value_type) {
        .boolean => .{ .boolean = def.boolean },
        .string, .@"enum" => .{ .string = def.string },
        .int => .{ .int = def.int },
        .float => switch (def) {
            .float => |f| .{ .float = f },
            .int => |iv| .{ .float = @floatFromInt(iv) },
            else => unreachable,
        },
    };
}

fn buildLongNames(allocator: Allocator, flags: []const FlagSpec) Allocator.Error!struct {
    names: [][]const u8,
    owned: []bool,
} {
    const names = try allocator.alloc([]const u8, flags.len);
    errdefer allocator.free(names);
    const owned = try allocator.alloc(bool, flags.len);
    errdefer allocator.free(owned);
    @memset(owned, false);

    var built: usize = 0;
    errdefer {
        for (0..built) |k| {
            if (owned[k]) allocator.free(names[k]);
        }
    }

    for (flags, 0..) |f, i| {
        if (f.long) |l| {
            names[i] = l;
            owned[i] = false;
        } else {
            names[i] = try kebabAlloc(allocator, f.name);
            owned[i] = true;
        }
        built = i + 1;
    }

    return .{ .names = names, .owned = owned };
}

fn freeLongNames(allocator: Allocator, names: [][]const u8, owned: []bool) void {
    for (names, owned) |nm, is_owned| {
        if (is_owned) allocator.free(nm);
    }
    allocator.free(names);
    allocator.free(owned);
}

/// Parse sentinel-terminated process args against a runtime `Schema`.
pub fn parse(schema: Schema, allocator: Allocator, args: []const [:0]const u8, diagnostics: ?*Diagnostics) Error!Result {
    return parseGeneric([:0]const u8, schema, allocator, args, diagnostics);
}

/// Parse plain byte slices (`[]const []const u8`) against a runtime `Schema`.
pub fn parseSlice(schema: Schema, allocator: Allocator, args: []const []const u8, diagnostics: ?*Diagnostics) Error!Result {
    return parseGeneric([]const u8, schema, allocator, args, diagnostics);
}

fn parseGeneric(comptime ArgSlice: type, schema: Schema, allocator: Allocator, args: []const ArgSlice, diagnostics: ?*Diagnostics) Error!Result {
    const ln = try buildLongNames(allocator, schema.flags);
    defer freeLongNames(allocator, ln.names, ln.owned);

    try validateSchema(schema, ln.names, diagnostics);

    var result: Result = .{};
    errdefer result.deinit(allocator);

    // Per-flag accumulator lists for `multiple: true`.
    const multi_lists = try allocator.alloc(std.ArrayList(ParsedValue), schema.flags.len);
    for (multi_lists) |*ml| ml.* = .empty;
    defer {
        for (multi_lists) |*ml| {
            for (ml.items) |it| it.deinit(allocator);
            ml.deinit(allocator);
        }
        allocator.free(multi_lists);
    }

    var rest_parsed: std.ArrayList(ParsedValue) = .empty;
    defer {
        for (rest_parsed.items) |it| it.deinit(allocator);
        rest_parsed.deinit(allocator);
    }

    var positional_only = false;
    var next_pos: usize = 0;
    var i: usize = 0;
    while (i < args.len) : (i += 1) {
        const tok: []const u8 = args[i];

        if (!positional_only and std.mem.eql(u8, tok, "--")) {
            positional_only = true;
            continue;
        }

        if (positional_only or tok.len < 2 or tok[0] != '-') {
            try result.raw_positionals.append(allocator, tok);
            if (schema.stop_at_first_positional) positional_only = true;

            if (schema.positionals.len == 0) {
                // Schema declares no positionals: keep raw_positionals/rest (Tier-2 friendly)
                // unless caller inspects raw_positionals; wait: in Declarative mode, if
                // positionals is empty, should extra positionals error or go to raw_positionals?
                // Keep raw_positionals/rest populated when positionals.len == 0? No: if caller
                // declared fixed positionals without rest, excess is TooManyPositionals; if
                // caller declared 0 positionals, store in raw_positionals & rest cleanly!
                try result.rest.append(allocator, tok);
                continue;
            }

            if (next_pos >= schema.positionals.len) {
                if (diagnostics) |d| d.* = .{ .raw = tok };
                return Error.TooManyPositionals;
            }
            const pspec = schema.positionals[next_pos];
            if (pspec.rest) {
                const v = coerceRaw(pspec.value_type, pspec.choices, tok) catch |err| {
                    if (diagnostics) |d| d.* = .{ .field = pspec.name, .raw = tok };
                    return err;
                };
                try rest_parsed.append(allocator, v);
                try result.rest.append(allocator, tok);
            } else {
                const v = coerceRaw(pspec.value_type, pspec.choices, tok) catch |err| {
                    if (diagnostics) |d| d.* = .{ .field = pspec.name, .raw = tok };
                    return err;
                };
                try result.positionals.put(allocator, pspec.name, v);
                next_pos += 1;
            }
            continue;
        }

        if (tok[1] == '-') {
            const rest_tok = tok[2..];
            var name = rest_tok;
            var inline_value: ?[]const u8 = null;
            if (std.mem.indexOfScalar(u8, rest_tok, '=')) |eq| {
                name = rest_tok[0..eq];
                inline_value = rest_tok[eq + 1 ..];
            }

            var matched_idx: ?usize = null;
            var negated = false;
            for (schema.flags, 0..) |f, fidx| {
                const long = ln.names[fidx];
                if (long.len > 0 and std.mem.eql(u8, long, name)) {
                    matched_idx = fidx;
                    break;
                }
                if (f.value_type == .boolean and f.default != null and f.default.? == .boolean and f.default.?.boolean == true and
                    long.len > 0 and name.len == long.len + 3 and std.mem.startsWith(u8, name, "no-") and std.mem.eql(u8, name[3..], long))
                {
                    matched_idx = fidx;
                    negated = true;
                    break;
                }
            }

            const fidx = matched_idx orelse {
                if (diagnostics) |d| d.* = .{ .long = name };
                return Error.UnknownOption;
            };
            const f = schema.flags[fidx];

            if (f.value_type == .boolean) {
                if (inline_value != null) {
                    if (diagnostics) |d| d.* = .{ .field = f.name, .short = f.short, .long = name };
                    return Error.UnexpectedValue;
                }
                const bv = ParsedValue{ .boolean = !negated };
                if (f.multiple) {
                    try multi_lists[fidx].append(allocator, bv);
                } else {
                    try putFlagValue(&result, allocator, f.name, bv);
                }
                try result.given.put(allocator, f.name, {});
            } else {
                const raw_val: []const u8 = inline_value orelse blk: {
                    if (i + 1 >= args.len) {
                        if (diagnostics) |d| d.* = .{ .field = f.name, .short = f.short, .long = name };
                        return Error.MissingValue;
                    }
                    i += 1;
                    break :blk args[i];
                };
                const coerced = coerceRaw(f.value_type, f.choices, raw_val) catch |err| {
                    if (diagnostics) |d| d.* = .{ .field = f.name, .short = f.short, .long = name, .raw = raw_val };
                    return err;
                };
                if (f.multiple) {
                    try multi_lists[fidx].append(allocator, coerced);
                } else {
                    try putFlagValue(&result, allocator, f.name, coerced);
                }
                try result.given.put(allocator, f.name, {});
            }
            continue;
        }

        // Atomic short-option bundle (`-abc`, `-vofile`, `-vo file`).
        const bundle = tok[1..];
        var stop_index: ?usize = null;
        var bidx: usize = 0;
        while (bidx < bundle.len) : (bidx += 1) {
            const c = bundle[bidx];
            const fidx = findShortIdx(schema.flags, c) orelse {
                if (diagnostics) |d| d.* = .{ .raw = tok };
                return Error.UnknownOption;
            };
            if (schema.flags[fidx].value_type != .boolean) {
                stop_index = bidx;
                break;
            }
        }

        const flag_count = stop_index orelse bundle.len;
        for (0..flag_count) |k| {
            const fidx = findShortIdx(schema.flags, bundle[k]).?;
            const f = schema.flags[fidx];
            const bv = ParsedValue{ .boolean = true };
            if (f.multiple) {
                try multi_lists[fidx].append(allocator, bv);
            } else {
                try putFlagValue(&result, allocator, f.name, bv);
            }
            try result.given.put(allocator, f.name, {});
        }

        if (stop_index) |si| {
            const c = bundle[si];
            const fidx = findShortIdx(schema.flags, c).?;
            const f = schema.flags[fidx];
            const attached = bundle[si + 1 ..];
            const raw_val: []const u8 = if (attached.len > 0) attached else blk: {
                if (i + 1 >= args.len) {
                    if (diagnostics) |d| d.* = .{ .field = f.name, .short = c, .long = f.long };
                    return Error.MissingValue;
                }
                i += 1;
                break :blk args[i];
            };
            const coerced = coerceRaw(f.value_type, f.choices, raw_val) catch |err| {
                if (diagnostics) |d| d.* = .{ .field = f.name, .short = c, .long = f.long, .raw = raw_val };
                return err;
            };
            if (f.multiple) {
                try multi_lists[fidx].append(allocator, coerced);
            } else {
                try putFlagValue(&result, allocator, f.name, coerced);
            }
            try result.given.put(allocator, f.name, {});
        }
    }

    // Finalize `multiple: true` flags, defaults, and required flags.
    for (schema.flags, 0..) |f, fidx| {
        if (f.multiple) {
            if (multi_lists[fidx].items.len == 0 and f.required) {
                if (diagnostics) |d| d.* = .{ .field = f.name, .short = f.short, .long = f.long };
                return Error.MissingRequiredFlag;
            }
            const owned_slice = try multi_lists[fidx].toOwnedSlice(allocator);
            errdefer {
                for (owned_slice) |it| it.deinit(allocator);
                allocator.free(owned_slice);
            }
            try result.values.put(allocator, f.name, .{ .list = owned_slice });
            continue;
        }
        if (!result.given.contains(f.name)) {
            if (f.default) |def| {
                try result.values.put(allocator, f.name, defaultToParsed(f.value_type, def));
            } else if (f.required) {
                if (diagnostics) |d| d.* = .{ .field = f.name, .short = f.short, .long = f.long };
                return Error.MissingRequiredFlag;
            } else if (f.value_type == .boolean) {
                try result.values.put(allocator, f.name, .{ .boolean = false });
            }
        }
    }

    // Finalize positionals (rest collector, defaults, required check).
    for (schema.positionals) |pspec| {
        if (pspec.rest) {
            if (rest_parsed.items.len == 0 and pspec.required) {
                if (diagnostics) |d| d.* = .{ .field = pspec.name };
                return Error.MissingRequiredPositional;
            }
            const owned_slice = try rest_parsed.toOwnedSlice(allocator);
            errdefer {
                for (owned_slice) |it| it.deinit(allocator);
                allocator.free(owned_slice);
            }
            try result.positionals.put(allocator, pspec.name, .{ .list = owned_slice });
            continue;
        }
        if (!result.positionals.contains(pspec.name)) {
            if (pspec.default) |def| {
                try result.positionals.put(allocator, pspec.name, defaultToParsed(pspec.value_type, def));
            } else if (pspec.required) {
                if (diagnostics) |d| d.* = .{ .field = pspec.name };
                return Error.MissingRequiredPositional;
            }
        }
    }

    // Cross-flag rules (`requires` and `conflicts`).
    for (schema.requires) |req| {
        if (result.given.contains(req.a) and !result.given.contains(req.b)) {
            if (diagnostics) |d| d.* = .{ .field = req.a, .related = req.b };
            return Error.MissingRequirement;
        }
    }
    for (schema.conflicts) |c| {
        if (result.given.contains(c.a) and result.given.contains(c.b)) {
            if (diagnostics) |d| d.* = .{ .field = c.a, .related = c.b };
            return Error.ConflictingOptions;
        }
    }

    return result;
}

fn putFlagValue(result: *Result, allocator: Allocator, name: []const u8, val: ParsedValue) Allocator.Error!void {
    const gop = try result.values.getOrPut(allocator, name);
    if (gop.found_existing) gop.value_ptr.deinit(allocator);
    gop.value_ptr.* = val;
}

fn findShortIdx(flags: []const FlagSpec, c: u8) ?usize {
    for (flags, 0..) |f, idx| {
        if (f.short == c) return idx;
    }
    return null;
}

/// Generate aligned usage/help text from a runtime `Schema`.
/// Caller frees the returned slice with `allocator`.
pub fn usageAlloc(schema: Schema, allocator: Allocator) Allocator.Error![]u8 {
    const ln = try buildLongNames(allocator, schema.flags);
    defer freeLongNames(allocator, ln.names, ln.owned);

    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);

    if (schema.banner.len > 0) {
        try buf.print(allocator, "{s}\n", .{schema.banner});
    }

    for (schema.flags, 0..) |f, fidx| {
        var label: std.ArrayList(u8) = .empty;
        defer label.deinit(allocator);
        const long = ln.names[fidx];

        if (f.short) |s| {
            try label.print(allocator, "-{c}", .{s});
            if (long.len > 0) try label.appendSlice(allocator, ", ");
        }
        if (long.len > 0) {
            try label.print(allocator, "--{s}", .{long});
        }
        if (f.value_type != .boolean) {
            try label.print(allocator, " <{s}>", .{f.value_name});
        }

        var suffix: std.ArrayList(u8) = .empty;
        defer suffix.deinit(allocator);
        if (f.required and f.default == null) {
            try suffix.appendSlice(allocator, " (required)");
        }
        if (f.value_type == .@"enum" and f.choices.len > 0) {
            try suffix.appendSlice(allocator, " [");
            for (f.choices, 0..) |ch, ci| {
                if (ci != 0) try suffix.append(allocator, '|');
                try suffix.appendSlice(allocator, ch);
            }
            try suffix.append(allocator, ']');
        }
        try buf.print(allocator, "    {s:<28} {s}{s}\n", .{ label.items, f.help, suffix.items });
    }

    for (schema.positionals) |pos| {
        var label: std.ArrayList(u8) = .empty;
        defer label.deinit(allocator);
        if (pos.rest) {
            try label.print(allocator, "[{s}...]", .{pos.name});
        } else if (pos.required and pos.default == null) {
            try label.print(allocator, "<{s}>", .{pos.name});
        } else {
            try label.print(allocator, "[{s}]", .{pos.name});
        }
        var suffix: std.ArrayList(u8) = .empty;
        defer suffix.deinit(allocator);
        if (pos.required and pos.default == null) {
            try suffix.appendSlice(allocator, " (required)");
        }
        try buf.print(allocator, "    {s:<28} {s}{s}\n", .{ label.items, pos.help, suffix.items });
    }

    return buf.toOwnedSlice(allocator);
}
