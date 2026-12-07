//! `Commands` tier: a subcommand tree. Unlike `Simple`/`Builder`/
//! `Declarative`/`Schema`, this is explicitly *not* a parsing-complexity rung
//! -- it's an orthogonal axis that composes over any of them as a leaf.
//!
//! Supports both static Zig command dispatch (`dispatch`, `dispatchWithCtx`)
//! and pure zero-allocation resolution (`resolve`, `resolveSlice`,
//! `resolveSliceWithPath`) so dynamic hosts (such as JS runtimes) can attach
//! arbitrary user callbacks and schemas to every command node.
const std = @import("std");

/// Leaf callback receiving remaining arguments and the dispatch allocator.
/// Its errors propagate unchanged from `dispatch`.
pub const Action = *const fn (allocator: std.mem.Allocator, args: []const [:0]const u8) anyerror!void;

/// Context-bearing callback for `dispatchWithCtx` / `dispatchSliceWithCtx`,
/// avoiding global mutable state in callers.
pub const CtxAction = *const fn (ctx: *anyopaque, allocator: std.mem.Allocator, args: []const []const u8) anyerror!void;

/// A command node borrowing its name, help, and child nodes.
pub const Command = struct {
    name: []const u8,
    /// A single alternate name for this subcommand.
    alias: ?[]const u8 = null,
    help: []const u8 = "",
    /// Nested subcommands. A node with children and no `action` is a pure
    /// branch; a node with an `action` and no children is a leaf; a node with
    /// both is allowed too.
    children: []const Command = &.{},
    action: ?Action = null,
    /// Optional opaque index/tag for dynamic host bindings (e.g. JS callback lookup).
    user_data: usize = 0,
};

/// Dispatch reached a node with no applicable child and no action.
pub const Error = error{MissingSubcommand};

/// Result of pure command resolution (`resolve` / `resolveSlice`), zero-allocation.
pub fn Resolved(comptime ArgSlice: type) type {
    return struct {
        command: *const Command,
        remaining: []const ArgSlice,
        depth: usize,
    };
}

/// Result of `resolveSliceWithPath`: includes the matched canonical command path
/// (excluding root) owned by the caller.
pub fn ResolvedWithPath(comptime ArgSlice: type) type {
    return struct {
        command: *const Command,
        remaining: []const ArgSlice,
        /// Canonical command names traversed below `root`. Free with `allocator.free(path)`.
        path: [][]const u8,
    };
}

/// Pure, allocation-free command-tree resolution over `[]const [:0]const u8`.
/// Walks `args[0]` against `root.children` (by `name` or `alias`) until `args`
/// is empty, `args[0]` starts with `-`, or no child matches.
pub fn resolve(root: *const Command, args: []const [:0]const u8) Resolved([:0]const u8) {
    return resolveGeneric([:0]const u8, root, args);
}

/// Pure, allocation-free command-tree resolution over `[]const []const u8`.
pub fn resolveSlice(root: *const Command, args: []const []const u8) Resolved([]const u8) {
    return resolveGeneric([]const u8, root, args);
}

fn resolveGeneric(comptime ArgSlice: type, root: *const Command, args: []const ArgSlice) Resolved(ArgSlice) {
    var cur = root;
    var rest = args;
    var depth: usize = 0;
    while (rest.len > 0) {
        const first: []const u8 = rest[0];
        if (first.len == 0 or first[0] == '-') break;
        var matched: ?*const Command = null;
        for (cur.children) |*child| {
            const name_matches = std.mem.eql(u8, child.name, first);
            const alias_matches = if (child.alias) |a| std.mem.eql(u8, a, first) else false;
            if (name_matches or alias_matches) {
                matched = child;
                break;
            }
        }
        if (matched) |child| {
            cur = child;
            rest = rest[1..];
            depth += 1;
        } else {
            break;
        }
    }
    return .{ .command = cur, .remaining = rest, .depth = depth };
}

/// Resolves `args` against `root` and collects the canonical traversed subcommand
/// names into an owned `path` slice (excluding `root.name`). Free `res.path` with `allocator`.
pub fn resolveSliceWithPath(root: *const Command, allocator: std.mem.Allocator, args: []const []const u8) std.mem.Allocator.Error!ResolvedWithPath([]const u8) {
    var path: std.ArrayList([]const u8) = .empty;
    errdefer path.deinit(allocator);

    var cur = root;
    var rest = args;
    while (rest.len > 0) {
        const first = rest[0];
        if (first.len == 0 or first[0] == '-') break;
        var matched: ?*const Command = null;
        for (cur.children) |*child| {
            const name_matches = std.mem.eql(u8, child.name, first);
            const alias_matches = if (child.alias) |a| std.mem.eql(u8, a, first) else false;
            if (name_matches or alias_matches) {
                matched = child;
                break;
            }
        }
        if (matched) |child| {
            try path.append(allocator, child.name);
            cur = child;
            rest = rest[1..];
        } else {
            break;
        }
    }

    return .{
        .command = cur,
        .remaining = rest,
        .path = try path.toOwnedSlice(allocator),
    };
}

/// Walks `args[0]` against `root.children`'s names/aliases and invokes the
/// matched node's `action`, or returns `Error.MissingSubcommand` if none.
pub fn dispatch(root: Command, allocator: std.mem.Allocator, args: []const [:0]const u8) anyerror!void {
    const res = resolve(&root, args);
    if (res.command.action) |action| return action(allocator, res.remaining);
    return Error.MissingSubcommand;
}

/// Walks `args` against `root` and invokes `on_match(ctx, res.command, allocator, res.remaining)`.
pub fn dispatchSliceWithCtx(
    root: *const Command,
    ctx: *anyopaque,
    allocator: std.mem.Allocator,
    args: []const []const u8,
    on_match: *const fn (ctx: *anyopaque, cmd: *const Command, allocator: std.mem.Allocator, remaining: []const []const u8) anyerror!void,
) anyerror!void {
    const res = resolveSlice(root, args);
    return on_match(ctx, res.command, allocator, res.remaining);
}

/// Lists `node`'s immediate children (name [, alias] + help), one per
/// line, under `banner` -- a summary for exactly this level, not the
/// whole tree. Caller-owned, freed by the caller.
/// Free with `allocator`; allocation failure returns `error.OutOfMemory`.
pub fn usageAlloc(node: Command, allocator: std.mem.Allocator, banner: []const u8) ![]u8 {
    var buf: std.ArrayList(u8) = .empty;
    errdefer buf.deinit(allocator);
    if (banner.len > 0) try buf.print(allocator, "{s}\n", .{banner});

    for (node.children) |child| {
        var label_buf: std.ArrayList(u8) = .empty;
        defer label_buf.deinit(allocator);
        try label_buf.appendSlice(allocator, child.name);
        if (child.alias) |a| try label_buf.print(allocator, ", {s}", .{a});
        try buf.print(allocator, "    {s:<20} {s}\n", .{ label_buf.items, child.help });
    }

    return buf.toOwnedSlice(allocator);
}
