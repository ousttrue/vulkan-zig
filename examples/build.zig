const std = @import("std");

const vkgen = @import("vulkan_zig");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const maybe_override_registry = b.option([]const u8, "override-registry", "Override the path to the Vulkan registry used for the examples");
    const use_zig_shaders = b.option(bool, "zig-shader", "Use Zig shaders instead of GLSL") orelse false;

    const registry = b.dependency("vulkan_headers", .{}).path("registry/vk.xml");
    const registry_install = b.addInstallFile(registry, "vk.xml");
    b.getInstallStep().dependOn(&registry_install.step);

    const triangle_exe = b.addExecutable(.{
        .name = "triangle",
        .root_source_file = b.path("triangle.zig"),
        .target = target,
        .link_libc = true,
        .optimize = optimize,
    });
    b.installArtifact(triangle_exe);
    // triangle_exe.linkSystemLibrary("glfw");
    link_glfw(b, triangle_exe);

    const registry_path: std.Build.LazyPath = if (maybe_override_registry) |override_registry|
        .{ .cwd_relative = override_registry }
    else
        registry;

    const vulkan = b.dependency("vulkan_zig", .{
        .registry = registry_path,
    }).module("vulkan-zig");

    triangle_exe.root_module.addImport("vulkan", vulkan);

    if (use_zig_shaders) {
        const spirv_target = b.resolveTargetQuery(.{
            .cpu_arch = .spirv64,
            .os_tag = .vulkan,
            .cpu_model = .{ .explicit = &std.Target.spirv.cpu.vulkan_v1_2 },
            .cpu_features_add = std.Target.spirv.featureSet(&.{.int64}),
            .ofmt = .spirv,
        });

        const vert_spv = b.addObject(.{
            .name = "vertex_shader",
            .root_source_file = b.path("shaders/vertex.zig"),
            .target = spirv_target,
            .use_llvm = false,
        });
        triangle_exe.root_module.addAnonymousImport(
            "vertex_shader",
            .{ .root_source_file = vert_spv.getEmittedBin() },
        );

        const frag_spv = b.addObject(.{
            .name = "fragment_shader",
            .root_source_file = b.path("shaders/fragment.zig"),
            .target = spirv_target,
            .use_llvm = false,
        });
        triangle_exe.root_module.addAnonymousImport(
            "fragment_shader",
            .{ .root_source_file = frag_spv.getEmittedBin() },
        );
    } else {
        const vert_cmd = b.addSystemCommand(&.{
            "glslc",
            "--target-env=vulkan1.2",
            "-o",
        });
        const vert_spv = vert_cmd.addOutputFileArg("vert.spv");
        vert_cmd.addFileArg(b.path("shaders/triangle.vert"));
        triangle_exe.root_module.addAnonymousImport("vertex_shader", .{
            .root_source_file = vert_spv,
        });

        const frag_cmd = b.addSystemCommand(&.{
            "glslc",
            "--target-env=vulkan1.2",
            "-o",
        });
        const frag_spv = frag_cmd.addOutputFileArg("frag.spv");
        frag_cmd.addFileArg(b.path("shaders/triangle.frag"));
        triangle_exe.root_module.addAnonymousImport("fragment_shader", .{
            .root_source_file = frag_spv,
        });
    }

    const triangle_run_cmd = b.addRunArtifact(triangle_exe);
    triangle_run_cmd.step.dependOn(b.getInstallStep());

    const triangle_run_step = b.step("run-triangle", "Run the triangle example");
    triangle_run_step.dependOn(&triangle_run_cmd.step);
}

const GLFW_SRCS = [_][]const u8{
    "context.c",
    "egl_context.c",
    "init.c",
    "input.c",
    "monitor.c",
    "null_init.c",
    "null_joystick.c",
    "null_monitor.c",
    "null_window.c",
    "osmesa_context.c",
    "platform.c",
    "vulkan.c",
    "window.c",
};

const GLFW_SRCS_WINDOWS = [_][]const u8{
    "wgl_context.c",
    "win32_init.c",
    "win32_joystick.c",
    "win32_module.c",
    "win32_monitor.c",
    "win32_thread.c",
    "win32_time.c",
    "win32_window.c",
};

const GLFW_LIBS_WINDOWS = [_][]const u8{
    "gdi32",
    "user32",
};

fn link_glfw(b: *std.Build, exe: *std.Build.Step.Compile) void {
    const glfw_dep = b.dependency("glfw", .{});
    exe.addIncludePath(glfw_dep.path("include"));
    exe.addCSourceFiles(.{
        .root = glfw_dep.path("src"),
        .files = &(GLFW_SRCS ++ GLFW_SRCS_WINDOWS),
        .flags = &.{
            "-D_GLFW_WIN32",
        },
    });
    for (GLFW_LIBS_WINDOWS) |lib| {
        exe.linkSystemLibrary(lib);
    }
}

fn cmake_openxr(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    openxr_dep: *std.Build.Dependency,
) struct {
    step: *std.Build.Step,
    name: []const u8,
    bin: std.Build.LazyPath,
    lib: std.Build.LazyPath,
} {
    _ = target;

    const cmake_configure = b.addSystemCommand(&.{
        "cmake",
        // "--fresh",
        "-G",
        "Ninja",
        "-DCMAKE_POLICY_VERSION_MINIMUM=3.10",
        "-DCMAKE_BUILD_TYPE=Release",
        "-DDYNAMIC_LOADER=ON",
    });
    cmake_configure.setName("cmake configure");
    // -S source
    cmake_configure.addArg("-S");
    cmake_configure.addDirectoryArg(openxr_dep.path(""));
    // -B build
    cmake_configure.addArg("-B");
    const build_dir = cmake_configure.addOutputDirectoryArg("build");

    // zig cc toolchain
    cmake_configure.addArg("--toolchain");
    cmake_configure.addFileArg(b.dependency("zig_cross", .{}).path("x86_64-windows-gnu.cmake"));

    const cmake_build = b.addSystemCommand(&.{
        "cmake",
    });
    cmake_build.setName("cmake build");
    cmake_build.step.dependOn(&cmake_configure.step);
    // --build build
    cmake_build.addArg("--build");
    cmake_build.addDirectoryArg(build_dir);
    cmake_build.addArgs(&.{
        "--config",
        if (optimize == .Debug) "Debug" else "Release",
        // "--clean-first",
    });

    // cmake output
    const lib = build_dir.path(b, "src/loader/libopenxr_loader.dll.a");
    const bin = build_dir.path(b, "src/loader/libopenxr_loader.dll");

    return .{
        .step = &cmake_build.step,
        .name = "openxr_loader.dll",
        .bin = bin,
        .lib = lib,
    };
}
