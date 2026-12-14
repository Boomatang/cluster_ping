const std = @import("std");

const clap = @import("clap");

const args = @import("args.zig");
const help = @import("help.zig");
const types = @import("types.zig");

const FILEPATH = "/tmp/cluster_ping";

pub fn command(io: std.Io, gpa: std.mem.Allocator, iter: *std.process.Args.Iterator) !void {
    var diag = clap.Diagnostic{};
    var res = clap.parseEx(clap.Help, &args.validate_params, args.validate_parsers, iter, .{
        .diagnostic = &diag,
        .allocator = gpa,
    }) catch |err| {
        // Report useful error and exit.
        try diag.reportToFile(io, .stderr(), err);
        return err;
    };
    defer res.deinit();

    if (res.args.help != 0) {
        try help.validate(io, .stdout());
        std.process.exit(0);
    }

    const kubeconfig = res.positionals[0] orelse return error.MissingArg1;
    const context = res.positionals[1] orelse return error.MissingArg2;
    const timeframe = res.positionals[2] orelse 300;

    const result = types.Result{
        .help = false,
        .path = kubeconfig,
        .name = context,
        .command = types.Command.validate,
        .delay = timeframe,
    };

    try run(io, gpa, result);
}

fn run(io: std.Io, allocator: std.mem.Allocator, data: types.Result) !void {
    return action(io, allocator, std.Io.Dir.cwd(), FILEPATH, data);
}

fn action(
    io: std.Io,
    allocator: std.mem.Allocator,
    dir: std.Io.Dir,
    sub_path: []const u8,
    data: types.Result,
) !void {
    const file = dir.openFile(io, sub_path, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    defer file.close(io);
    const result = try find_entry(io, allocator, .{ .path = data.path, .name = data.name }, file);
    const delay = data.delay * 1000;

    if (result) |r| {
        var stdout_buf: [1024]u8 = undefined;
        var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buf);
        const stdout = &stdout_writer.interface;
        const time_unit = r.timestamp + delay;
        const now = std.Io.Timestamp.now(io, .real).toMilliseconds();
        const in_time = (now < time_unit);
        try stdout.print("connected={} recent={}\n", .{ r.connected, in_time });
        try stdout.flush(); // Don't forget to flush!
    }
}

fn find_entry(io: std.Io, allocator: std.mem.Allocator, data: struct { path: []const u8, name: []const u8 }, file: std.Io.File) !?struct { connected: bool, timestamp: i64 } {
    if (data.path.len == 0) return null;
    if (data.name.len == 0) return null;

    const file_size = try file.length(io);
    const contents = try allocator.alloc(u8, @intCast(file_size));
    defer allocator.free(contents);
    _ = try file.readPositionalAll(io, contents, 0);

    var split_contents = std.mem.splitSequence(u8, contents, "\n");
    const key = try std.mem.concat(allocator, u8, &.{ data.path, data.name });
    defer allocator.free(key);

    while (split_contents.next()) |line| {
        if (std.mem.startsWith(u8, line, key)) {
            const connected = line[key.len] != '0';
            const timestamp = try std.fmt.parseInt(i64, line[key.len + 1 ..], 10);
            return .{ .connected = connected, .timestamp = timestamp };
        }
    }
    return null;
}

test "find_entry returns null for empty path" {
    const result = try find_entry(
        std.testing.io,
        std.testing.allocator,
        .{ .path = "", .name = "kind-kind" },
        undefined,
    );
    try std.testing.expect(result == null);
}

test "find_entry returns null for empty name" {
    const result = try find_entry(
        std.testing.io,
        std.testing.allocator,
        .{ .path = "~/.kube/config", .name = "" },
        undefined,
    );
    try std.testing.expect(result == null);
}

test "find_entry returns null when both are empty" {
    const result = try find_entry(
        std.testing.io,
        std.testing.allocator,
        .{ .path = "", .name = "" },
        undefined,
    );
    try std.testing.expect(result == null);
}

test "action returns silently when the file does not exist" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();

    const data: types.Result = .{
        .path = "/some/path",
        .name = "node1",
        .delay = 5,
        .command = .validate,
        .help = false,
    };

    // The temp dir is empty, so this file can't exist.
    try action(std.testing.io, std.testing.allocator, tmp.dir, "cluster_ping", data);
}
