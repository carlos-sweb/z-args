//! `z-args`: a ladder of complexity for command-line argument parsing --
//! import only the tier your CLI actually needs. `Simple` (POSIX/GNU-style
//! flag tokenizer), `Builder` (imperative registration + auto-help +
//! cross-flag validation), `Declarative` (struct-as-source-of-truth,
//! comptime reflection), and `Schema` (runtime declarative typed parsing)
//! cover every parsing-complexity rung; `Commands` (subcommand tree) is the
//! orthogonal axis composing over any of them.
//!
//! Requires Zig 0.17.0. Run `zig build docs` to generate this reference.
//! Parsers consume arguments without the executable name. Strings borrow
//! their input storage; keep it alive while using parsed results.

/// Library version string (kept in sync with `build.zig.zon`).
pub const version = "0.4.0";

/// Allocation-free POSIX/GNU option tokenizer (`Parser` and `SliceParser`).
pub const Simple = @import("simple.zig");
/// Runtime option registration, usage text, and dependency/conflict checks.
pub const Builder = @import("builder.zig");
/// Typed comptime parsing from a struct of `Flag` and `Positional` fields.
pub const Declarative = @import("declarative.zig");
/// Runtime typed schema parsing (boolean/string/int/float/enum, multiple,
/// `--no-<flag>`, ordered positionals + rest, cross-flag rules, usage).
pub const Schema = @import("schema.zig");
/// Command trees with pure resolution (`resolve`/`resolveSliceWithPath`)
/// and callback dispatch (`dispatch`/`dispatchSliceWithCtx`).
pub const Commands = @import("commands.zig");
/// Collect process arguments after skipping the executable name.
/// Free the returned slice with the supplied allocator; strings are borrowed
/// from the process iterator. May return `error.OutOfMemory`.
pub const collectProcessArgs = @import("process.zig").collect;
