const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const zargs_module = b.addModule("zargs", .{
        .root_source_file = b.path("src/zargs.zig"),
        .target = target,
        .optimize = optimize,
    });

    const docs = b.addObject(.{
        .name = "zargs",
        .root_module = zargs_module,
    });
    const install_docs = b.addInstallDirectory(.{
        .source_dir = docs.getEmittedDocs(),
        .install_dir = .prefix,
        .install_subdir = "docs",
    });
    const docs_step = b.step("docs", "Generate native Zig API documentation in zig-out/docs");
    docs_step.dependOn(&install_docs.step);

    const test_step = b.step("test", "Run all tests");

    const test_files = [_][]const u8{
        "tests/simple_test.zig",
        "tests/builder_test.zig",
        "tests/declarative_test.zig",
        "tests/schema_test.zig",
        "tests/commands_test.zig",
    };

    inline for (test_files) |test_file| {
        const unit_tests = b.addTest(.{
            .root_module = b.createModule(.{
                .root_source_file = b.path(test_file),
                .target = target,
                .optimize = optimize,
            }),
        });
        unit_tests.root_module.addImport("zargs", zargs_module);
        const run_unit_tests = b.addRunArtifact(unit_tests);
        test_step.dependOn(&run_unit_tests.step);
    }

    // Standalone C-ABI v1 library (`zig build lib -Doptimize=ReleaseFast`):
    const LibLinkage = enum { static, dynamic, both };
    const lib_linkage = b.option(LibLinkage, "linkage", "Library linkage for `zig build lib`: static (default), dynamic, or both") orelse .static;
    const strip_lib = optimize != .debug;

    const c_api_static_mod = b.createModule(.{
        .root_source_file = b.path("src/c_api.zig"),
        .target = target,
        .optimize = optimize,
        .strip = strip_lib,
        .pic = true,
    });
    const static_lib = b.addLibrary(.{
        .name = "zargs",
        .root_module = c_api_static_mod,
        .linkage = .static,
    });

    const lib_step = b.step("lib", "Build standalone C-ABI v1 libzargs (.a default, or -Dlinkage=dynamic|both) + include/zargs.h");
    {
        const install_header = b.addInstallFileWithDir(b.path("include/zargs.h"), .header, "zargs.h");
        lib_step.dependOn(&install_header.step);

        if (lib_linkage == .static or lib_linkage == .both) {
            const install_static = b.addInstallArtifact(static_lib, .{});
            lib_step.dependOn(&install_static.step);
        }

        if (lib_linkage == .dynamic or lib_linkage == .both) {
            const c_api_dyn_mod = b.createModule(.{
                .root_source_file = b.path("src/c_api.zig"),
                .target = target,
                .optimize = optimize,
                .strip = strip_lib,
                .pic = true,
                .link_libc = true,
            });
            const shared_lib = b.addLibrary(.{
                .name = "zargs",
                .root_module = c_api_dyn_mod,
                .linkage = .dynamic,
            });
            const install_shared = b.addInstallArtifact(shared_lib, .{});
            lib_step.dependOn(&install_shared.step);
        }
    }

    // C11 C-ABI test suite (`zig build test-c` and included in `zig build test`):
    const test_c_step = b.step("test-c", "Compile and run C11 C-ABI tests against libzargs.a");
    {
        const c_test_mod = b.createModule(.{
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        c_test_mod.addIncludePath(b.path("include"));
        c_test_mod.addCSourceFile(.{
            .file = b.path("tests/c_abi_test.c"),
            .flags = &.{ "-std=c11", "-Wall", "-Wextra", "-Wpedantic", "-Werror" },
        });
        c_test_mod.linkLibrary(static_lib);
        const c_test_exe = b.addExecutable(.{
            .name = "zargs_c_abi_test",
            .root_module = c_test_mod,
        });
        const run_c_test = b.addRunArtifact(c_test_exe);
        test_c_step.dependOn(&run_c_test.step);
        test_step.dependOn(&run_c_test.step);
    }

    b.default_step = test_step;
}
