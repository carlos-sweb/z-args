//! z-run Plugin C-ABI v1 adapter for `z-args`.
//!
//! Exports `zrun_plugin_args_init(engine)` so any host linked against
//! `libzrun-core.a` can link `libzargs.a` and expose `ParseArgs.simple(argv, specs)`.
const std = @import("std");
const Simple = @import("simple.zig");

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
extern fn zrun_define_global(engine: *ZRunEngine, name_ptr: [*]const u8, name_len: usize, val: ZRunValue) callconv(.c) c_int;

extern fn zrun_val_bool(b: bool) callconv(.c) ZRunValue;
extern fn zrun_val_is_array(v: ZRunValue) callconv(.c) bool;
extern fn zrun_val_is_object(v: ZRunValue) callconv(.c) bool;
extern fn zrun_string_slice(v: ZRunValue, out_len: *usize) callconv(.c) ?[*]const u8;
extern fn zrun_new_string(engine: *ZRunEngine, ptr: [*]const u8, len: usize) callconv(.c) ZRunValue;
extern fn zrun_new_object(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_set_prop(engine: *ZRunEngine, obj: ZRunValue, key_ptr: [*]const u8, key_len: usize, val: ZRunValue) callconv(.c) c_int;
extern fn zrun_get_prop(engine: *ZRunEngine, obj: ZRunValue, key_ptr: [*]const u8, key_len: usize) callconv(.c) ZRunValue;
extern fn zrun_new_array(engine: *ZRunEngine) callconv(.c) ZRunValue;
extern fn zrun_array_len(arr: ZRunValue) callconv(.c) usize;
extern fn zrun_array_get(arr: ZRunValue, index: usize) callconv(.c) ZRunValue;
extern fn zrun_array_push(engine: *ZRunEngine, arr: ZRunValue, val: ZRunValue) callconv(.c) c_int;
extern fn zrun_throw_type_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;
extern fn zrun_throw_error(engine: *ZRunEngine, msg_ptr: [*]const u8, msg_len: usize) callconv(.c) ZRunValue;

inline fn asString(v: ZRunValue) ?[]const u8 {
    var len: usize = 0;
    const ptr = zrun_string_slice(v, &len) orelse return null;
    return ptr[0..len];
}

inline fn newStr(engine: *ZRunEngine, s: []const u8) ZRunValue {
    return zrun_new_string(engine, s.ptr, s.len);
}

fn parseSimpleFn(engine: *ZRunEngine, _: ?*anyopaque, _: ZRunValue, args: [*]const ZRunValue, argc: usize) callconv(.c) ZRunValue {
    if (argc < 2 or !zrun_val_is_array(args[0]) or !zrun_val_is_array(args[1])) {
        const msg = "ParseArgs.simple(argv, specs): expected two arrays";
        return zrun_throw_type_error(engine, msg.ptr, msg.len);
    }

    var arena = std.heap.ArenaAllocator.init(std.heap.smp_allocator);
    defer arena.deinit();
    const aa = arena.allocator();

    const argv_len = zrun_array_len(args[0]);
    const argv = aa.alloc([]const u8, argv_len) catch return zrun_throw_error(engine, "OOM", 3);
    for (0..argv_len) |i| {
        argv[i] = asString(zrun_array_get(args[0], i)) orelse "";
    }

    const specs_len = zrun_array_len(args[1]);
    const specs = aa.alloc(Simple.OptionSpec, specs_len) catch return zrun_throw_error(engine, "OOM", 3);
    for (0..specs_len) |i| {
        const item = zrun_array_get(args[1], i);
        var spec: Simple.OptionSpec = .{};
        if (zrun_val_is_object(item)) {
            if (asString(zrun_get_prop(engine, item, "short", 5))) |sh| {
                if (sh.len > 0) spec.short = sh[0];
            }
            if (asString(zrun_get_prop(engine, item, "long", 4))) |lg| {
                if (lg.len > 0) spec.long = lg;
            }
            if (asString(zrun_get_prop(engine, item, "kind", 4))) |kd| {
                if (std.mem.eql(u8, kd, "value")) spec.kind = .value;
            }
        }
        specs[i] = spec;
    }

    var parser = Simple.ParserOf([]const u8).init(argv, specs);
    const result = zrun_new_object(engine);
    const flags_obj = zrun_new_object(engine);
    const opts_obj = zrun_new_object(engine);
    const pos_arr = zrun_new_array(engine);
    const err_arr = zrun_new_array(engine);

    while (true) {
        switch (parser.next()) {
            .end => break,
            .flag => |f| {
                if (f.long) |lg| _ = zrun_set_prop(engine, flags_obj, lg.ptr, lg.len, zrun_val_bool(true));
                if (f.short) |sh| {
                    const ch = [_]u8{sh};
                    _ = zrun_set_prop(engine, flags_obj, &ch, 1, zrun_val_bool(true));
                }
            },
            .option => |o| {
                const v = newStr(engine, o.value);
                if (o.long) |lg| _ = zrun_set_prop(engine, opts_obj, lg.ptr, lg.len, v);
                if (o.short) |sh| {
                    const ch = [_]u8{sh};
                    _ = zrun_set_prop(engine, opts_obj, &ch, 1, v);
                }
            },
            .positional => |p| {
                _ = zrun_array_push(engine, pos_arr, newStr(engine, p));
            },
            .unknown_option => |u| {
                const name = u.long orelse if (u.short) |sh| &[_]u8{sh} else "?";
                _ = zrun_array_push(engine, err_arr, newStr(engine, name));
            },
            .missing_value => |m| {
                const name = m.long orelse if (m.short) |sh| &[_]u8{sh} else "?";
                _ = zrun_array_push(engine, err_arr, newStr(engine, name));
            },
            .unexpected_value => |u| {
                const name = u.long orelse if (u.short) |sh| &[_]u8{sh} else "?";
                _ = zrun_array_push(engine, err_arr, newStr(engine, name));
            },
        }
    }

    _ = zrun_set_prop(engine, result, "flags", 5, flags_obj);
    _ = zrun_set_prop(engine, result, "options", 7, opts_obj);
    _ = zrun_set_prop(engine, result, "positionals", 11, pos_arr);
    _ = zrun_set_prop(engine, result, "errors", 6, err_arr);
    return result;
}

/// Plugin entry point: registers `globalThis.ParseArgs` on `engine`.
pub export fn zrun_plugin_args_init(engine: *ZRunEngine) callconv(.c) c_int {
    if (zrun_abi_version() != 1) return -1;
    const obj = zrun_new_object(engine);
    const simple_fn = zrun_new_function(engine, "simple", 6, 2, parseSimpleFn, null);
    if (zrun_set_prop(engine, obj, "simple", 6, simple_fn) != 0) return 1;
    return zrun_define_global(engine, "ParseArgs", 9, obj);
}
