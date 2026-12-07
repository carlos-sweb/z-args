//! Tests for `zargs.Schema` (runtime declarative tier), zero-copy slice APIs
//! (`Simple.SliceParser`, `Builder.parseSlice`, `Declarative.parseStructSlice`,
//! `Commands.resolveSlice` / `resolveSliceWithPath` / `dispatchSliceWithCtx`),
//! diagnostics enrichment, and OOM-injection safety (`checkAllAllocationFailures`).
const std = @import("std");
const testing = std.testing;
const zargs = @import("zargs");
const Schema = zargs.Schema;
const Simple = zargs.Simple;
const Builder = zargs.Builder;
const Declarative = zargs.Declarative;
const Commands = zargs.Commands;

const sample_schema = Schema.Schema{
    .banner = "Usage: myapp [options] <input> [extra...]",
    .flags = &.{
        .{ .name = "verbose", .short = 'v', .value_type = .boolean, .default = .{ .boolean = false }, .help = "Verbose mode" },
        .{ .name = "color", .short = 'c', .value_type = .boolean, .default = .{ .boolean = true }, .help = "Color output" },
        .{ .name = "dryRun", .value_type = .boolean, .default = .{ .boolean = false }, .help = "Dry run" },
        .{ .name = "retries", .short = 'r', .value_type = .int, .default = .{ .int = 3 }, .help = "Retry count" },
        .{ .name = "rate", .value_type = .float, .default = .{ .float = 1.5 }, .help = "Sample rate" },
        .{ .name = "mode", .value_type = .@"enum", .choices = &.{ "fast", "slow" }, .default = .{ .string = "fast" }, .help = "Run mode" },
        .{ .name = "output", .short = 'o', .value_type = .string, .required = true, .value_name = "FILE", .help = "Output file" },
        .{ .name = "tag", .short = 't', .value_type = .string, .multiple = true, .help = "Tag (repeatable)" },
        .{ .name = "quiet", .short = 'q', .value_type = .boolean, .default = .{ .boolean = false }, .help = "Quiet mode" },
    },
    .positionals = &.{
        .{ .name = "input", .value_type = .string, .required = true, .help = "Input file" },
        .{ .name = "extra", .value_type = .string, .rest = true, .help = "Extra files" },
    },
    .requires = &.{.{ .a = "dryRun", .b = "verbose" }},
    .conflicts = &.{.{ .a = "quiet", .b = "verbose" }},
};

test "Schema.parseSlice: full types, auto-kebab, --no-flag, multiple, positionals & rest" {
    const allocator = testing.allocator;
    const args = [_][]const u8{
        "-v",
        "--no-color",
        "--dry-run",
        "-r",
        "7",
        "--rate=2.25",
        "--mode",
        "slow",
        "-oout.txt",
        "-t",
        "alpha",
        "--tag=beta",
        "main.txt",
        "e1",
        "e2",
    };

    var res = try Schema.parseSlice(sample_schema, allocator, &args, null);
    defer res.deinit(allocator);

    try testing.expectEqual(true, res.get("verbose").?.boolean);
    try testing.expectEqual(false, res.get("color").?.boolean);
    try testing.expectEqual(true, res.get("dryRun").?.boolean);
    try testing.expectEqual(@as(i64, 7), res.get("retries").?.int);
    try testing.expectEqual(@as(f64, 2.25), res.get("rate").?.float);
    try testing.expectEqualStrings("slow", res.get("mode").?.string);
    try testing.expectEqualStrings("out.txt", res.get("output").?.string);

    const tags = res.get("tag").?.list;
    try testing.expectEqual(@as(usize, 2), tags.len);
    try testing.expectEqualStrings("alpha", tags[0].string);
    try testing.expectEqualStrings("beta", tags[1].string);

    try testing.expectEqualStrings("main.txt", res.getPositional("input").?.string);
    const extra = res.getPositional("extra").?.list;
    try testing.expectEqual(@as(usize, 2), extra.len);
    try testing.expectEqualStrings("e1", extra[0].string);
    try testing.expectEqualStrings("e2", extra[1].string);
    try testing.expectEqual(@as(usize, 3), res.raw_positionals.items.len);
}

test "Schema.parseSlice: required, enum/int/float validation, requires/conflicts diagnostics" {
    const allocator = testing.allocator;
    var diag: Schema.Diagnostics = .{};

    // Missing required flag
    const missing_flag = [_][]const u8{"in.txt"};
    try testing.expectError(error.MissingRequiredFlag, Schema.parseSlice(sample_schema, allocator, &missing_flag, &diag));
    try testing.expectEqualStrings("output", diag.field.?);

    // Missing required positional
    const missing_pos = [_][]const u8{ "-o", "out.txt" };
    try testing.expectError(error.MissingRequiredPositional, Schema.parseSlice(sample_schema, allocator, &missing_pos, &diag));
    try testing.expectEqualStrings("input", diag.field.?);

    // Invalid int
    const bad_int = [_][]const u8{ "-o", "out.txt", "-r", "nope", "in.txt" };
    try testing.expectError(error.InvalidValue, Schema.parseSlice(sample_schema, allocator, &bad_int, &diag));
    try testing.expectEqualStrings("retries", diag.field.?);
    try testing.expectEqualStrings("nope", diag.raw.?);

    // Non-finite float rejected
    const bad_float = [_][]const u8{ "-o", "out.txt", "--rate=nan", "in.txt" };
    try testing.expectError(error.InvalidValue, Schema.parseSlice(sample_schema, allocator, &bad_float, &diag));
    try testing.expectEqualStrings("rate", diag.field.?);

    // Invalid enum choice
    const bad_enum = [_][]const u8{ "-o", "out.txt", "--mode=turbo", "in.txt" };
    try testing.expectError(error.InvalidValue, Schema.parseSlice(sample_schema, allocator, &bad_enum, &diag));
    try testing.expectEqualStrings("mode", diag.field.?);

    // Requires violated (with `related`)
    const bad_req = [_][]const u8{ "-o", "out.txt", "--dry-run", "in.txt" };
    try testing.expectError(error.MissingRequirement, Schema.parseSlice(sample_schema, allocator, &bad_req, &diag));
    try testing.expectEqualStrings("dryRun", diag.field.?);
    try testing.expectEqualStrings("verbose", diag.related.?);

    // Conflicts violated (with `related`)
    const bad_conf = [_][]const u8{ "-o", "out.txt", "-qv", "in.txt" };
    try testing.expectError(error.ConflictingOptions, Schema.parseSlice(sample_schema, allocator, &bad_conf, &diag));
    try testing.expectEqualStrings("quiet", diag.field.?);
    try testing.expectEqualStrings("verbose", diag.related.?);
}

test "Schema.parseSlice: stop_at_first_positional passes subsequent flags as positionals" {
    const allocator = testing.allocator;
    const runner_schema = Schema.Schema{
        .stop_at_first_positional = true,
        .flags = &.{
            .{ .name = "verbose", .short = 'v', .value_type = .boolean },
        },
        .positionals = &.{
            .{ .name = "script", .value_type = .string, .required = true },
            .{ .name = "scriptArgs", .value_type = .string, .rest = true },
        },
    };
    const args = [_][]const u8{ "-v", "app.js", "--unknown", "-h" };
    var res = try Schema.parseSlice(runner_schema, allocator, &args, null);
    defer res.deinit(allocator);

    try testing.expectEqual(true, res.get("verbose").?.boolean);
    try testing.expectEqualStrings("app.js", res.getPositional("script").?.string);
    const sargs = res.getPositional("scriptArgs").?.list;
    try testing.expectEqual(@as(usize, 2), sargs.len);
    try testing.expectEqualStrings("--unknown", sargs[0].string);
    try testing.expectEqualStrings("-h", sargs[1].string);
}

test "Schema.parseSlice: rejects invalid schemas cleanly" {
    const allocator = testing.allocator;

    // Enum without choices
    const no_choices = Schema.Schema{
        .flags = &.{.{ .name = "mode", .value_type = .@"enum" }},
    };
    try testing.expectError(error.InvalidSchema, Schema.parseSlice(no_choices, allocator, &.{}, null));

    // Required positional after optional
    const bad_pos_order = Schema.Schema{
        .positionals = &.{
            .{ .name = "opt", .required = false },
            .{ .name = "req", .required = true },
        },
    };
    try testing.expectError(error.InvalidSchema, Schema.parseSlice(bad_pos_order, allocator, &.{}, null));

    // Rest not last
    const bad_rest = Schema.Schema{
        .positionals = &.{
            .{ .name = "r", .rest = true },
            .{ .name = "after" },
        },
    };
    try testing.expectError(error.InvalidSchema, Schema.parseSlice(bad_rest, allocator, &.{}, null));
}

test "Schema.usageAlloc formats banner, flags, choices, required, and positionals" {
    const allocator = testing.allocator;
    const usage = try Schema.usageAlloc(sample_schema, allocator);
    defer allocator.free(usage);

    try testing.expect(std.mem.indexOf(u8, usage, "Usage: myapp [options] <input> [extra...]") != null);
    try testing.expect(std.mem.indexOf(u8, usage, "--dry-run") != null);
    try testing.expect(std.mem.indexOf(u8, usage, "-o, --output <FILE>") != null);
    try testing.expect(std.mem.indexOf(u8, usage, "(required)") != null);
    try testing.expect(std.mem.indexOf(u8, usage, "[fast|slow]") != null);
    try testing.expect(std.mem.indexOf(u8, usage, "<input>") != null);
    try testing.expect(std.mem.indexOf(u8, usage, "[extra...]") != null);
}

test "Simple.SliceParser, Builder.parseSlice, Declarative.parseStructSlice, Commands.resolveSliceWithPath" {
    const allocator = testing.allocator;

    // Simple.SliceParser
    const s_args = [_][]const u8{ "-v", "--out=x", "pos" };
    const s_specs = [_]Simple.OptionSpec{
        .{ .short = 'v', .long = "verbose", .kind = .flag },
        .{ .long = "out", .kind = .value },
    };
    var sp = Simple.SliceParser.init(&s_args, &s_specs);
    try testing.expect(sp.next() == .flag);
    try testing.expectEqualStrings("x", sp.next().option.value);
    try testing.expectEqualStrings("pos", sp.next().positional);
    try testing.expect(sp.next() == .end);

    // Builder.parseSlice + stop_at_first_positional + related diagnostic
    var bp = Builder.Parser.init(allocator);
    defer bp.deinit();
    try bp.addFlag(.{ .name = "v", .short = 'v', .long = "verbose" });
    try bp.addFlag(.{ .name = "q", .short = 'q', .long = "quiet" });
    try bp.conflicts("q", "v");
    bp.setStopAtPositional(true);
    const b_args = [_][]const u8{ "-v", "file.js", "--not-for-builder" };
    var bres = try bp.parseSlice(allocator, &b_args, null);
    defer bres.deinit(allocator);
    try testing.expect(bres.flag("v"));
    try testing.expectEqual(@as(usize, 2), bres.positionals.items.len);
    try testing.expectEqualStrings("--not-for-builder", bres.positionals.items[1]);

    var bdiag: Builder.Diagnostics = .{};
    const b_conf = [_][]const u8{ "-q", "-v" };
    try testing.expectError(error.ConflictingOptions, bp.parseSlice(allocator, &b_conf, &bdiag));
    try testing.expectEqualStrings("q", bdiag.name.?);
    try testing.expectEqualStrings("v", bdiag.related.?);

    // Declarative.parseStructSlice + TooManyPositionals raw diagnostic
    const MiniCli = struct {
        input: Declarative.Positional([]const u8, .{}),
    };
    const d_args = [_][]const u8{ "a", "overflow" };
    var ddiag: Declarative.Diagnostics = .{};
    try testing.expectError(error.TooManyPositionals, Declarative.parseStructSlice(MiniCli, allocator, &d_args, &ddiag));
    try testing.expectEqualStrings("overflow", ddiag.raw.?);

    // Commands.resolveSliceWithPath
    const sub = [_]Commands.Command{
        .{ .name = "add", .alias = "a", .user_data = 42 },
    };
    const root = Commands.Command{
        .name = "app",
        .children = &.{
            .{ .name = "remote", .alias = "r", .children = &sub },
        },
    };
    const c_args = [_][]const u8{ "r", "a", "origin", "https://example.com" };
    const cres = try Commands.resolveSliceWithPath(&root, allocator, &c_args);
    defer allocator.free(cres.path);
    try testing.expectEqual(@as(usize, 42), cres.command.user_data);
    try testing.expectEqual(@as(usize, 2), cres.path.len);
    try testing.expectEqualStrings("remote", cres.path[0]);
    try testing.expectEqualStrings("add", cres.path[1]);
    try testing.expectEqual(@as(usize, 2), cres.remaining.len);
}

fn exerciseOomAll(allocator: std.mem.Allocator) !void {
    const args = [_][]const u8{ "-v", "--dry-run", "-o", "out.txt", "-t", "a", "-t", "b", "in.txt", "x", "y" };
    var res = try Schema.parseSlice(sample_schema, allocator, &args, null);
    defer res.deinit(allocator);

    const u = try Schema.usageAlloc(sample_schema, allocator);
    defer allocator.free(u);

    var bp = Builder.Parser.init(allocator);
    defer bp.deinit();
    try bp.addFlag(.{ .name = "v", .short = 'v', .long = "verbose" });
    try bp.addOption(.{ .name = "o", .short = 'o', .long = "output" });
    const b_args = [_][]const u8{ "-v", "-o", "out.txt", "in.txt" };
    var bres = try bp.parseSlice(allocator, &b_args, null);
    defer bres.deinit(allocator);

    const bu = try bp.usageAlloc(allocator);
    defer allocator.free(bu);

    const sub = [_]Commands.Command{.{ .name = "add", .alias = "a" }};
    const root = Commands.Command{ .name = "app", .children = &.{.{ .name = "remote", .children = &sub }} };
    const c_args = [_][]const u8{ "remote", "a", "arg1" };
    const cres = try Commands.resolveSliceWithPath(&root, allocator, &c_args);
    defer allocator.free(cres.path);
}

test "OOM injection: Schema, Builder, and Commands survive every allocation failure" {
    try testing.checkAllAllocationFailures(testing.allocator, exerciseOomAll, .{});
}
