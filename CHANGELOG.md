# Changelog

## 0.2.0 — 2026-12-07

Backward-compatible expansion for dynamic hosts and runtime CLI schemas:

- **New `Schema` tier (`src/schema.zig`)**: runtime typed declarative parsing (`boolean`, `string`, `int`, `float`, `enum`, auto kebab-case, `--no-<flag>` negation, `multiple` repeatable options, ordered typed positionals + `rest`, `stop_at_first_positional`, `requires`/`conflicts`, `usageAlloc`, strict schema validation).
- **Zero-copy `[]const []const u8` slice entry points** across all tiers (`Simple.SliceParser`, `Builder.parseSlice`, `Declarative.parseStructSlice`, `Schema.parseSlice`, `Commands.resolveSlice` / `resolveSliceWithPath` / `dispatchSliceWithCtx`) — existing `[:0]const u8` APIs stay unchanged.
- **Pure `Commands` resolution & context dispatch**: `Commands.resolve`, `Commands.resolveSlice`, `Commands.resolveSliceWithPath`, `Commands.dispatchSliceWithCtx`, and `Command.user_data` for host bindings without global mutable state.
- **Diagnostics & hardening**: `Builder.setStopAtPositional`, `Diagnostics.related` on `requires`/`conflicts`, `Declarative.Diagnostics.raw` on `TooManyPositionals`, dead-code cleanup, and OOM-injection tests (`std.testing.checkAllAllocationFailures`).

## 0.1.0 — 2026-10-12

Initial release of the command-line parsing ladder:

- Simple: allocation-free POSIX/GNU option tokenization.
- Builder: runtime registration, usage generation, and requires/conflicts rules.
- Declarative: typed struct parsing, defaults, required fields, and rest collectors.
- Commands: static subcommand trees with aliases and leaf callbacks.
- Process argument collection shared by all tiers.

Requires Zig 0.17.0. Migrates array repetition to `@splat` and struct reflection
to `std.lang.Type.Struct` field name/type arrays. Public parsing APIs are unchanged.

Native API documentation is generated with `zig build docs` and published at
https://carlos-sweb.github.io/z-args/. CI runs the test suite in Debug, ReleaseSafe,
ReleaseFast, and ReleaseSmall before deploying the documentation.
