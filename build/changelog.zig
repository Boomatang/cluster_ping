const std = @import("std");

const Otps = struct { version: []const u8 };

pub fn addChangelogSteps(b: *std.Build, data: Otps) void {
    addAdd(b);
    addBatch(b, data);
    addMerge(b);
}

fn addAdd(b: *std.Build) void {
    // change log configuration using changie
    const changie_bin = get_changie_bin(b) orelse return;

    // changie add
    const changie_add_cmd = b.step("changelog:add", "Add changelog fragment");
    const changie_add = std.Build.Step.Run.create(b, "run changie");
    changie_add.addFileArg(changie_bin);
    changie_add.addArg("new");
    changie_add_cmd.dependOn(&changie_add.step);
}

fn addBatch(b: *std.Build, data: Otps) void {
    const changie_bin = get_changie_bin(b) orelse return;
    // changie batch
    const changie_batch_cmd = b.step("changelog:batch", "Batch changelog fragments");
    const changie_batch = std.Build.Step.Run.create(b, "run changie");
    changie_batch.addFileArg(changie_bin);
    changie_batch.addArg("batch");
    changie_batch.addArg(data.version);
    changie_batch_cmd.dependOn(&changie_batch.step);
}

fn addMerge(b: *std.Build) void {
    const changie_bin = get_changie_bin(b) orelse return;
    // changie merge
    const changie_merge_cmd = b.step("changelog:merge", "Merge changelog batchs");
    const changie_merge = std.Build.Step.Run.create(b, "run changie");
    changie_merge.addFileArg(changie_bin);
    changie_merge.addArg("merge");
    changie_merge_cmd.dependOn(&changie_merge.step);
}

fn get_changie_bin(b: *std.Build) ?std.Build.LazyPath {
    const host = b.graph.host.result;
    const name = switch (host.os.tag) {
        .linux => switch (host.cpu.arch) {
            .x86_64 => "changie_linux_amd64",
            .aarch64 => "changie_linux_arm64",
            else => @panic("unsupported cpu arch"),
        },
        .macos => switch (host.cpu.arch) {
            .x86_64 => "changie_darwin_amd64",
            .aarch64 => "changie_darwin_arm64",
            else => @panic("unsupported cpu arch"),
        },
        else => @panic("unsupported os"),
    };

    if (b.lazyDependency(name, .{})) |dep| {
        return dep.path("changie");
    } else {
        return null;
    }
}
