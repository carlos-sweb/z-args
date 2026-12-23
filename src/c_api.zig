//! Host-agnostic C-ABI v1 layer for `z-args` (`libzargs.a` / `libzargs.so`).
//!
//! Exposes all 4 runtime tiers (`Simple`, `Builder`, `Schema`, `Commands`) plus
//! metadata and `zargs_kebab`. Maintains 0 module-level `var` and 0 `threadlocal`
//! state, uses `std.heap.smp_allocator` (zero libc dependency for static builds),
//! and uses non-NULL static `const` sentinels for valid empty strings and lists
//! so `NULL + len == 0` unambiguously represents OOM.
const std = @import("std");
const Allocator = std.mem.Allocator;
const zargs = @import("zargs.zig");

const alloc: Allocator = std.heap.smp_allocator;

pub const ZARGS_ABI_VERSION: u32 = 1;

pub const ZARGS_ERR_OK: u32 = 0;
pub const ZARGS_ERR_OUT_OF_MEMORY: u32 = 1;
pub const ZARGS_ERR_INVALID_SCHEMA: u32 = 2;
pub const ZARGS_ERR_UNKNOWN_OPTION: u32 = 3;
pub const ZARGS_ERR_MISSING_VALUE: u32 = 4;
pub const ZARGS_ERR_UNEXPECTED_VALUE: u32 = 5;
pub const ZARGS_ERR_INVALID_VALUE: u32 = 6;
pub const ZARGS_ERR_MISSING_REQUIRED_FLAG: u32 = 7;
pub const ZARGS_ERR_MISSING_REQUIRED_POSITIONAL: u32 = 8;
pub const ZARGS_ERR_TOO_MANY_POSITIONALS: u32 = 9;
pub const ZARGS_ERR_MISSING_REQUIREMENT: u32 = 10;
pub const ZARGS_ERR_CONFLICTING_OPTIONS: u32 = 11;
pub const ZARGS_ERR_INVALID_ARGUMENT: u32 = 12;

pub const ZARGS_OPT_FLAG: u8 = 0;
pub const ZARGS_OPT_VALUE: u8 = 1;

pub const ZARGS_TOK_FLAG: u8 = 0;
pub const ZARGS_TOK_OPTION: u8 = 1;
pub const ZARGS_TOK_POSITIONAL: u8 = 2;
pub const ZARGS_TOK_UNKNOWN_OPTION: u8 = 3;
pub const ZARGS_TOK_MISSING_VALUE: u8 = 4;
pub const ZARGS_TOK_UNEXPECTED_VALUE: u8 = 5;

pub const ZARGS_VAL_BOOLEAN: u8 = 0;
pub const ZARGS_VAL_STRING: u8 = 1;
pub const ZARGS_VAL_INT: u8 = 2;
pub const ZARGS_VAL_FLOAT: u8 = 3;
pub const ZARGS_VAL_ENUM: u8 = 4;
pub const ZARGS_VAL_LIST: u8 = 5;

pub const ZArgsSlice = extern struct {
    ptr: ?[*]const u8,
    len: usize,
};

pub const ZArgsStr = extern struct {
    ptr: ?[*]const u8,
    len: usize,
};

pub const ZArgsDiag = extern struct {
    err_code: u32 = ZARGS_ERR_OK,
    short_opt: u8 = 0,
    long_opt: ZArgsStr = null_str,
    field: ZArgsStr = null_str,
    raw: ZArgsStr = null_str,
    related: ZArgsStr = null_str,
};

pub const ZArgsRule = extern struct {
    a: ZArgsSlice,
    b: ZArgsSlice,
};

pub const ZArgsSimpleSpec = extern struct {
    short_opt: u8,
    long_opt: ZArgsSlice,
    kind: u8,
};

pub const ZArgsSimpleToken = extern struct {
    kind: u8,
    short_opt: u8,
    long_opt: ZArgsStr,
    value: ZArgsStr,
};

pub const ZArgsSimpleResult = extern struct {
    items: ?[*]ZArgsSimpleToken,
    len: usize,
};

pub const ZArgsBuilderSpec = extern struct {
    name: ZArgsSlice,
    kind: u8,
    short_opt: u8,
    long_opt: ZArgsSlice,
    help: ZArgsSlice,
    value_name: ZArgsSlice,
};

pub const ZArgsBuilderConfig = extern struct {
    banner: ZArgsSlice,
    stop_at_positional: bool,
    specs: ?[*]const ZArgsBuilderSpec,
    spec_count: usize,
    requires: ?[*]const ZArgsRule,
    requires_count: usize,
    conflicts: ?[*]const ZArgsRule,
    conflicts_count: usize,
};

pub const ZArgsBuilderEntry = extern struct {
    name: ZArgsStr,
    kind: u8,
    flag_val: bool,
    has_value: bool,
    opt_val: ZArgsStr,
};

pub const ZArgsBuilderResult = extern struct {
    entries: ?[*]ZArgsBuilderEntry,
    entries_len: usize,
    positionals: ?[*]ZArgsStr,
    positionals_len: usize,
    err_code: u32,
    diag: ZArgsDiag,
};

pub const ZArgsDefault = extern struct {
    has_default: bool,
    kind: u8,
    bool_val: bool,
    int_val: i64,
    float_val: f64,
    str_val: ZArgsSlice,
};

pub const ZArgsSchemaFlag = extern struct {
    name: ZArgsSlice,
    value_type: u8,
    short_opt: u8,
    long_opt: ZArgsSlice,
    help: ZArgsSlice,
    value_name: ZArgsSlice,
    required: bool,
    multiple: bool,
    choices: ?[*]const ZArgsSlice,
    choices_len: usize,
    default_val: ZArgsDefault,
};

pub const ZArgsSchemaPositional = extern struct {
    name: ZArgsSlice,
    value_type: u8,
    help: ZArgsSlice,
    required: bool,
    rest: bool,
    choices: ?[*]const ZArgsSlice,
    choices_len: usize,
    default_val: ZArgsDefault,
};

pub const ZArgsSchema = extern struct {
    banner: ZArgsSlice,
    stop_at_positional: bool,
    flags: ?[*]const ZArgsSchemaFlag,
    flags_len: usize,
    positionals: ?[*]const ZArgsSchemaPositional,
    positionals_len: usize,
    requires: ?[*]const ZArgsRule,
    requires_len: usize,
    conflicts: ?[*]const ZArgsRule,
    conflicts_len: usize,
};

pub const ZArgsParsedVal = extern struct {
    kind: u8,
    bool_val: bool,
    int_val: i64,
    float_val: f64,
    str_val: ZArgsStr,
    list_items: ?[*]ZArgsParsedVal,
    list_len: usize,
};

pub const ZArgsNamedVal = extern struct {
    name: ZArgsStr,
    value: ZArgsParsedVal,
};

pub const ZArgsSchemaResult = extern struct {
    values: ?[*]ZArgsNamedVal,
    values_len: usize,
    positionals: ?[*]ZArgsNamedVal,
    positionals_len: usize,
    rest: ?[*]ZArgsStr,
    rest_len: usize,
    raw_positionals: ?[*]ZArgsStr,
    raw_positionals_len: usize,
    err_code: u32,
    diag: ZArgsDiag,
};

pub const ZArgsCommand = extern struct {
    name: ZArgsSlice,
    alias: ZArgsSlice,
    help: ZArgsSlice,
    children: ?[*]const ZArgsCommand,
    children_len: usize,
    user_data: usize,
};

pub const ZArgsCommandResolved = extern struct {
    command_name: ZArgsStr,
    user_data: usize,
    path: ?[*]ZArgsStr,
    path_len: usize,
    remaining: ?[*]ZArgsStr,
    remaining_len: usize,
    err_code: u32,
};

// ============================================================================
// Non-NULL static const sentinels for valid empty strings and lists
// ============================================================================

const null_str: ZArgsStr = .{ .ptr = null, .len = 0 };
const empty_str_sentinel: [1]u8 = .{0};
const empty_str_arr_sentinel: [1]ZArgsStr = .{null_str};
const empty_simple_tok_sentinel: [1]ZArgsSimpleToken = .{.{
    .kind = ZARGS_TOK_FLAG,
    .short_opt = 0,
    .long_opt = null_str,
    .value = null_str,
}};
const empty_builder_entry_sentinel: [1]ZArgsBuilderEntry = .{.{
    .name = null_str,
    .kind = ZARGS_OPT_FLAG,
    .flag_val = false,
    .has_value = false,
    .opt_val = null_str,
}};
const empty_parsed_val_sentinel: [1]ZArgsParsedVal = .{.{
    .kind = ZARGS_VAL_BOOLEAN,
    .bool_val = false,
    .int_val = 0,
    .float_val = 0,
    .str_val = null_str,
    .list_items = null,
    .list_len = 0,
}};
const empty_named_val_sentinel: [1]ZArgsNamedVal = .{.{
    .name = null_str,
    .value = empty_parsed_val_sentinel[0],
}};

inline fn emptyStr() ZArgsStr {
    return .{ .ptr = &empty_str_sentinel, .len = 0 };
}

inline fn reqSlice(ptr: ?[*]const u8, len: usize) []const u8 {
    if (len == 0) return "";
    const p = ptr orelse return "";
    return p[0..len];
}

inline fn reqFromStruct(s: ZArgsSlice) []const u8 {
    return reqSlice(s.ptr, s.len);
}

inline fn optFromStruct(s: ZArgsSlice) ?[]const u8 {
    const p = s.ptr orelse return null;
    if (s.len == 0) return "";
    return p[0..s.len];
}

fn fromOwnedSlice(owned: []u8) ZArgsStr {
    if (owned.len == 0) {
        alloc.free(owned);
        return emptyStr();
    }
    return .{ .ptr = owned.ptr, .len = owned.len };
}

fn dupeZArgsStr(s: []const u8) Allocator.Error!ZArgsStr {
    if (s.len == 0) return emptyStr();
    const copy = try alloc.dupe(u8, s);
    return .{ .ptr = copy.ptr, .len = copy.len };
}

fn dupeOptZArgsStr(opt: ?[]const u8) Allocator.Error!ZArgsStr {
    const s = opt orelse return null_str;
    return dupeZArgsStr(s);
}

fn freeZArgsStr(s: ZArgsStr) void {
    const p = s.ptr orelse return;
    if (s.len == 0 or p == &empty_str_sentinel) return;
    alloc.free(p[0..s.len]);
}

fn freeStrSlice(items: ?[*]ZArgsStr, len: usize) void {
    const p = items orelse return;
    if (p == &empty_str_arr_sentinel) return;
    for (p[0..len]) |it| freeZArgsStr(it);
    if (len > 0) alloc.free(p[0..len]);
}

fn allocStrArray(src: []const []const u8) Allocator.Error!struct { ptr: [*]ZArgsStr, len: usize } {
    if (src.len == 0) return .{ .ptr = @constCast(&empty_str_arr_sentinel), .len = 0 };
    const out = try alloc.alloc(ZArgsStr, src.len);
    var built: usize = 0;
    errdefer {
        for (out[0..built]) |it| freeZArgsStr(it);
        alloc.free(out);
    }
    for (src, 0..) |s, i| {
        out[i] = try dupeZArgsStr(s);
        built = i + 1;
    }
    return .{ .ptr = out.ptr, .len = out.len };
}

fn collectArgv(aa: Allocator, argv: ?[*]const ZArgsSlice, argc: usize) Allocator.Error![]const []const u8 {
    if (argc == 0) return &.{};
    const raw = argv orelse return &.{};
    const out = try aa.alloc([]const u8, argc);
    for (0..argc) |i| {
        out[i] = reqFromStruct(raw[i]);
    }
    return out;
}

fn buildDiag(
    err_code: u32,
    short_opt: ?u8,
    long_opt: ?[]const u8,
    field: ?[]const u8,
    raw: ?[]const u8,
    related: ?[]const u8,
) ZArgsDiag {
    return .{
        .err_code = err_code,
        .short_opt = short_opt orelse 0,
        .long_opt = dupeOptZArgsStr(long_opt) catch null_str,
        .field = dupeOptZArgsStr(field) catch null_str,
        .raw = dupeOptZArgsStr(raw) catch null_str,
        .related = dupeOptZArgsStr(related) catch null_str,
    };
}

// ============================================================================
// Metadata & utility
// ============================================================================

export fn zargs_abi_version() callconv(.c) u32 {
    return ZARGS_ABI_VERSION;
}

export fn zargs_version() callconv(.c) [*:0]const u8 {
    return zargs.version;
}

export fn zargs_str_free(s: ZArgsStr) callconv(.c) void {
    freeZArgsStr(s);
}

export fn zargs_diag_free(diag: ?*ZArgsDiag) callconv(.c) void {
    const d = diag orelse return;
    freeZArgsStr(d.long_opt);
    freeZArgsStr(d.field);
    freeZArgsStr(d.raw);
    freeZArgsStr(d.related);
    d.* = .{};
}

export fn zargs_kebab(s: ?[*]const u8, len: usize) callconv(.c) ZArgsStr {
    const out = zargs.Schema.kebabAlloc(alloc, reqSlice(s, len)) catch return null_str;
    return fromOwnedSlice(out);
}

// ============================================================================
// Tier 1: Simple
// ============================================================================

export fn zargs_simple_parse(
    argv: ?[*]const ZArgsSlice,
    argc: usize,
    specs: ?[*]const ZArgsSimpleSpec,
    spec_count: usize,
) callconv(.c) ZArgsSimpleResult {
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv_slices = collectArgv(aa, argv, argc) catch return .{ .items = null, .len = 0 };
    const zig_specs: []zargs.Simple.OptionSpec = if (spec_count == 0 or specs == null)
        &.{}
    else blk: {
        const raw = specs.?;
        const buf = aa.alloc(zargs.Simple.OptionSpec, spec_count) catch return .{ .items = null, .len = 0 };
        for (0..spec_count) |i| {
            buf[i] = .{
                .short = if (raw[i].short_opt != 0) raw[i].short_opt else null,
                .long = optFromStruct(raw[i].long_opt),
                .kind = if (raw[i].kind == ZARGS_OPT_VALUE) .value else .flag,
            };
        }
        break :blk buf;
    };

    var parser = zargs.Simple.SliceParser.init(argv_slices, zig_specs);
    var tokens: std.ArrayList(ZArgsSimpleToken) = .empty;
    errdefer {
        for (tokens.items) |t| {
            freeZArgsStr(t.long_opt);
            freeZArgsStr(t.value);
        }
        tokens.deinit(alloc);
    }

    while (true) {
        const tok = parser.next();
        if (tok == .end) break;
        const c_tok: ZArgsSimpleToken = switch (tok) {
            .flag => |f| .{
                .kind = ZARGS_TOK_FLAG,
                .short_opt = f.short orelse 0,
                .long_opt = dupeOptZArgsStr(f.long) catch return .{ .items = null, .len = 0 },
                .value = null_str,
            },
            .option => |o| blk: {
                const l = dupeOptZArgsStr(o.long) catch return .{ .items = null, .len = 0 };
                errdefer freeZArgsStr(l);
                const v = dupeZArgsStr(o.value) catch {
                    freeZArgsStr(l);
                    return .{ .items = null, .len = 0 };
                };
                break :blk .{
                    .kind = ZARGS_TOK_OPTION,
                    .short_opt = o.short orelse 0,
                    .long_opt = l,
                    .value = v,
                };
            },
            .positional => |p| .{
                .kind = ZARGS_TOK_POSITIONAL,
                .short_opt = 0,
                .long_opt = null_str,
                .value = dupeZArgsStr(p) catch return .{ .items = null, .len = 0 },
            },
            .unknown_option => |u| .{
                .kind = ZARGS_TOK_UNKNOWN_OPTION,
                .short_opt = u.short orelse 0,
                .long_opt = dupeOptZArgsStr(u.long) catch return .{ .items = null, .len = 0 },
                .value = null_str,
            },
            .missing_value => |m| .{
                .kind = ZARGS_TOK_MISSING_VALUE,
                .short_opt = m.short orelse 0,
                .long_opt = dupeOptZArgsStr(m.long) catch return .{ .items = null, .len = 0 },
                .value = null_str,
            },
            .unexpected_value => |uv| blk: {
                const l = dupeOptZArgsStr(uv.long) catch return .{ .items = null, .len = 0 };
                const v = dupeZArgsStr(uv.value) catch {
                    freeZArgsStr(l);
                    return .{ .items = null, .len = 0 };
                };
                break :blk .{
                    .kind = ZARGS_TOK_UNEXPECTED_VALUE,
                    .short_opt = uv.short orelse 0,
                    .long_opt = l,
                    .value = v,
                };
            },
            .end => unreachable,
        };
        tokens.append(alloc, c_tok) catch {
            freeZArgsStr(c_tok.long_opt);
            freeZArgsStr(c_tok.value);
            for (tokens.items) |t| {
                freeZArgsStr(t.long_opt);
                freeZArgsStr(t.value);
            }
            tokens.deinit(alloc);
            return .{ .items = null, .len = 0 };
        };
    }

    if (tokens.items.len == 0) {
        tokens.deinit(alloc);
        return .{ .items = @constCast(&empty_simple_tok_sentinel), .len = 0 };
    }
    const owned = tokens.toOwnedSlice(alloc) catch {
        for (tokens.items) |t| {
            freeZArgsStr(t.long_opt);
            freeZArgsStr(t.value);
        }
        tokens.deinit(alloc);
        return .{ .items = null, .len = 0 };
    };
    return .{ .items = owned.ptr, .len = owned.len };
}

export fn zargs_simple_result_free(res: ZArgsSimpleResult) callconv(.c) void {
    const p = res.items orelse return;
    if (p == &empty_simple_tok_sentinel) return;
    for (p[0..res.len]) |t| {
        freeZArgsStr(t.long_opt);
        freeZArgsStr(t.value);
    }
    if (res.len > 0) alloc.free(p[0..res.len]);
}

// ============================================================================
// Tier 2: Builder
// ============================================================================

fn buildParserFromC(aa: Allocator, cfg: *const ZArgsBuilderConfig) Allocator.Error!zargs.Builder.Parser {
    var parser = zargs.Builder.Parser.init(aa);
    if (optFromStruct(cfg.banner)) |b| parser.setBanner(b);
    parser.setStopAtPositional(cfg.stop_at_positional);

    if (cfg.specs) |raw_specs| {
        for (raw_specs[0..cfg.spec_count]) |sp| {
            const spec = zargs.Builder.Spec{
                .name = reqFromStruct(sp.name),
                .short = if (sp.short_opt != 0) sp.short_opt else null,
                .long = optFromStruct(sp.long_opt),
                .help = reqFromStruct(sp.help),
                .value_name = optFromStruct(sp.value_name) orelse "VALUE",
            };
            if (sp.kind == ZARGS_OPT_VALUE) {
                try parser.addOption(spec);
            } else {
                try parser.addFlag(spec);
            }
        }
    }

    if (cfg.requires) |reqs| {
        for (reqs[0..cfg.requires_count]) |r| {
            try parser.requires(reqFromStruct(r.a), reqFromStruct(r.b));
        }
    }
    if (cfg.conflicts) |confs| {
        for (confs[0..cfg.conflicts_count]) |c| {
            try parser.conflicts(reqFromStruct(c.a), reqFromStruct(c.b));
        }
    }
    return parser;
}

fn builderErrResult(err_code: u32, diag: ZArgsDiag) ZArgsBuilderResult {
    return .{
        .entries = null,
        .entries_len = 0,
        .positionals = null,
        .positionals_len = 0,
        .err_code = err_code,
        .diag = diag,
    };
}

export fn zargs_builder_parse(
    cfg_opt: ?*const ZArgsBuilderConfig,
    argv: ?[*]const ZArgsSlice,
    argc: usize,
) callconv(.c) ZArgsBuilderResult {
    const cfg = cfg_opt orelse return builderErrResult(ZARGS_ERR_INVALID_ARGUMENT, .{ .err_code = ZARGS_ERR_INVALID_ARGUMENT });
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv_slices = collectArgv(aa, argv, argc) catch return builderErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
    var parser = buildParserFromC(aa, cfg) catch return builderErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });

    var diag: zargs.Builder.Diagnostics = .{};
    var res = parser.parseSlice(aa, argv_slices, &diag) catch |err| {
        const code: u32 = switch (err) {
            error.OutOfMemory => ZARGS_ERR_OUT_OF_MEMORY,
            error.UnknownOption => ZARGS_ERR_UNKNOWN_OPTION,
            error.MissingValue => ZARGS_ERR_MISSING_VALUE,
            error.UnexpectedValue => ZARGS_ERR_UNEXPECTED_VALUE,
            error.MissingRequirement => ZARGS_ERR_MISSING_REQUIREMENT,
            error.ConflictingOptions => ZARGS_ERR_CONFLICTING_OPTIONS,
        };
        return builderErrResult(code, buildDiag(code, diag.short, diag.long, diag.name, diag.raw, diag.related));
    };
    defer res.deinit(aa);

    const n_entries = parser.specs.items.len;
    const entries_ptr: [*]ZArgsBuilderEntry = if (n_entries == 0)
        @constCast(&empty_builder_entry_sentinel)
    else blk: {
        const buf = alloc.alloc(ZArgsBuilderEntry, n_entries) catch return builderErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
        var built: usize = 0;
        errdefer {
            for (buf[0..built]) |e| {
                freeZArgsStr(e.name);
                freeZArgsStr(e.opt_val);
            }
            alloc.free(buf);
        }
        for (parser.specs.items, 0..) |sp, i| {
            const name_z = dupeZArgsStr(sp.name) catch {
                for (buf[0..built]) |e| {
                    freeZArgsStr(e.name);
                    freeZArgsStr(e.opt_val);
                }
                alloc.free(buf);
                return builderErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
            };
            if (sp.kind == .flag) {
                buf[i] = .{
                    .name = name_z,
                    .kind = ZARGS_OPT_FLAG,
                    .flag_val = res.flag(sp.name),
                    .has_value = false,
                    .opt_val = null_str,
                };
            } else if (res.option(sp.name)) |val_s| {
                const val_z = dupeZArgsStr(val_s) catch {
                    freeZArgsStr(name_z);
                    for (buf[0..built]) |e| {
                        freeZArgsStr(e.name);
                        freeZArgsStr(e.opt_val);
                    }
                    alloc.free(buf);
                    return builderErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
                };
                buf[i] = .{
                    .name = name_z,
                    .kind = ZARGS_OPT_VALUE,
                    .flag_val = false,
                    .has_value = true,
                    .opt_val = val_z,
                };
            } else {
                buf[i] = .{
                    .name = name_z,
                    .kind = ZARGS_OPT_VALUE,
                    .flag_val = false,
                    .has_value = false,
                    .opt_val = null_str,
                };
            }
            built = i + 1;
        }
        break :blk buf.ptr;
    };

    const pos_arr = allocStrArray(res.positionals.items) catch {
        if (n_entries > 0) {
            for (entries_ptr[0..n_entries]) |e| {
                freeZArgsStr(e.name);
                freeZArgsStr(e.opt_val);
            }
            alloc.free(entries_ptr[0..n_entries]);
        }
        return builderErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
    };

    return .{
        .entries = entries_ptr,
        .entries_len = n_entries,
        .positionals = pos_arr.ptr,
        .positionals_len = pos_arr.len,
        .err_code = ZARGS_ERR_OK,
        .diag = .{},
    };
}

export fn zargs_builder_result_free(res: ZArgsBuilderResult) callconv(.c) void {
    if (res.entries) |p| {
        if (p != &empty_builder_entry_sentinel) {
            for (p[0..res.entries_len]) |e| {
                freeZArgsStr(e.name);
                freeZArgsStr(e.opt_val);
            }
            if (res.entries_len > 0) alloc.free(p[0..res.entries_len]);
        }
    }
    freeStrSlice(res.positionals, res.positionals_len);
    var d = res.diag;
    zargs_diag_free(&d);
}

export fn zargs_builder_usage(cfg_opt: ?*const ZArgsBuilderConfig) callconv(.c) ZArgsStr {
    const cfg = cfg_opt orelse return null_str;
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const aa = scratch.allocator();

    var parser = buildParserFromC(aa, cfg) catch return null_str;
    const text = parser.usageAlloc(alloc) catch return null_str;
    return fromOwnedSlice(text);
}

// ============================================================================
// Tier 3: Schema
// ============================================================================

fn cValTypeToZig(vt: u8) ?zargs.Schema.ValueType {
    return switch (vt) {
        ZARGS_VAL_BOOLEAN => .boolean,
        ZARGS_VAL_STRING => .string,
        ZARGS_VAL_INT => .int,
        ZARGS_VAL_FLOAT => .float,
        ZARGS_VAL_ENUM => .@"enum",
        else => null,
    };
}

fn cDefaultToZig(d: ZArgsDefault) ?zargs.Schema.DefaultValue {
    if (!d.has_default) return null;
    return switch (d.kind) {
        ZARGS_VAL_BOOLEAN => .{ .boolean = d.bool_val },
        ZARGS_VAL_STRING, ZARGS_VAL_ENUM => .{ .string = reqFromStruct(d.str_val) },
        ZARGS_VAL_INT => .{ .int = d.int_val },
        ZARGS_VAL_FLOAT => .{ .float = d.float_val },
        else => null,
    };
}

fn collectChoices(aa: Allocator, raw_opt: ?[*]const ZArgsSlice, len: usize) Allocator.Error![]const []const u8 {
    if (len == 0 or raw_opt == null) return &.{};
    const raw = raw_opt.?;
    const out = try aa.alloc([]const u8, len);
    for (0..len) |i| out[i] = reqFromStruct(raw[i]);
    return out;
}

fn collectRules(aa: Allocator, raw_opt: ?[*]const ZArgsRule, len: usize) Allocator.Error![]const zargs.Schema.Rule {
    if (len == 0 or raw_opt == null) return &.{};
    const raw = raw_opt.?;
    const out = try aa.alloc(zargs.Schema.Rule, len);
    for (0..len) |i| {
        out[i] = .{ .a = reqFromStruct(raw[i].a), .b = reqFromStruct(raw[i].b) };
    }
    return out;
}

fn buildSchemaFromC(aa: Allocator, c_schema: *const ZArgsSchema) error{ OutOfMemory, InvalidSchema }!zargs.Schema.Schema {
    var s = zargs.Schema.Schema{
        .banner = reqFromStruct(c_schema.banner),
        .stop_at_first_positional = c_schema.stop_at_positional,
    };

    if (c_schema.flags_len > 0) {
        const raw_flags = c_schema.flags orelse return error.InvalidSchema;
        const flist = try aa.alloc(zargs.Schema.FlagSpec, c_schema.flags_len);
        for (0..c_schema.flags_len) |i| {
            const rf = raw_flags[i];
            const vt = cValTypeToZig(rf.value_type) orelse return error.InvalidSchema;
            flist[i] = .{
                .name = reqFromStruct(rf.name),
                .short = if (rf.short_opt != 0) rf.short_opt else null,
                .long = optFromStruct(rf.long_opt),
                .value_type = vt,
                .help = reqFromStruct(rf.help),
                .value_name = optFromStruct(rf.value_name) orelse "VALUE",
                .default = cDefaultToZig(rf.default_val),
                .required = rf.required,
                .multiple = rf.multiple,
                .choices = try collectChoices(aa, rf.choices, rf.choices_len),
            };
        }
        s.flags = flist;
    }

    if (c_schema.positionals_len > 0) {
        const raw_pos = c_schema.positionals orelse return error.InvalidSchema;
        const plist = try aa.alloc(zargs.Schema.PositionalSpec, c_schema.positionals_len);
        for (0..c_schema.positionals_len) |i| {
            const rp = raw_pos[i];
            const vt = cValTypeToZig(rp.value_type) orelse return error.InvalidSchema;
            plist[i] = .{
                .name = reqFromStruct(rp.name),
                .value_type = vt,
                .help = reqFromStruct(rp.help),
                .default = cDefaultToZig(rp.default_val),
                .required = rp.required,
                .rest = rp.rest,
                .choices = try collectChoices(aa, rp.choices, rp.choices_len),
            };
        }
        s.positionals = plist;
    }

    s.requires = try collectRules(aa, c_schema.requires, c_schema.requires_len);
    s.conflicts = try collectRules(aa, c_schema.conflicts, c_schema.conflicts_len);
    return s;
}

fn freeParsedVal(v: ZArgsParsedVal) void {
    freeZArgsStr(v.str_val);
    if (v.list_items) |p| {
        if (p != &empty_parsed_val_sentinel) {
            for (p[0..v.list_len]) |it| freeParsedVal(it);
            if (v.list_len > 0) alloc.free(p[0..v.list_len]);
        }
    }
}

fn convertParsedVal(pv: zargs.Schema.ParsedValue) Allocator.Error!ZArgsParsedVal {
    return switch (pv) {
        .boolean => |b| .{
            .kind = ZARGS_VAL_BOOLEAN,
            .bool_val = b,
            .int_val = 0,
            .float_val = 0,
            .str_val = null_str,
            .list_items = null,
            .list_len = 0,
        },
        .string => |s| .{
            .kind = ZARGS_VAL_STRING,
            .bool_val = false,
            .int_val = 0,
            .float_val = 0,
            .str_val = try dupeZArgsStr(s),
            .list_items = null,
            .list_len = 0,
        },
        .int => |iv| .{
            .kind = ZARGS_VAL_INT,
            .bool_val = false,
            .int_val = iv,
            .float_val = 0,
            .str_val = null_str,
            .list_items = null,
            .list_len = 0,
        },
        .float => |fv| .{
            .kind = ZARGS_VAL_FLOAT,
            .bool_val = false,
            .int_val = 0,
            .float_val = fv,
            .str_val = null_str,
            .list_items = null,
            .list_len = 0,
        },
        .list => |items| blk: {
            if (items.len == 0) {
                break :blk .{
                    .kind = ZARGS_VAL_LIST,
                    .bool_val = false,
                    .int_val = 0,
                    .float_val = 0,
                    .str_val = null_str,
                    .list_items = @constCast(&empty_parsed_val_sentinel),
                    .list_len = 0,
                };
            }
            const buf = try alloc.alloc(ZArgsParsedVal, items.len);
            var built: usize = 0;
            errdefer {
                for (buf[0..built]) |it| freeParsedVal(it);
                alloc.free(buf);
            }
            for (items, 0..) |it, i| {
                buf[i] = try convertParsedVal(it);
                built = i + 1;
            }
            break :blk .{
                .kind = ZARGS_VAL_LIST,
                .bool_val = false,
                .int_val = 0,
                .float_val = 0,
                .str_val = null_str,
                .list_items = buf.ptr,
                .list_len = buf.len,
            };
        },
    };
}

fn freeNamedSlice(items: ?[*]ZArgsNamedVal, len: usize) void {
    const p = items orelse return;
    if (p == &empty_named_val_sentinel) return;
    for (p[0..len]) |nv| {
        freeZArgsStr(nv.name);
        freeParsedVal(nv.value);
    }
    if (len > 0) alloc.free(p[0..len]);
}

fn schemaErrResult(err_code: u32, diag: ZArgsDiag) ZArgsSchemaResult {
    return .{
        .values = null,
        .values_len = 0,
        .positionals = null,
        .positionals_len = 0,
        .rest = null,
        .rest_len = 0,
        .raw_positionals = null,
        .raw_positionals_len = 0,
        .err_code = err_code,
        .diag = diag,
    };
}

export fn zargs_schema_parse(
    c_schema_opt: ?*const ZArgsSchema,
    argv: ?[*]const ZArgsSlice,
    argc: usize,
) callconv(.c) ZArgsSchemaResult {
    const c_schema = c_schema_opt orelse return schemaErrResult(ZARGS_ERR_INVALID_SCHEMA, .{ .err_code = ZARGS_ERR_INVALID_SCHEMA });
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv_slices = collectArgv(aa, argv, argc) catch return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
    const schema = buildSchemaFromC(aa, c_schema) catch |err| switch (err) {
        error.OutOfMemory => return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY }),
        error.InvalidSchema => return schemaErrResult(ZARGS_ERR_INVALID_SCHEMA, .{ .err_code = ZARGS_ERR_INVALID_SCHEMA }),
    };

    var diag: zargs.Schema.Diagnostics = .{};
    var res = zargs.Schema.parseSlice(schema, aa, argv_slices, &diag) catch |err| {
        const code: u32 = switch (err) {
            error.OutOfMemory => ZARGS_ERR_OUT_OF_MEMORY,
            error.InvalidSchema => ZARGS_ERR_INVALID_SCHEMA,
            error.UnknownOption => ZARGS_ERR_UNKNOWN_OPTION,
            error.MissingValue => ZARGS_ERR_MISSING_VALUE,
            error.UnexpectedValue => ZARGS_ERR_UNEXPECTED_VALUE,
            error.InvalidValue => ZARGS_ERR_INVALID_VALUE,
            error.MissingRequiredFlag => ZARGS_ERR_MISSING_REQUIRED_FLAG,
            error.MissingRequiredPositional => ZARGS_ERR_MISSING_REQUIRED_POSITIONAL,
            error.TooManyPositionals => ZARGS_ERR_TOO_MANY_POSITIONALS,
            error.MissingRequirement => ZARGS_ERR_MISSING_REQUIREMENT,
            error.ConflictingOptions => ZARGS_ERR_CONFLICTING_OPTIONS,
        };
        return schemaErrResult(code, buildDiag(code, diag.short, diag.long, diag.field, diag.raw, diag.related));
    };
    defer res.deinit(aa);

    var vals_list: std.ArrayList(ZArgsNamedVal) = .empty;
    errdefer {
        for (vals_list.items) |nv| {
            freeZArgsStr(nv.name);
            freeParsedVal(nv.value);
        }
        vals_list.deinit(alloc);
    }
    for (schema.flags) |f| {
        if (res.get(f.name)) |pv| {
            const name_z = dupeZArgsStr(f.name) catch return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
            const val_z = convertParsedVal(pv) catch {
                freeZArgsStr(name_z);
                return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
            };
            vals_list.append(alloc, .{ .name = name_z, .value = val_z }) catch {
                freeZArgsStr(name_z);
                freeParsedVal(val_z);
                return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
            };
        }
    }

    var pos_list: std.ArrayList(ZArgsNamedVal) = .empty;
    errdefer {
        for (pos_list.items) |nv| {
            freeZArgsStr(nv.name);
            freeParsedVal(nv.value);
        }
        pos_list.deinit(alloc);
    }
    for (schema.positionals) |ps| {
        if (res.getPositional(ps.name)) |pv| {
            const name_z = dupeZArgsStr(ps.name) catch return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
            const val_z = convertParsedVal(pv) catch {
                freeZArgsStr(name_z);
                return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
            };
            pos_list.append(alloc, .{ .name = name_z, .value = val_z }) catch {
                freeZArgsStr(name_z);
                freeParsedVal(val_z);
                return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
            };
        }
    }

    const rest_arr = allocStrArray(res.rest.items) catch return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
    errdefer freeStrSlice(rest_arr.ptr, rest_arr.len);

    const raw_arr = allocStrArray(res.raw_positionals.items) catch return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
    errdefer freeStrSlice(raw_arr.ptr, raw_arr.len);

    const vals_owned: struct { ptr: [*]ZArgsNamedVal, len: usize } = if (vals_list.items.len == 0) blk: {
        vals_list.deinit(alloc);
        break :blk .{ .ptr = @constCast(&empty_named_val_sentinel), .len = 0 };
    } else blk: {
        const s = vals_list.toOwnedSlice(alloc) catch return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
        break :blk .{ .ptr = s.ptr, .len = s.len };
    };
    errdefer freeNamedSlice(vals_owned.ptr, vals_owned.len);

    const pos_owned: struct { ptr: [*]ZArgsNamedVal, len: usize } = if (pos_list.items.len == 0) blk: {
        pos_list.deinit(alloc);
        break :blk .{ .ptr = @constCast(&empty_named_val_sentinel), .len = 0 };
    } else blk: {
        const s = pos_list.toOwnedSlice(alloc) catch return schemaErrResult(ZARGS_ERR_OUT_OF_MEMORY, .{ .err_code = ZARGS_ERR_OUT_OF_MEMORY });
        break :blk .{ .ptr = s.ptr, .len = s.len };
    };

    return .{
        .values = vals_owned.ptr,
        .values_len = vals_owned.len,
        .positionals = pos_owned.ptr,
        .positionals_len = pos_owned.len,
        .rest = rest_arr.ptr,
        .rest_len = rest_arr.len,
        .raw_positionals = raw_arr.ptr,
        .raw_positionals_len = raw_arr.len,
        .err_code = ZARGS_ERR_OK,
        .diag = .{},
    };
}

export fn zargs_schema_result_free(res: ZArgsSchemaResult) callconv(.c) void {
    freeNamedSlice(res.values, res.values_len);
    freeNamedSlice(res.positionals, res.positionals_len);
    freeStrSlice(res.rest, res.rest_len);
    freeStrSlice(res.raw_positionals, res.raw_positionals_len);
    var d = res.diag;
    zargs_diag_free(&d);
}

export fn zargs_schema_usage(c_schema_opt: ?*const ZArgsSchema) callconv(.c) ZArgsStr {
    const c_schema = c_schema_opt orelse return null_str;
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const schema = buildSchemaFromC(aa, c_schema) catch return null_str;
    const text = zargs.Schema.usageAlloc(schema, alloc) catch return null_str;
    return fromOwnedSlice(text);
}

// ============================================================================
// Tier 4: Commands
// ============================================================================

fn buildCommandFromC(aa: Allocator, c_cmd: *const ZArgsCommand, depth: u32) error{ OutOfMemory, InvalidArgument }!zargs.Commands.Command {
    if (depth > 64) return error.InvalidArgument;
    var children: []const zargs.Commands.Command = &.{};
    if (c_cmd.children_len > 0) {
        const raw = c_cmd.children orelse return error.InvalidArgument;
        const buf = try aa.alloc(zargs.Commands.Command, c_cmd.children_len);
        for (0..c_cmd.children_len) |i| {
            buf[i] = try buildCommandFromC(aa, &raw[i], depth + 1);
        }
        children = buf;
    }
    return .{
        .name = reqFromStruct(c_cmd.name),
        .alias = optFromStruct(c_cmd.alias),
        .help = reqFromStruct(c_cmd.help),
        .children = children,
        .user_data = c_cmd.user_data,
    };
}

fn cmdErrResult(code: u32) ZArgsCommandResolved {
    return .{
        .command_name = null_str,
        .user_data = 0,
        .path = null,
        .path_len = 0,
        .remaining = null,
        .remaining_len = 0,
        .err_code = code,
    };
}

export fn zargs_commands_resolve(
    root_opt: ?*const ZArgsCommand,
    argv: ?[*]const ZArgsSlice,
    argc: usize,
) callconv(.c) ZArgsCommandResolved {
    const c_root = root_opt orelse return cmdErrResult(ZARGS_ERR_INVALID_ARGUMENT);
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv_slices = collectArgv(aa, argv, argc) catch return cmdErrResult(ZARGS_ERR_OUT_OF_MEMORY);
    const root_cmd = buildCommandFromC(aa, c_root, 0) catch |err| switch (err) {
        error.OutOfMemory => return cmdErrResult(ZARGS_ERR_OUT_OF_MEMORY),
        error.InvalidArgument => return cmdErrResult(ZARGS_ERR_INVALID_ARGUMENT),
    };

    const resolved = zargs.Commands.resolveSliceWithPath(&root_cmd, aa, argv_slices) catch return cmdErrResult(ZARGS_ERR_OUT_OF_MEMORY);

    const cmd_name = dupeZArgsStr(resolved.command.name) catch return cmdErrResult(ZARGS_ERR_OUT_OF_MEMORY);
    errdefer freeZArgsStr(cmd_name);

    const path_arr = allocStrArray(resolved.path) catch return cmdErrResult(ZARGS_ERR_OUT_OF_MEMORY);
    errdefer freeStrSlice(path_arr.ptr, path_arr.len);

    const rem_arr = allocStrArray(resolved.remaining) catch return cmdErrResult(ZARGS_ERR_OUT_OF_MEMORY);

    return .{
        .command_name = cmd_name,
        .user_data = resolved.command.user_data,
        .path = path_arr.ptr,
        .path_len = path_arr.len,
        .remaining = rem_arr.ptr,
        .remaining_len = rem_arr.len,
        .err_code = ZARGS_ERR_OK,
    };
}

export fn zargs_commands_resolved_free(res: ZArgsCommandResolved) callconv(.c) void {
    freeZArgsStr(res.command_name);
    freeStrSlice(res.path, res.path_len);
    freeStrSlice(res.remaining, res.remaining_len);
}

export fn zargs_commands_usage(cmd_opt: ?*const ZArgsCommand, banner: ZArgsSlice) callconv(.c) ZArgsStr {
    const c_cmd = cmd_opt orelse return null_str;
    var scratch = std.heap.ArenaAllocator.init(alloc);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const cmd = buildCommandFromC(aa, c_cmd, 0) catch return null_str;
    const text = zargs.Commands.usageAlloc(cmd, alloc, reqFromStruct(banner)) catch return null_str;
    return fromOwnedSlice(text);
}
