//! z-run Plugin C-ABI adapter for `z-args` (100% parity with z-interpreter).
//!
//! Exports `zrun_plugin_args_init(engine)` so any host linked against
//! `libzrun-core.a` or `libzrun-core.so` can link `libzargs.a` / `libzargs.so`
//! and expose the complete `ParseArgs` global (all 4 tiers) + `os.argsParser`:
//!   - Tier 1 (`Simple`): `ParseArgs.simple(argv, specs)`
//!   - Tier 2 (`Builder`): `new ParseArgs(bannerOrOpts?)` with `.banner()`,
//!     `.stopAtPositional()`, `.flag()`, `.option()`, `.requires()`,
//!     `.conflicts()`, `.parse(argv)`, `.usage()`
//!   - Tier 3 (`Schema`): `ParseArgs.parse(argv, schema)`, `ParseArgs.usage(schema)`
//!   - Tier 4 (`Commands`): `ParseArgs.resolve(argv, tree)`,
//!     `ParseArgs.run(argv, tree)`, `ParseArgs.commandUsage(tree[, path])`
const std = @import("std");
const Allocator = std.mem.Allocator;
const zargs = @import("zargs.zig");

pub const ZRunEngine = opaque {};
pub const ZRunValue = u64;
pub const ZRunNativeFn = *const fn (
    engine: *ZRunEngine,
    user_ctx: ?*anyopaque,
    this_val: ZRunValue,
    args: [*]const ZRunValue,
    argc: usize,
) callconv(.c) ZRunValue;

extern fn zrun_abi_version() callconv(.c) u32;
extern fn zrun_new_function(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize, arity: u16, fn_ptr: ZRunNativeFn, user_ctx: ?*anyopaque) callconv(.c) ZRunValue;
extern fn zrun_new_constructor(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize, arity: u16, fn_ptr: ZRunNativeFn, user_ctx: ?*anyopaque) callconv(.c) ZRunValue;
extern fn zrun_function_prototype(engine: *ZRunEngine, fn_val: ZRunValue) callconv(.c) ZRunValue;
extern fn zrun_define_global(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize, val: ZRunValue) callconv(.c) c_int;
extern fn zrun_get_global(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize) callconv(.c) ZRunValue;
extern fn zrun_call(engine: *ZRunEngine, fn_val: ZRunValue, this_val: ZRunValue, args: ?[*]const ZRunValue, argc: usize) callconv(.c) ZRunValue;

extern fn zrun_val_undefined() callconv(.c) ZRunValue;
extern fn zrun_val_bool(b: bool) callconv(.c) ZRunValue;
extern fn zrun_val_number(n: f64) callconv(.c) ZRunValue;
extern fn zrun_val_is_undefined(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_null(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_as_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_number(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_as_number(v: ZRunValue) callconv(.c) f64;
extern fn zrun_val_is_string(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_object(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_array(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_function(v: ZRunValue) callconv(.c) bool;
extern fn zrun_to_string(engine: *ZRunEngine, v: ZRunValue) callconv(.c) ZRunValue;
extern fn zrun_to_bool(v: ZRunValue) callconv(.c) bool;
extern fn zrun_has_exception(engine: *ZRunEngine) callconv(.c) bool;

extern fn zrun_new_object(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_set_prop(engine: *ZRunEngine, obj: ZRunValue, key_ptr: [*]const u8, key_len: usize, val: ZRunValue) callconv(.c) c_int;
extern fn zrun_get_prop(engine: *ZRunEngine, obj: ZRunValue, key_ptr: [*]const u8, key_len: usize) callconv(.c) ZRunValue;
extern fn zrun_object_keys(engine: *ZRunEngine, obj: ZRunValue) callconv(.c) ZRunValue;
extern fn zrun_new_array(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_array_len(arr: ZRunValue) callconv(.c) usize;
extern fn zrun_array_get(arr: ZRunValue, index: usize) callconv(.c) ZRunValue;
extern fn zrun_array_push(engine: *ZRunEngine, arr: ZRunValue, val: ZRunValue) callconv(.c) c_int;

extern fn zrun_string_slice(v: ZRunValue, out_len: *usize) callconv(.c) ?[*]const u8;
extern fn zrun_new_string(engine: *ZRunEngine, ptr: [*]const u8, len: usize) callconv(.c) ZRunValue;

extern fn zrun_throw_type_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;
extern fn zrun_throw_range_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;
extern fn zrun_throw_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;
extern fn zrun_new_error_object(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;
extern fn zrun_throw_value(engine: *ZRunEngine, val: ZRunValue) callconv(.c) ZRunValue;

const KEY_BANNER = "\x00pa_banner";
const KEY_STOP = "\x00pa_stop";
const KEY_SPECS = "\x00pa_specs";
const KEY_REQUIRES = "\x00pa_requires";
const KEY_CONFLICTS = "\x00pa_conflicts";

inline fn argAt(args: [*]const ZRunValue, argc: usize, i: usize) ZRunValue {
    return if (i < argc) args[i] else zrun_val_undefined();
}

inline fn asString(v: ZRunValue) ?[]const u8 {
    var len: usize = 0;
    const ptr = zrun_string_slice(v, &len) orelse return null;
    return ptr[0..len];
}

inline fn newStr(engine: *ZRunEngine, s: []const u8) ZRunValue {
    return zrun_new_string(engine, s.ptr, s.len);
}

inline fn setProp(engine: *ZRunEngine, obj: ZRunValue, key: []const u8, val: ZRunValue) void {
    _ = zrun_set_prop(engine, obj, key.ptr, key.len, val);
}

inline fn getProp(engine: *ZRunEngine, obj: ZRunValue, key: []const u8) ZRunValue {
    return zrun_get_prop(engine, obj, key.ptr, key.len);
}

inline fn throwType(engine: *ZRunEngine, msg: []const u8) ZRunValue {
    return zrun_throw_type_error(engine, msg.ptr, msg.len);
}

inline fn throwRange(engine: *ZRunEngine, msg: []const u8) ZRunValue {
    return zrun_throw_range_error(engine, msg.ptr, msg.len);
}

inline fn isObjectLike(v: ZRunValue) bool {
    return zrun_val_is_object(v) or zrun_val_is_function(v);
}

fn throwArgsError(
    engine: *ZRunEngine,
    code: []const u8,
    msg: []const u8,
    field: ?[]const u8,
    option_str: ?[]const u8,
    raw: ?[]const u8,
    related: ?[]const u8,
) ZRunValue {
    const o = zrun_new_error_object(engine, msg.ptr, msg.len);
    setProp(engine, o, "code", newStr(engine, code));
    if (field) |f| setProp(engine, o, "field", newStr(engine, f));
    if (option_str) |opt| setProp(engine, o, "option", newStr(engine, opt));
    if (raw) |r| setProp(engine, o, "raw", newStr(engine, r));
    if (related) |rel| setProp(engine, o, "related", newStr(engine, rel));
    return zrun_throw_value(engine, o);
}

fn formatOptionLabel(aa: Allocator, short: ?u8, long: ?[]const u8, raw: ?[]const u8) !?[]const u8 {
    if (long) |l| return try std.fmt.allocPrint(aa, "--{s}", .{l});
    if (short) |s| return try std.fmt.allocPrint(aa, "-{c}", .{s});
    return raw;
}

fn coerceArgv(engine: *ZRunEngine, aa: Allocator, argv_val: ZRunValue) ?[]const []const u8 {
    if (!zrun_val_is_array(argv_val)) {
        _ = throwType(engine, "argv must be an array of strings");
        return null;
    }
    const len = zrun_array_len(argv_val);
    const out = aa.alloc([]const u8, len) catch return null;
    for (0..len) |i| {
        const item = zrun_array_get(argv_val, i);
        const s = asString(item) orelse {
            _ = throwType(engine, "argv must contain only strings");
            return null;
        };
        out[i] = aa.dupe(u8, s) catch return null;
    }
    return out;
}

fn getOptStringProp(engine: *ZRunEngine, aa: Allocator, obj: ZRunValue, key: []const u8) error{ TypeError, OutOfMemory }!?[]const u8 {
    const v = getProp(engine, obj, key);
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return null;
    const s = asString(v) orelse {
        _ = throwType(engine, "expected string property");
        return error.TypeError;
    };
    return try aa.dupe(u8, s);
}

fn getOptCharProp(engine: *ZRunEngine, obj: ZRunValue, key: []const u8) error{ TypeError, RangeError }!?u8 {
    const v = getProp(engine, obj, key);
    if (zrun_val_is_undefined(v) or zrun_val_is_null(v)) return null;
    const s = asString(v) orelse {
        _ = throwType(engine, "short must be a single-character string");
        return error.TypeError;
    };
    if (s.len != 1) {
        _ = throwRange(engine, "short must be a single ASCII character");
        return error.RangeError;
    }
    return s[0];
}

fn getOptBoolProp(engine: *ZRunEngine, obj: ZRunValue, key: []const u8, default_val: bool) bool {
    const v = getProp(engine, obj, key);
    if (zrun_val_is_undefined(v)) return default_val;
    return zrun_to_bool(v);
}

fn setOptChar(engine: *ZRunEngine, obj: ZRunValue, key: []const u8, v: ?u8) void {
    if (v) |c| {
        const buf = [_]u8{c};
        setProp(engine, obj, key, newStr(engine, &buf));
    }
}

fn setOptStr(engine: *ZRunEngine, obj: ZRunValue, key: []const u8, v: ?[]const u8) void {
    if (v) |s| setProp(engine, obj, key, newStr(engine, s));
}

// ============================================================================
// Tier 1: ParseArgs.simple(argv, specs)
// ============================================================================

fn staticSimpleFn(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv = coerceArgv(engine, aa, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const specs_val = argAt(args, argc, 1);
    if (!zrun_val_is_array(specs_val)) return throwType(engine, "specs must be an array");

    const slen = zrun_array_len(specs_val);
    const specs = aa.alloc(zargs.Simple.OptionSpec, slen) catch return zrun_val_undefined();
    for (0..slen) |i| {
        const item = zrun_array_get(specs_val, i);
        if (!isObjectLike(item)) return throwType(engine, "each spec must be an object");
        var spec: zargs.Simple.OptionSpec = .{};
        spec.short = getOptCharProp(engine, item, "short") catch return zrun_val_undefined();
        spec.long = getOptStringProp(engine, aa, item, "long") catch return zrun_val_undefined();
        if (spec.short == null and spec.long == null) {
            return throwType(engine, "spec needs at least one of short or long");
        }
        if (getOptStringProp(engine, aa, item, "kind") catch return zrun_val_undefined()) |kind_s| {
            if (std.mem.eql(u8, kind_s, "value")) {
                spec.kind = .value;
            } else if (std.mem.eql(u8, kind_s, "flag")) {
                spec.kind = .flag;
            } else {
                return throwRange(engine, "spec.kind must be \"flag\" or \"value\"");
            }
        }
        specs[i] = spec;
    }

    var parser = zargs.Simple.SliceParser.init(argv, specs);
    const tokens = zrun_new_array(engine);
    while (true) {
        const tok = parser.next();
        if (tok == .end) break;
        const obj = zrun_new_object(engine);
        switch (tok) {
            .flag => |f| {
                setProp(engine, obj, "type", newStr(engine, "flag"));
                setOptChar(engine, obj, "short", f.short);
                setOptStr(engine, obj, "long", f.long);
            },
            .option => |o| {
                setProp(engine, obj, "type", newStr(engine, "option"));
                setOptChar(engine, obj, "short", o.short);
                setOptStr(engine, obj, "long", o.long);
                setProp(engine, obj, "value", newStr(engine, o.value));
            },
            .positional => |p| {
                setProp(engine, obj, "type", newStr(engine, "positional"));
                setProp(engine, obj, "value", newStr(engine, p));
            },
            .unknown_option => |u| {
                setProp(engine, obj, "type", newStr(engine, "unknownOption"));
                setOptChar(engine, obj, "short", u.short);
                setOptStr(engine, obj, "long", u.long);
            },
            .missing_value => |m| {
                setProp(engine, obj, "type", newStr(engine, "missingValue"));
                setOptChar(engine, obj, "short", m.short);
                setOptStr(engine, obj, "long", m.long);
            },
            .unexpected_value => |uv| {
                setProp(engine, obj, "type", newStr(engine, "unexpectedValue"));
                setOptChar(engine, obj, "short", uv.short);
                setOptStr(engine, obj, "long", uv.long);
                setProp(engine, obj, "value", newStr(engine, uv.value));
            },
            .end => unreachable,
        }
        _ = zrun_array_push(engine, tokens, obj);
    }
    return tokens;
}

// ============================================================================
// Tier 2: new ParseArgs(bannerOrOpts?) fluent Builder
// ============================================================================

fn requireBuilderThis(engine: *ZRunEngine, this_val: ZRunValue) ?ZRunValue {
    if (!zrun_val_is_object(this_val) or zrun_val_is_undefined(getProp(engine, this_val, KEY_SPECS))) {
        _ = throwType(engine, "Method called on incompatible ParseArgs receiver");
        return null;
    }
    return this_val;
}

fn parseArgsCtorFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    if (!zrun_val_is_object(this_val)) {
        return throwType(engine, "Constructor ParseArgs requires 'new'");
    }
    var banner_val = newStr(engine, "");
    var stop_pos = false;

    const first = argAt(args, argc, 0);
    if (zrun_val_is_string(first)) {
        banner_val = first;
    } else if (isObjectLike(first)) {
        const b_v = getProp(engine, first, "banner");
        if (!zrun_val_is_undefined(b_v) and !zrun_val_is_null(b_v)) {
            banner_val = zrun_to_string(engine, b_v);
            if (zrun_has_exception(engine)) return zrun_val_undefined();
        }
        stop_pos = getOptBoolProp(engine, first, "stopAtPositional", false);
    } else if (!zrun_val_is_undefined(first) and !zrun_val_is_null(first)) {
        return throwType(engine, "ParseArgs constructor expects a banner string or options object");
    }

    setProp(engine, this_val, KEY_BANNER, banner_val);
    setProp(engine, this_val, KEY_STOP, zrun_val_bool(stop_pos));
    setProp(engine, this_val, KEY_SPECS, zrun_new_array(engine));
    setProp(engine, this_val, KEY_REQUIRES, zrun_new_array(engine));
    setProp(engine, this_val, KEY_CONFLICTS, zrun_new_array(engine));
    return this_val;
}

fn builderBannerFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const recv = requireBuilderThis(engine, this_val) orelse return zrun_val_undefined();
    const text = zrun_to_string(engine, argAt(args, argc, 0));
    if (zrun_has_exception(engine)) return zrun_val_undefined();
    setProp(engine, recv, KEY_BANNER, text);
    return recv;
}

fn builderStopAtPositionalFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const recv = requireBuilderThis(engine, this_val) orelse return zrun_val_undefined();
    const enabled = if (argc == 0) true else zrun_to_bool(args[0]);
    setProp(engine, recv, KEY_STOP, zrun_val_bool(enabled));
    return recv;
}

fn builderAddSpec(engine: *ZRunEngine, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize, is_option: bool) ZRunValue {
    const recv = requireBuilderThis(engine, this_val) orelse return zrun_val_undefined();
    const name_s = asString(argAt(args, argc, 0)) orelse return throwType(engine, "option/flag name must be a non-empty string");
    if (name_s.len == 0) return throwType(engine, "option/flag name must be a non-empty string");

    const opts_v = argAt(args, argc, 1);
    const entry = zrun_new_object(engine);
    setProp(engine, entry, "name", newStr(engine, name_s));
    setProp(engine, entry, "kind", newStr(engine, if (is_option) "value" else "flag"));

    var has_short = false;
    var has_long = false;

    if (isObjectLike(opts_v)) {
        if (getOptCharProp(engine, opts_v, "short") catch return zrun_val_undefined()) |sc| {
            setOptChar(engine, entry, "short", sc);
            has_short = true;
        }
        const long_v = getProp(engine, opts_v, "long");
        if (!zrun_val_is_undefined(long_v) and !zrun_val_is_null(long_v)) {
            const ls = asString(long_v) orelse return throwType(engine, "opts.long must be a string");
            setProp(engine, entry, "long", newStr(engine, ls));
            has_long = true;
        }
        const help_v = getProp(engine, opts_v, "help");
        if (!zrun_val_is_undefined(help_v) and !zrun_val_is_null(help_v)) {
            const hs = zrun_to_string(engine, help_v);
            if (zrun_has_exception(engine)) return zrun_val_undefined();
            setProp(engine, entry, "help", hs);
        }
        const vn_v = getProp(engine, opts_v, "valueName");
        if (!zrun_val_is_undefined(vn_v) and !zrun_val_is_null(vn_v)) {
            const vns = zrun_to_string(engine, vn_v);
            if (zrun_has_exception(engine)) return zrun_val_undefined();
            setProp(engine, entry, "valueName", vns);
        }
    } else if (!zrun_val_is_undefined(opts_v) and !zrun_val_is_null(opts_v)) {
        return throwType(engine, "opts must be an object");
    }

    if (!has_short and !has_long) {
        const gpa = std.heap.smp_allocator;
        const kebab = zargs.Schema.kebabAlloc(gpa, name_s) catch return zrun_val_undefined();
        defer gpa.free(kebab);
        setProp(engine, entry, "long", newStr(engine, kebab));
    }

    const specs_arr = getProp(engine, recv, KEY_SPECS);
    _ = zrun_array_push(engine, specs_arr, entry);
    return recv;
}

fn builderFlagFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    return builderAddSpec(engine, this_val, args, argc, false);
}

fn builderOptionFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    return builderAddSpec(engine, this_val, args, argc, true);
}

fn builderAddRule(engine: *ZRunEngine, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize, slot_key: []const u8) ZRunValue {
    const recv = requireBuilderThis(engine, this_val) orelse return zrun_val_undefined();
    const a_v = argAt(args, argc, 0);
    const b_v = argAt(args, argc, 1);
    if (!zrun_val_is_string(a_v) or !zrun_val_is_string(b_v)) {
        return throwType(engine, "rule arguments must be option name strings");
    }
    const pair = zrun_new_array(engine);
    _ = zrun_array_push(engine, pair, a_v);
    _ = zrun_array_push(engine, pair, b_v);
    const list_arr = getProp(engine, recv, slot_key);
    _ = zrun_array_push(engine, list_arr, pair);
    return recv;
}

fn builderRequiresFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    return builderAddRule(engine, this_val, args, argc, KEY_REQUIRES);
}

fn builderConflictsFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    return builderAddRule(engine, this_val, args, argc, KEY_CONFLICTS);
}

fn buildZigBuilder(engine: *ZRunEngine, aa: Allocator, recv: ZRunValue) !zargs.Builder.Parser {
    var parser = zargs.Builder.Parser.init(aa);
    if (asString(getProp(engine, recv, KEY_BANNER))) |bs| {
        parser.setBanner(try aa.dupe(u8, bs));
    }
    parser.setStopAtPositional(zrun_to_bool(getProp(engine, recv, KEY_STOP)));

    const specs_arr = getProp(engine, recv, KEY_SPECS);
    const slen = zrun_array_len(specs_arr);
    for (0..slen) |i| {
        const item = zrun_array_get(specs_arr, i);
        const name = try aa.dupe(u8, asString(getProp(engine, item, "name")).?);
        const is_val = std.mem.eql(u8, asString(getProp(engine, item, "kind")).?, "value");
        const short: ?u8 = if (asString(getProp(engine, item, "short"))) |sv| sv[0] else null;
        const long: ?[]const u8 = if (asString(getProp(engine, item, "long"))) |lv| try aa.dupe(u8, lv) else null;
        const help: []const u8 = if (asString(getProp(engine, item, "help"))) |hv| try aa.dupe(u8, hv) else "";
        const value_name: []const u8 = if (asString(getProp(engine, item, "valueName"))) |vv| try aa.dupe(u8, vv) else "VALUE";
        const spec = zargs.Builder.Spec{
            .name = name,
            .short = short,
            .long = long,
            .help = help,
            .value_name = value_name,
        };
        if (is_val) try parser.addOption(spec) else try parser.addFlag(spec);
    }

    const req_arr = getProp(engine, recv, KEY_REQUIRES);
    for (0..zrun_array_len(req_arr)) |i| {
        const pair = zrun_array_get(req_arr, i);
        try parser.requires(
            try aa.dupe(u8, asString(zrun_array_get(pair, 0)).?),
            try aa.dupe(u8, asString(zrun_array_get(pair, 1)).?),
        );
    }
    const conf_arr = getProp(engine, recv, KEY_CONFLICTS);
    for (0..zrun_array_len(conf_arr)) |i| {
        const pair = zrun_array_get(conf_arr, i);
        try parser.conflicts(
            try aa.dupe(u8, asString(zrun_array_get(pair, 0)).?),
            try aa.dupe(u8, asString(zrun_array_get(pair, 1)).?),
        );
    }
    return parser;
}

fn builderUsageFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, _: [*]const ZRunValue, _: usize) callconv(.c) ZRunValue {
    const recv = requireBuilderThis(engine, this_val) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    var parser = buildZigBuilder(engine, aa, recv) catch return zrun_val_undefined();
    const text = parser.usageAlloc(aa) catch return zrun_val_undefined();
    return newStr(engine, text);
}

fn builderParseFn(engine: *ZRunEngine, _: ?*anyopaque, this_val: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    const recv = requireBuilderThis(engine, this_val) orelse return zrun_val_undefined();
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv = coerceArgv(engine, aa, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    var parser = buildZigBuilder(engine, aa, recv) catch return zrun_val_undefined();

    var diag: zargs.Builder.Diagnostics = .{};
    var res = parser.parseSlice(aa, argv, &diag) catch |err| switch (err) {
        error.OutOfMemory => return zrun_val_undefined(),
        error.UnknownOption => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, diag.raw) catch null;
            const msg = if (opt) |o| std.fmt.allocPrint(aa, "Unknown option '{s}'", .{o}) catch "Unknown option" else "Unknown option";
            return throwArgsError(engine, "UNKNOWN_OPTION", msg, null, opt, diag.raw, null);
        },
        error.MissingValue => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, diag.raw) catch null;
            const msg = if (opt) |o| std.fmt.allocPrint(aa, "Option '{s}' requires a value", .{o}) catch "Missing option value" else "Missing option value";
            return throwArgsError(engine, "MISSING_VALUE", msg, null, opt, diag.raw, null);
        },
        error.UnexpectedValue => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, diag.raw) catch null;
            const msg = if (opt) |o| std.fmt.allocPrint(aa, "Flag '{s}' does not take a value", .{o}) catch "Unexpected option value" else "Unexpected option value";
            return throwArgsError(engine, "UNEXPECTED_VALUE", msg, null, opt, diag.raw, null);
        },
        error.MissingRequirement => {
            const msg = std.fmt.allocPrint(aa, "Option '{s}' requires '{s}'", .{ diag.name orelse "", diag.related orelse "" }) catch "Missing requirement";
            return throwArgsError(engine, "MISSING_REQUIREMENT", msg, diag.name, null, null, diag.related);
        },
        error.ConflictingOptions => {
            const msg = std.fmt.allocPrint(aa, "Option '{s}' conflicts with '{s}'", .{ diag.name orelse "", diag.related orelse "" }) catch "Conflicting options";
            return throwArgsError(engine, "CONFLICTING_OPTIONS", msg, diag.name, null, null, diag.related);
        },
    };
    defer res.deinit(aa);

    const out = zrun_new_object(engine);
    const flags_obj = zrun_new_object(engine);
    const options_obj = zrun_new_object(engine);
    const pos_arr = zrun_new_array(engine);

    for (parser.specs.items) |sp| {
        if (sp.kind == .flag) {
            setProp(engine, flags_obj, sp.name, zrun_val_bool(res.flag(sp.name)));
        } else if (res.option(sp.name)) |val_s| {
            setProp(engine, options_obj, sp.name, newStr(engine, val_s));
        }
    }
    for (res.positionals.items) |p| {
        _ = zrun_array_push(engine, pos_arr, newStr(engine, p));
    }

    setProp(engine, out, "flags", flags_obj);
    setProp(engine, out, "options", options_obj);
    setProp(engine, out, "positionals", pos_arr);
    return out;
}

// ============================================================================
// Tier 3: ParseArgs.parse(argv, schema) & ParseArgs.usage(schema)
// ============================================================================

fn parseValueType(engine: *ZRunEngine, raw: []const u8) ?zargs.Schema.ValueType {
    if (std.mem.eql(u8, raw, "boolean") or std.mem.eql(u8, raw, "bool")) return .boolean;
    if (std.mem.eql(u8, raw, "string")) return .string;
    if (std.mem.eql(u8, raw, "int") or std.mem.eql(u8, raw, "integer")) return .int;
    if (std.mem.eql(u8, raw, "number") or std.mem.eql(u8, raw, "float")) return .float;
    if (std.mem.eql(u8, raw, "enum")) return .@"enum";
    _ = throwRange(engine, "Unknown schema value type");
    return null;
}

fn coerceDefaultValue(engine: *ZRunEngine, aa: Allocator, vt: zargs.Schema.ValueType, v: ZRunValue) error{ BadDefault, OutOfMemory }!?zargs.Schema.DefaultValue {
    if (zrun_val_is_undefined(v)) return null;
    return switch (vt) {
        .boolean => {
            if (!zrun_val_is_bool(v)) {
                _ = throwType(engine, "default must be a boolean");
                return error.BadDefault;
            }
            return .{ .boolean = zrun_val_as_bool(v) };
        },
        .string, .@"enum" => {
            const s = asString(v) orelse {
                _ = throwType(engine, "default must be a string");
                return error.BadDefault;
            };
            return .{ .string = try aa.dupe(u8, s) };
        },
        .int => {
            if (!zrun_val_is_number(v)) {
                _ = throwType(engine, "default must be an integer");
                return error.BadDefault;
            }
            const n = zrun_val_as_number(v);
            if (!std.math.isFinite(n) or @trunc(n) != n) {
                _ = throwRange(engine, "default must be a finite integer");
                return error.BadDefault;
            }
            return .{ .int = @intFromFloat(n) };
        },
        .float => {
            if (!zrun_val_is_number(v)) {
                _ = throwType(engine, "default must be a number");
                return error.BadDefault;
            }
            const n = zrun_val_as_number(v);
            if (!std.math.isFinite(n)) {
                _ = throwRange(engine, "default must be finite");
                return error.BadDefault;
            }
            return .{ .float = n };
        },
    };
}

fn coerceChoices(engine: *ZRunEngine, aa: Allocator, obj: ZRunValue) error{ BadChoices, OutOfMemory }![]const []const u8 {
    const cv = getProp(engine, obj, "choices");
    if (zrun_val_is_undefined(cv) or zrun_val_is_null(cv)) return &.{};
    if (!zrun_val_is_array(cv)) {
        _ = throwType(engine, "choices must be an array of strings");
        return error.BadChoices;
    }
    const len = zrun_array_len(cv);
    const out = try aa.alloc([]const u8, len);
    for (0..len) |i| {
        const s = asString(zrun_array_get(cv, i)) orelse {
            _ = throwType(engine, "choices must contain only strings");
            return error.BadChoices;
        };
        out[i] = try aa.dupe(u8, s);
    }
    return out;
}

fn coerceRules(engine: *ZRunEngine, aa: Allocator, obj: ZRunValue, prop_name: []const u8) error{ BadRules, OutOfMemory }![]const zargs.Schema.Rule {
    const rv = getProp(engine, obj, prop_name);
    if (zrun_val_is_undefined(rv) or zrun_val_is_null(rv)) return &.{};
    if (!zrun_val_is_array(rv)) {
        _ = throwType(engine, "rules must be an array of [a, b] pairs");
        return error.BadRules;
    }
    const len = zrun_array_len(rv);
    const out = try aa.alloc(zargs.Schema.Rule, len);
    for (0..len) |i| {
        const pair = zrun_array_get(rv, i);
        if (!zrun_val_is_array(pair)) {
            _ = throwType(engine, "each rule must be a [a, b] string pair");
            return error.BadRules;
        }
        const a_s = asString(zrun_array_get(pair, 0)) orelse {
            _ = throwType(engine, "each rule must be a [a, b] string pair");
            return error.BadRules;
        };
        const b_s = asString(zrun_array_get(pair, 1)) orelse {
            _ = throwType(engine, "each rule must be a [a, b] string pair");
            return error.BadRules;
        };
        out[i] = .{ .a = try aa.dupe(u8, a_s), .b = try aa.dupe(u8, b_s) };
    }
    return out;
}

fn coerceSchema(engine: *ZRunEngine, aa: Allocator, schema_val: ZRunValue) ?zargs.Schema.Schema {
    if (!isObjectLike(schema_val)) {
        _ = throwType(engine, "schema must be an object");
        return null;
    }
    var schema = zargs.Schema.Schema{};
    if (getOptStringProp(engine, aa, schema_val, "banner") catch return null) |b| schema.banner = b;
    schema.stop_at_first_positional = getOptBoolProp(engine, schema_val, "stopAtPositional", false);

    const flags_v = blk: {
        const f = getProp(engine, schema_val, "flags");
        if (!zrun_val_is_undefined(f) and !zrun_val_is_null(f)) break :blk f;
        break :blk getProp(engine, schema_val, "options");
    };

    if (!zrun_val_is_undefined(flags_v) and !zrun_val_is_null(flags_v)) {
        if (!isObjectLike(flags_v)) {
            _ = throwType(engine, "schema.flags must be an object");
            return null;
        }
        const keys_arr = zrun_object_keys(engine, flags_v);
        const klen = zrun_array_len(keys_arr);
        var flist: std.ArrayList(zargs.Schema.FlagSpec) = .empty;
        for (0..klen) |i| {
            const k = asString(zrun_array_get(keys_arr, i)) orelse continue;
            const fv = getProp(engine, flags_v, k);
            if (!isObjectLike(fv)) {
                _ = throwType(engine, "flag specification must be an object");
                return null;
            }
            var spec = zargs.Schema.FlagSpec{ .name = aa.dupe(u8, k) catch return null };
            if (getOptStringProp(engine, aa, fv, "type") catch return null) |ts| {
                spec.value_type = parseValueType(engine, ts) orelse return null;
            }
            spec.short = getOptCharProp(engine, fv, "short") catch return null;
            spec.long = getOptStringProp(engine, aa, fv, "long") catch return null;
            if (getOptStringProp(engine, aa, fv, "help") catch return null) |hs| spec.help = hs;
            if (getOptStringProp(engine, aa, fv, "valueName") catch return null) |vns| spec.value_name = vns;
            spec.required = getOptBoolProp(engine, fv, "required", false);
            spec.multiple = getOptBoolProp(engine, fv, "multiple", false);
            spec.choices = coerceChoices(engine, aa, fv) catch return null;
            spec.default = coerceDefaultValue(engine, aa, spec.value_type, getProp(engine, fv, "default")) catch return null;
            flist.append(aa, spec) catch return null;
        }
        schema.flags = flist.items;
    }

    const pos_v = getProp(engine, schema_val, "positionals");
    if (!zrun_val_is_undefined(pos_v) and !zrun_val_is_null(pos_v)) {
        if (!zrun_val_is_array(pos_v)) {
            _ = throwType(engine, "schema.positionals must be an array");
            return null;
        }
        const plen = zrun_array_len(pos_v);
        const plist = aa.alloc(zargs.Schema.PositionalSpec, plen) catch return null;
        for (0..plen) |i| {
            const pv = zrun_array_get(pos_v, i);
            if (!isObjectLike(pv)) {
                _ = throwType(engine, "each positional spec must be an object");
                return null;
            }
            const pname = (getOptStringProp(engine, aa, pv, "name") catch return null) orelse {
                _ = throwType(engine, "positional spec requires a 'name' string");
                return null;
            };
            var pspec = zargs.Schema.PositionalSpec{ .name = pname };
            if (getOptStringProp(engine, aa, pv, "type") catch return null) |ts| {
                pspec.value_type = parseValueType(engine, ts) orelse return null;
            }
            if (getOptStringProp(engine, aa, pv, "help") catch return null) |hs| pspec.help = hs;
            pspec.required = getOptBoolProp(engine, pv, "required", false);
            pspec.rest = getOptBoolProp(engine, pv, "rest", false);
            pspec.choices = coerceChoices(engine, aa, pv) catch return null;
            pspec.default = coerceDefaultValue(engine, aa, pspec.value_type, getProp(engine, pv, "default")) catch return null;
            plist[i] = pspec;
        }
        schema.positionals = plist;
    }

    schema.requires = coerceRules(engine, aa, schema_val, "requires") catch return null;
    schema.conflicts = coerceRules(engine, aa, schema_val, "conflicts") catch return null;
    return schema;
}

fn parsedValueToJS(engine: *ZRunEngine, pv: zargs.Schema.ParsedValue) ZRunValue {
    return switch (pv) {
        .boolean => |b| zrun_val_bool(b),
        .string => |s| newStr(engine, s),
        .int => |iv| zrun_val_number(@floatFromInt(iv)),
        .float => |fv| zrun_val_number(fv),
        .list => |items| blk: {
            const arr = zrun_new_array(engine);
            for (items) |it| _ = zrun_array_push(engine, arr, parsedValueToJS(engine, it));
            break :blk arr;
        },
    };
}

fn throwSchemaError(engine: *ZRunEngine, aa: Allocator, err: zargs.Schema.Error, diag: zargs.Schema.Diagnostics) ZRunValue {
    return switch (err) {
        error.OutOfMemory => zrun_val_undefined(),
        error.InvalidSchema => throwType(engine, "Invalid ParseArgs schema"),
        error.UnknownOption => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, diag.raw) catch null;
            const msg = if (opt) |o| std.fmt.allocPrint(aa, "Unknown option '{s}'", .{o}) catch "Unknown option" else "Unknown option";
            return throwArgsError(engine, "UNKNOWN_OPTION", msg, diag.field, opt, diag.raw, null);
        },
        error.MissingValue => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, diag.raw) catch null;
            const msg = if (opt) |o| std.fmt.allocPrint(aa, "Option '{s}' requires a value", .{o}) catch "Missing option value" else "Missing option value";
            return throwArgsError(engine, "MISSING_VALUE", msg, diag.field, opt, diag.raw, null);
        },
        error.UnexpectedValue => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, diag.raw) catch null;
            const msg = if (opt) |o| std.fmt.allocPrint(aa, "Flag '{s}' does not take a value", .{o}) catch "Unexpected option value" else "Unexpected option value";
            return throwArgsError(engine, "UNEXPECTED_VALUE", msg, diag.field, opt, diag.raw, null);
        },
        error.InvalidValue => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, null) catch null;
            const msg = std.fmt.allocPrint(aa, "Invalid value '{s}' for '{s}'", .{ diag.raw orelse "", diag.field orelse "" }) catch "Invalid value";
            return throwArgsError(engine, "INVALID_VALUE", msg, diag.field, opt, diag.raw, null);
        },
        error.MissingRequiredFlag => {
            const opt = formatOptionLabel(aa, diag.short, diag.long, null) catch null;
            const msg = std.fmt.allocPrint(aa, "Missing required flag '{s}'", .{diag.field orelse ""}) catch "Missing required flag";
            return throwArgsError(engine, "MISSING_REQUIRED_FLAG", msg, diag.field, opt, null, null);
        },
        error.MissingRequiredPositional => {
            const msg = std.fmt.allocPrint(aa, "Missing required positional argument '{s}'", .{diag.field orelse ""}) catch "Missing required positional";
            return throwArgsError(engine, "MISSING_REQUIRED_POSITIONAL", msg, diag.field, null, null, null);
        },
        error.TooManyPositionals => {
            const msg = std.fmt.allocPrint(aa, "Unexpected positional argument '{s}'", .{diag.raw orelse ""}) catch "Too many positionals";
            return throwArgsError(engine, "TOO_MANY_POSITIONALS", msg, null, null, diag.raw, null);
        },
        error.MissingRequirement => {
            const msg = std.fmt.allocPrint(aa, "Option '{s}' requires '{s}'", .{ diag.field orelse "", diag.related orelse "" }) catch "Missing requirement";
            return throwArgsError(engine, "MISSING_REQUIREMENT", msg, diag.field, null, null, diag.related);
        },
        error.ConflictingOptions => {
            const msg = std.fmt.allocPrint(aa, "Option '{s}' conflicts with '{s}'", .{ diag.field orelse "", diag.related orelse "" }) catch "Conflicting options";
            return throwArgsError(engine, "CONFLICTING_OPTIONS", msg, diag.field, null, null, diag.related);
        },
    };
}

fn schemaResultToJS(engine: *ZRunEngine, schema: zargs.Schema.Schema, res: *const zargs.Schema.Result) ZRunValue {
    const out = zrun_new_object(engine);
    const values_obj = zrun_new_object(engine);
    for (schema.flags) |f| {
        if (res.get(f.name)) |pv| setProp(engine, values_obj, f.name, parsedValueToJS(engine, pv));
    }
    const pos_obj = zrun_new_object(engine);
    for (schema.positionals) |ps| {
        if (res.getPositional(ps.name)) |pv| setProp(engine, pos_obj, ps.name, parsedValueToJS(engine, pv));
    }
    const rest_arr = zrun_new_array(engine);
    for (res.rest.items) |s| _ = zrun_array_push(engine, rest_arr, newStr(engine, s));
    const raw_arr = zrun_new_array(engine);
    for (res.raw_positionals.items) |s| _ = zrun_array_push(engine, raw_arr, newStr(engine, s));

    setProp(engine, out, "values", values_obj);
    setProp(engine, out, "positionals", pos_obj);
    setProp(engine, out, "rest", rest_arr);
    setProp(engine, out, "rawPositionals", raw_arr);
    return out;
}

fn staticParseFn(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv = coerceArgv(engine, aa, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const schema = coerceSchema(engine, aa, argAt(args, argc, 1)) orelse return zrun_val_undefined();

    var diag: zargs.Schema.Diagnostics = .{};
    var res = zargs.Schema.parseSlice(schema, aa, argv, &diag) catch |err| {
        return throwSchemaError(engine, aa, err, diag);
    };
    defer res.deinit(aa);
    return schemaResultToJS(engine, schema, &res);
}

fn staticUsageFn(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const schema = coerceSchema(engine, aa, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    const text = zargs.Schema.usageAlloc(schema, aa) catch return zrun_val_undefined();
    return newStr(engine, text);
}

// ============================================================================
// Tier 4: ParseArgs.resolve / ParseArgs.run / ParseArgs.commandUsage
// ============================================================================

const JsCommandTable = struct {
    nodes: std.ArrayList(ZRunValue) = .empty,
};

fn buildCommandTree(engine: *ZRunEngine, aa: Allocator, table: *JsCommandTable, node_val: ZRunValue, depth: u32) ?zargs.Commands.Command {
    if (depth > 64) {
        _ = throwRange(engine, "Command tree nesting depth exceeded");
        return null;
    }
    if (!isObjectLike(node_val)) {
        _ = throwType(engine, "command node must be an object");
        return null;
    }
    const idx = table.nodes.items.len;
    table.nodes.append(aa, node_val) catch return null;

    const name = (getOptStringProp(engine, aa, node_val, "name") catch return null) orelse "";
    const alias = getOptStringProp(engine, aa, node_val, "alias") catch return null;
    const help = (getOptStringProp(engine, aa, node_val, "help") catch return null) orelse "";

    const children_v = blk: {
        const c = getProp(engine, node_val, "commands");
        if (!zrun_val_is_undefined(c) and !zrun_val_is_null(c)) break :blk c;
        break :blk getProp(engine, node_val, "children");
    };

    var children: []const zargs.Commands.Command = &.{};
    if (!zrun_val_is_undefined(children_v) and !zrun_val_is_null(children_v)) {
        if (!zrun_val_is_array(children_v)) {
            _ = throwType(engine, "command.commands must be an array");
            return null;
        }
        const clen = zrun_array_len(children_v);
        const carr = aa.alloc(zargs.Commands.Command, clen) catch return null;
        for (0..clen) |i| {
            carr[i] = buildCommandTree(engine, aa, table, zrun_array_get(children_v, i), depth + 1) orelse return null;
        }
        children = carr;
    }

    return .{
        .name = name,
        .alias = alias,
        .help = help,
        .children = children,
        .user_data = idx,
    };
}

fn formatCommandUsage(engine: *ZRunEngine, aa: Allocator, cmd: zargs.Commands.Command, js_node: ZRunValue) ?[]const u8 {
    const explicit_banner = getOptStringProp(engine, aa, js_node, "banner") catch return null;
    const banner = explicit_banner orelse if (cmd.name.len > 0)
        std.fmt.allocPrint(aa, "Usage: {s} <command>", .{cmd.name}) catch return null
    else
        "Usage: <command>";

    if (cmd.children.len > 0) {
        return zargs.Commands.usageAlloc(cmd, aa, banner) catch return null;
    }
    var schema = coerceSchema(engine, aa, js_node) orelse return null;
    if (schema.banner.len == 0) schema.banner = banner;
    return zargs.Schema.usageAlloc(schema, aa) catch return null;
}

fn staticResolveFn(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv = coerceArgv(engine, aa, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    var table = JsCommandTable{};
    const root_cmd = buildCommandTree(engine, aa, &table, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    const resolved = zargs.Commands.resolveSliceWithPath(&root_cmd, aa, argv) catch return zrun_val_undefined();
    const matched_js = table.nodes.items[resolved.command.user_data];
    const usage_text = formatCommandUsage(engine, aa, resolved.command.*, matched_js) orelse return zrun_val_undefined();

    const out = zrun_new_object(engine);
    setProp(engine, out, "command", newStr(engine, resolved.command.name));

    const path_arr = zrun_new_array(engine);
    for (resolved.path) |seg| _ = zrun_array_push(engine, path_arr, newStr(engine, seg));
    setProp(engine, out, "path", path_arr);

    const rem_arr = zrun_new_array(engine);
    for (resolved.remaining) |a| _ = zrun_array_push(engine, rem_arr, newStr(engine, a));
    setProp(engine, out, "args", rem_arr);

    setProp(engine, out, "node", matched_js);
    setProp(engine, out, "usage", newStr(engine, usage_text));
    return out;
}

fn staticRunFn(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    const argv = coerceArgv(engine, aa, argAt(args, argc, 0)) orelse return zrun_val_undefined();
    var table = JsCommandTable{};
    const root_cmd = buildCommandTree(engine, aa, &table, argAt(args, argc, 1), 0) orelse return zrun_val_undefined();
    const resolved = zargs.Commands.resolveSliceWithPath(&root_cmd, aa, argv) catch return zrun_val_undefined();
    const matched_js = table.nodes.items[resolved.command.user_data];

    const action_v = getProp(engine, matched_js, "action");
    if (!zrun_val_is_function(action_v)) {
        const msg = std.fmt.allocPrint(aa, "Missing subcommand for '{s}'", .{resolved.command.name}) catch "Missing subcommand";
        return throwArgsError(engine, "MISSING_SUBCOMMAND", msg, resolved.command.name, null, if (resolved.remaining.len > 0) resolved.remaining[0] else null, null);
    }

    const usage_text = formatCommandUsage(engine, aa, resolved.command.*, matched_js) orelse return zrun_val_undefined();
    const schema = coerceSchema(engine, aa, matched_js) orelse return zrun_val_undefined();
    const has_schema = schema.flags.len > 0 or schema.positionals.len > 0 or schema.requires.len > 0 or schema.conflicts.len > 0;

    const ctx_obj = zrun_new_object(engine);
    setProp(engine, ctx_obj, "command", newStr(engine, resolved.command.name));

    const path_arr = zrun_new_array(engine);
    for (resolved.path) |seg| _ = zrun_array_push(engine, path_arr, newStr(engine, seg));
    setProp(engine, ctx_obj, "path", path_arr);

    const rem_arr = zrun_new_array(engine);
    for (resolved.remaining) |a| _ = zrun_array_push(engine, rem_arr, newStr(engine, a));
    setProp(engine, ctx_obj, "args", rem_arr);
    setProp(engine, ctx_obj, "usage", newStr(engine, usage_text));

    if (has_schema) {
        var diag: zargs.Schema.Diagnostics = .{};
        var res = zargs.Schema.parseSlice(schema, aa, resolved.remaining, &diag) catch |err| {
            return throwSchemaError(engine, aa, err, diag);
        };
        defer res.deinit(aa);
        const parsed_js = schemaResultToJS(engine, schema, &res);
        setProp(engine, ctx_obj, "values", getProp(engine, parsed_js, "values"));
        setProp(engine, ctx_obj, "positionals", getProp(engine, parsed_js, "positionals"));
        setProp(engine, ctx_obj, "rest", getProp(engine, parsed_js, "rest"));
        setProp(engine, ctx_obj, "rawPositionals", getProp(engine, parsed_js, "rawPositionals"));
    } else {
        setProp(engine, ctx_obj, "values", zrun_new_object(engine));
        setProp(engine, ctx_obj, "positionals", zrun_new_object(engine));
        const rest_copy = zrun_new_array(engine);
        const raw_copy = zrun_new_array(engine);
        for (resolved.remaining) |a| {
            _ = zrun_array_push(engine, rest_copy, newStr(engine, a));
            _ = zrun_array_push(engine, raw_copy, newStr(engine, a));
        }
        setProp(engine, ctx_obj, "rest", rest_copy);
        setProp(engine, ctx_obj, "rawPositionals", raw_copy);
    }

    const call_args = [_]ZRunValue{ctx_obj};
    return zrun_call(engine, action_v, matched_js, &call_args, 1);
}

fn staticCommandUsageFn(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    var scratch = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer scratch.deinit();
    const aa = scratch.allocator();

    var table = JsCommandTable{};
    const root_cmd = buildCommandTree(engine, aa, &table, argAt(args, argc, 0), 0) orelse return zrun_val_undefined();
    const path_v = argAt(args, argc, 1);

    var target_cmd = root_cmd;
    if (!zrun_val_is_undefined(path_v) and !zrun_val_is_null(path_v)) {
        const path_args = coerceArgv(engine, aa, path_v) orelse return zrun_val_undefined();
        const resolved = zargs.Commands.resolveSlice(&root_cmd, path_args);
        target_cmd = resolved.command.*;
    }

    const matched_js = table.nodes.items[target_cmd.user_data];
    const usage_text = formatCommandUsage(engine, aa, target_cmd, matched_js) orelse return zrun_val_undefined();
    return newStr(engine, usage_text);
}

inline fn addFn(engine: *ZRunEngine, obj: ZRunValue, name: []const u8, arity: u16, func: ZRunNativeFn) void {
    const fn_val = zrun_new_function(engine, name.ptr, name.len, arity, func, null);
    setProp(engine, obj, name, fn_val);
}

/// Plugin entry point: registers `globalThis.ParseArgs` (all 4 tiers) + `os.argsParser`.
pub export fn zrun_plugin_args_init(engine: *ZRunEngine) callconv(.c) c_int {
    if (zrun_abi_version() != 1) return -1;

    const ctor = zrun_new_constructor(engine, "ParseArgs", 9, 0, parseArgsCtorFn, null);
    const simple_fn = zrun_new_function(engine, "simple", 6, 2, staticSimpleFn, null);

    setProp(engine, ctor, "simple", simple_fn);
    addFn(engine, ctor, "parse", 2, staticParseFn);
    addFn(engine, ctor, "usage", 1, staticUsageFn);
    addFn(engine, ctor, "resolve", 2, staticResolveFn);
    addFn(engine, ctor, "run", 2, staticRunFn);
    addFn(engine, ctor, "commandUsage", 1, staticCommandUsageFn);

    const proto = zrun_function_prototype(engine, ctor);
    if (zrun_val_is_object(proto)) {
        setProp(engine, proto, "constructor", ctor);
        addFn(engine, proto, "banner", 1, builderBannerFn);
        addFn(engine, proto, "stopAtPositional", 1, builderStopAtPositionalFn);
        addFn(engine, proto, "flag", 2, builderFlagFn);
        addFn(engine, proto, "option", 2, builderOptionFn);
        addFn(engine, proto, "requires", 2, builderRequiresFn);
        addFn(engine, proto, "conflicts", 2, builderConflictsFn);
        addFn(engine, proto, "parse", 1, builderParseFn);
        addFn(engine, proto, "usage", 0, builderUsageFn);
    }

    if (zrun_define_global(engine, "ParseArgs", 9, ctor) != 0) return -1;

    const os_val = zrun_get_global(engine, "os", 2);
    if (zrun_val_is_object(os_val)) {
        const ap = zrun_new_object(engine);
        setProp(engine, ap, "simple", simple_fn);
        setProp(engine, os_val, "argsParser", ap);
    }
    return 0;
}
