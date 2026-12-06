const std = @import("std");

const ReleaseTarget = struct {
    os_tag: std.Target.Os.Tag,
    arch: std.Target.Cpu.Arch,
    os_name: []const u8,
    arch_name: []const u8,
};

const ReleaseFile = struct {
    src: []const u8,
    name: []const u8,
};

const Otps = struct { version: []const u8, name: []const u8 };

pub fn addSteps(b: *std.Build, data: Otps) void {
    addRelease(b, data);
}

fn addRelease(b: *std.Build, data: Otps) void {
    // Multi Build System
    const release_step = b.step("release:build", "Build release archives");
    const release_targets = [_]ReleaseTarget{
        .{ .os_tag = .linux, .arch = .x86_64, .os_name = "linux", .arch_name = "amd64" },
        .{ .os_tag = .linux, .arch = .aarch64, .os_name = "linux", .arch_name = "arm64" },
        .{ .os_tag = .macos, .arch = .x86_64, .os_name = "darwin", .arch_name = "amd64" },
        .{ .os_tag = .macos, .arch = .aarch64, .os_name = "darwin", .arch_name = "arm64" },
    };
    const release_files = [_]ReleaseFile{
        .{ .src = ".", .name = "README.md" },
        .{ .src = ".", .name = "CHANGELOG.md" },
    };

    for (release_targets) |release_target| {
        const step = process_target(b, release_target, &release_files, data);
        release_step.dependOn(step);
    }
}

fn process_target(b: *std.Build, target: ReleaseTarget, files: []const ReleaseFile, data: Otps) *std.Build.Step {
    const group_step = b.step(
        b.fmt("release:package_{s}-{s}", .{ target.os_name, target.arch_name }),
        "creates archive for build target",
    );

    const options = b.addOptions();
    options.addOption([]const u8, "name", data.name);
    options.addOption([]const u8, "version", data.version);

    const exe = b.addExecutable(.{
        .name = data.name,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = b.resolveTargetQuery(.{ .cpu_arch = target.arch, .os_tag = target.os_tag }),
            .optimize = .ReleaseSmall,
        }),
    });
    exe.root_module.addOptions("build_options", options);

    const clap = b.dependency("clap", .{});
    exe.root_module.addImport("clap", clap.module("clap"));

    const root = "zig-out/dist";
    std.Io.Dir.cwd().createDirPath(b.graph.io, root) catch unreachable;
    const archive = b.fmt("{s}/{s}-{s}-{s}.tar", .{ root, data.name, target.os_name, target.arch_name });

    const tar_setup = b.addSystemCommand(&.{ "tar", "-cf" });
    tar_setup.addArg(archive);
    tar_setup.addArg("--files-from=/dev/null");
    tar_setup.setName("create empty archive");

    const tar_exe_file = b.addSystemCommand(&.{ "tar", "-rf", archive, "-C" });
    tar_exe_file.addFileArg(exe.getEmittedBinDirectory());
    tar_exe_file.addArg(exe.name);
    tar_exe_file.setName(b.fmt("add binary {s}", .{exe.name}));
    tar_exe_file.step.dependOn(&tar_setup.step);

    const gzip_exe = b.addSystemCommand(&.{ "gzip", "-f", archive });
    gzip_exe.setName("gzip archive");
    gzip_exe.step.dependOn(&tar_exe_file.step);

    for (files) |file| {
        const tar_file_include = b.addSystemCommand(&.{ "tar", "-rf", archive, "-C", file.src, file.name });
        tar_file_include.setName(b.fmt("add {s}/{s} to archive", .{ file.src, file.name }));
        tar_file_include.step.dependOn(&tar_setup.step);
        gzip_exe.step.dependOn(&tar_file_include.step);
    }

    group_step.dependOn(&gzip_exe.step);
    return group_step;
}
