const std = @import("std");

const clap = @import("clap");

const args = @import("args.zig");
const help = @import("help.zig");
const types = @import("types.zig");

pub fn command(io: std.Io, gpa: std.mem.Allocator, env_map: *std.process.Environ.Map, iter: *std.process.Args.Iterator) !void {
    var diag = clap.Diagnostic{};
    var res = clap.parseEx(clap.Help, &args.check_params, args.check_parsers, iter, .{
        .diagnostic = &diag,
        .allocator = gpa,
    }) catch |err| {
        // Report useful error and exit.
        try diag.reportToFile(io, .stderr(), err);
        return err;
    };
    defer res.deinit();

    if (res.args.help != 0) {
        try help.check(io, .stdout());
        std.process.exit(0);
    }

    const a = res.positionals[0] orelse return error.MissingArg1;
    const b = res.positionals[1] orelse return error.MissingArg2;

    const result = types.Result{ .help = false, .path = a, .name = b, .command = types.Command.check };

    try run(io, gpa, result, env_map);
}

fn run(io: std.Io, allocator: std.mem.Allocator, data: types.Result, env_map: *std.process.Environ.Map) !void {
    try exit_if_running(io, allocator, data);
    const kube = read_kube_config(io, allocator, data) catch |err| switch (err) {
        error.NotFound => {
            std.debug.print("error 1: {}\n", .{err});
            return;
        },
        error.FileNotFound => {
            std.debug.print("error 1: {}\n", .{err});
            return;
        },
        else => return err,
    };
    defer kube.parsed.deinit();
    defer allocator.free(kube.json_data);

    const kube_config = kube.parsed.value;

    const user = get_user(kube_config, data.name) catch |err| switch (err) {
        error.NotFound => return,
    };

    if (none_user(kube_config, user)) {
        std.debug.print("This was a none user\n", .{});
        return error.NotImplemented;
    }

    const connected = try can_connect(io, allocator, data.path, env_map);

    try write_data(io, allocator, data, connected);
}

fn exit_if_running(io: std.Io, allocator: std.mem.Allocator, result: types.Result) !void {
    const seperator = " ";
    const total_len = result.path.len + result.name.len + seperator.len;
    const data = try allocator.alloc(u8, total_len);
    defer allocator.free(data);

    @memcpy(data[0..result.path.len], result.path);
    @memcpy(data[result.path.len .. result.path.len + seperator.len], seperator);
    @memcpy(data[result.path.len + seperator.len ..], result.name);
    // @memcpy(data[result.path.len + seperator.len ..], result.name);

    const resp = try findProcessLinux(io, allocator, data);
    if (resp) |process_list| {
        var list = process_list;
        defer {
            for (list.items) |i| {
                allocator.free(i.name);
                allocator.free(i.args);
            }
            list.deinit(allocator);
        }
        if (list.items.len > 1) {
            std.process.exit(0);
        }
    }
}

fn findProcessLinux(io: std.Io, allocator: std.mem.Allocator, target_args: []const u8) !?std.ArrayList(types.ProcessInfo) {
    const cwd = std.Io.Dir.cwd();
    // var proc_dir = try std.fs.openDirAbsolute("/proc", .{ .iterate = true });
    var proc_dir = try cwd.openDir(io, "/proc", .{ .iterate = true });
    defer proc_dir.close(io);

    var process_list: std.ArrayList(types.ProcessInfo) = .empty;
    defer {
        for (process_list.items) |i| i.deinit(allocator);
        process_list.deinit(allocator);
    }

    var iter = proc_dir.iterate();
    while (try iter.next(io)) |entry| {
        if (entry.kind != .directory) continue;

        // Check if directory name is numeric (PID)
        const pid = std.fmt.parseInt(u32, entry.name, 10) catch continue;

        // Read cmdline file
        const cmdline_path = try std.fmt.allocPrint(allocator, "/proc/{d}/cmdline", .{pid});
        defer allocator.free(cmdline_path);

        const cmdline_file = cwd.openFile(io, cmdline_path, .{}) catch continue;
        defer cmdline_file.close(io);

        const cmdline_data = cwd.readFileAlloc(io, cmdline_path, allocator, .limited(4096)) catch continue;
        defer allocator.free(cmdline_data);

        // Convert null-separated arguments to space-separated
        var args_list: std.ArrayList(u8) = .empty;
        defer args_list.deinit(allocator);

        for (cmdline_data, 0..) |byte, i| {
            if (byte == 0) {
                if (i < cmdline_data.len - 1) {
                    try args_list.append(allocator, ' ');
                }
            } else {
                try args_list.append(allocator, byte);
            }
        }

        const args_str = try args_list.toOwnedSlice(allocator);
        defer allocator.free(args_str);

        // Check if target arguments are contained in process arguments
        if (std.mem.indexOf(u8, args_str, target_args)) |_| {
            // Get process name from comm file
            const comm_path = try std.fmt.allocPrint(allocator, "/proc/{d}/comm", .{pid});
            defer allocator.free(comm_path);

            const comm_file = cwd.openFile(io, comm_path, .{}) catch continue;
            defer comm_file.close(io);

            const comm_data = cwd.readFileAlloc(io, comm_path, allocator, .limited(256)) catch continue;
            defer allocator.free(comm_data);

            // Remove trailing newline
            const name = if (comm_data.len > 0 and comm_data[comm_data.len - 1] == '\n')
                comm_data[0 .. comm_data.len - 1]
            else
                comm_data;

            const cp_name = try allocator.alloc(u8, name.len);
            const cp_args = try allocator.alloc(u8, args_str.len);
            @memcpy(cp_name, name);
            @memcpy(cp_args, args_str);

            try process_list.append(allocator, types.ProcessInfo{ .pid = pid, .name = cp_name, .args = cp_args });
        }
    }

    return process_list;
}

fn read_kube_config(io: std.Io, allocator: std.mem.Allocator, data: types.Result) !struct { parsed: std.json.Parsed(types.KubeConfig), json_data: []const u8 } {
    const cwd = std.Io.Dir.cwd();
    try cwd.access(io, data.path, .{});

    const json_data = convertYamlToJson(io, allocator, data.path) catch |err| {
        std.debug.print("Failed to convert YAML to JSON: {}\n", .{err});
        return err;
    };
    errdefer allocator.free(json_data);

    const parsed = std.json.parseFromSlice(types.KubeConfig, allocator, json_data, .{ .ignore_unknown_fields = true }) catch |err| switch (err) {
        std.json.ParseFromValueError.MissingField => return error.NotFound,
        else => return err,
    };
    return .{ .parsed = parsed, .json_data = json_data };
}

fn convertYamlToJson(io: std.Io, allocator: std.mem.Allocator, yaml_file_path: []const u8) ![]const u8 {
    const yq_args = [4][]const u8{ "yq", "eval", "-o=json", yaml_file_path };

    const result = std.process.run(allocator, io, .{
        .argv = &yq_args,
    }) catch |err| {
        std.debug.print("Failed to run yq: {}\n", .{err});
        return err;
    };
    errdefer allocator.free(result.stdout);
    defer allocator.free(result.stderr);

    if (result.term.exited != 0) {
        std.debug.print("yq command failed with exit code: {}\n", .{result.term.exited});
        std.debug.print("stderr: {s}\n", .{result.stderr});
        return error.YqCommandFailed;
    }
    return result.stdout;
}

fn none_user(kc: types.KubeConfig, user: []const u8) bool {
    if (kc.users) |users| {
        for (users) |u| {
            if (u.name) |name| {
                if (std.mem.eql(u8, name, user)) {
                    if (u.user == null) {
                        return true;
                    }
                }
            }
        }
    }
    return false;
}

fn can_connect(io: std.Io, allocator: std.mem.Allocator, path: []const u8, env_map: *std.process.Environ.Map) !bool {
    const argv = [4][]const u8{ "kubectl", "version", "-o", "json" };

    try env_map.put("KUBECONFIG", path);

    const home = env_map.get("HOME");

    const result = std.process.run(allocator, io, .{
        .argv = &argv,
        .cwd = if (home) |h| .{ .path = h } else .inherit,
        .environ_map = env_map,
    }) catch |err| {
        std.debug.print("Failed to run kubectl: {}\n", .{err});
        return err;
    };

    defer allocator.free(result.stdout);
    defer allocator.free(result.stderr);

    // std.debug.print("term: {}\nstderr: {s}\n stdout: {s}\n", .{ result.term, result.stderr, result.stdout });

    if (result.term.exited != 0) {
        return false;
    }

    return true;
}

fn write_data(io: std.Io, allocator: std.mem.Allocator, data: types.Result, connected: bool) !void {
    const tmp_dir = "/tmp/cluster_ping";
    const file = try get_file(io, tmp_dir);
    defer file.close(io);

    const file_size = try file.length(io);
    const contents = try allocator.alloc(u8, @intCast(file_size));
    defer allocator.free(contents);

    _ = try file.readPositionalAll(io, contents, 0);
    var split_contents = std.mem.splitSequence(u8, contents, "\n");
    const key = try std.mem.concat(allocator, u8, &.{ data.path, data.name });
    defer allocator.free(key);
    var next_data: std.ArrayList([]const u8) = .empty;
    defer next_data.deinit(allocator);

    const connected_u8: u8 = @intFromBool(connected);
    const time = std.Io.Timestamp.now(io, .real).toMilliseconds();
    var buf: [40]u8 = undefined;
    const connected_str = try std.fmt.bufPrint(&buf, "{}{}", .{ connected_u8, time });
    const value = try std.mem.concat(allocator, u8, &.{ key, connected_str });
    defer allocator.free(value);

    var not_found = true;
    while (split_contents.next()) |line| {
        if (std.mem.startsWith(u8, line, key)) {
            not_found = false;
            try next_data.append(allocator, value);
        } else {
            try next_data.append(allocator, line);
        }
    }
    if (not_found) {
        try next_data.append(allocator, value);
    }

    var write_offset: u64 = 0;
    for (next_data.items) |line| {
        if (line.len > 0) {
            try file.writePositionalAll(io, line, write_offset);
            write_offset += line.len;
            try file.writePositionalAll(io, "\n", write_offset);
            write_offset += 1;
        }
    }
    // Trim any leftover bytes if the new content is shorter than the old file.
    try file.setLength(io, write_offset);
}

fn get_file(io: std.Io, path: []const u8) !std.Io.File {
    const cwd = std.Io.Dir.cwd();
    return cwd.openFile(io, path, .{ .mode = .read_write }) catch |err|
        switch (err) {
            error.FileNotFound => {
                return try cwd.createFile(io, path, .{});
            },
            else => return err,
        };
}

fn get_user(kc: types.KubeConfig, cluster: []const u8) ![]const u8 {
    var user: []const u8 = "";
    var c_cluster: []const u8 = "";
    if (kc.contexts) |contexts| {
        for (contexts) |context| {
            if (context.name) |name| {
                if (std.mem.eql(u8, name, cluster)) {
                    if (context.context) |c| {
                        if (c.cluster) |cluster_| {
                            if (cluster_.len == 0) {
                                return error.NotFound;
                            }
                            c_cluster = cluster_;
                        }
                        if (c.user) |u| {
                            user = u;
                        }
                        break;
                    }
                }
            }
        }
    }
    if (kc.clusters) |clusters| {
        for (clusters) |c| {
            if (c.name) |name| {
                if (std.mem.eql(u8, name, c_cluster)) {
                    return user;
                }
            }
        }
    }

    return error.NotFound;
}
