const std = @import("std");
const build_options = @import("build_options");
const clap = @import("clap");

const Command = enum {
    check,
    validate,
    not_valid,
    math,
};

const Result = struct {
    help: bool,
    path: []const u8,
    name: []const u8,
    command: Command,
    delay: u32 = 300,

    // Pretty print function for debugging
    pub fn prettyPrint(self: *const Result) void {
        std.debug.print("Result {{\n", .{});
        std.debug.print("  help: {}\n", .{self.help});
        std.debug.print("  path: \"{s}\"\n", .{self.path});
        std.debug.print("  name: \"{s}\"\n", .{self.name});
        std.debug.print("  command: \"{any}\"\n", .{self.command});
        std.debug.print("  delay: \"{d}\"\n", .{self.delay});

        std.debug.print("}}\n", .{});
    }
};

const ProcessInfo = struct {
    pid: u32,
    name: []const u8,
    args: []const u8,

    // Pretty print function for debugging
    pub fn prettyPrint(self: *const ProcessInfo) void {
        std.debug.print("ProcessInfo {{\n", .{});
        std.debug.print("  pid: {}\n", .{self.pid});
        std.debug.print("  name: \"{s}\"\n", .{self.name});
        std.debug.print("  args: \"{s}\"\n", .{self.args});
        std.debug.print("}}\n", .{});
    }

    pub fn deinit(self: *const ProcessInfo, gpa: std.mem.Allocator) void {
        gpa.free(self.args);
        gpa.free(self.name);
    }
};

const TimeResult = struct { connected: bool, timestamp: i64 };

const Cluster = struct {
    name: ?[]const u8 = null,
};

const SubContext = struct {
    cluster: ?[]const u8 = null,
    user: ?[]const u8 = null,
};

const Context = struct {
    context: ?SubContext = null,
    name: ?[]const u8 = null,
};

const SubUser = struct {
    @"client-certificate-data": ?[]const u8 = null,
    @"client-key-data": ?[]const u8 = null,
};

const User = struct {
    name: ?[]const u8 = null,
    user: ?SubUser = null,
};

const KubeConfig = struct {
    clusters: ?[]Cluster = null,
    contexts: ?[]Context = null,
    users: ?[]User = null,
};

const MyError = error{
    NotFound,
    NotImplemented,
    YqCommandFailed,
};

const main_parsers = .{
    .command = clap.parsers.enumeration(Command),
};

const main_params = clap.parseParamsComptime(
    \\-h, --help Display this hlep and exit.
    \\--version Display application verions.
    \\<command>
    \\
);

const MainArgs = clap.ResultEx(clap.Help, &main_params, main_parsers);

pub fn main(init: std.process.Init) !void {
    const allocator = init.gpa;
    const args = try init.minimal.args.toSlice(allocator);
    defer allocator.free(args);
    const result = try parseArgs(args);

    var iter = try init.minimal.args.iterateAllocator(init.gpa);
    defer iter.deinit();

    _ = iter.next();

    var diag = clap.Diagnostic{};
    var res = clap.parseEx(clap.Help, &main_params, main_parsers, &iter, .{
        .diagnostic = &diag,
        .allocator = init.gpa,
        .terminating_positional = 0,
    }) catch |err| {
        try diag.reportToFile(init.io, .stderr(), err);
        return err;
    };
    defer res.deinit();
    if (res.args.help != 0) return clap.helpToFile(init.io, .stderr(), clap.Help, &main_params, .{});
    if (res.args.version != 0) {
        try print_version(init.io);
        return;
    }
    if (result.help) {
        try print_help(init.io);
    }

    const command = res.positionals[0] orelse return error.MissingCommand;
    switch (command) {
        Command.check => check_cluster_connection(init.io, allocator, result, init.environ_map) catch |err| switch (err) {
            else => {
                std.debug.print("We got this error, {}", .{err});
                return err;
            },
        },
        Command.validate => validate_connection(init.io, allocator, result) catch |err| switch (err) {
            error.FileNotFound => return,
            else => return err,
        },
        Command.math => try mathMain(init.io, init.gpa, &iter, res),
        else => try print_help(init.io),
    }
}

fn mathMain(io: std.Io, gpa: std.mem.Allocator, iter: *std.process.Args.Iterator, main_args: MainArgs) !void {
    // The parent arguments are not used here, but there are cases where it might be useful, so
    // this example shows how to pass the arguments around.
    _ = main_args;

    // The parameters for the subcommand.
    const params = comptime clap.parseParamsComptime(
        \\-h, --help  Display this help and exit.
        \\-a, --add   Add the two numbers
        \\-s, --sub   Subtract the two numbers
        \\<isize>
        \\<isize>
        \\
    );

    // Here we pass the partially parsed argument iterator.
    var diag = clap.Diagnostic{};
    var res = clap.parseEx(clap.Help, &params, clap.parsers.default, iter, .{
        .diagnostic = &diag,
        .allocator = gpa,
    }) catch |err| {
        try diag.reportToFile(io, .stderr(), err);
        return err; // propagate error
    };
    defer res.deinit();

    if (res.args.help != 0) return clap.helpToFile(io, .stderr(), clap.Help, &params, .{});

    const a = res.positionals[0] orelse return error.MissingArg1;
    const b = res.positionals[1] orelse return error.MissingArg1;
    if (res.args.add != 0)
        std.debug.print("added: {}\n", .{a + b});
    if (res.args.sub != 0)
        std.debug.print("subtracted: {}\n", .{a - b});
}

fn print_version(io: std.Io) !void {
    var stdout_buf: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &stdout_writer.interface;

    try stdout.print("{s} {s}\n", .{ build_options.name, build_options.version });
    try stdout.flush(); // Don't forget to flush!
}

fn print_help(io: std.Io) !void {
    var stdout_buf: [1024]u8 = undefined;
    var stdout_writer = std.Io.File.stdout().writer(io, &stdout_buf);
    const stdout = &stdout_writer.interface;

    try stdout.print("{s}\n", .{help_string()});
    try stdout.flush(); // Don't forget to flush!
}

fn find_entry(io: std.Io, allocator: std.mem.Allocator, data: struct { path: []const u8, name: []const u8 }, file: std.Io.File) !?struct { connected: bool, timestamp: i64 } {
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

fn validate_connection(io: std.Io, allocator: std.mem.Allocator, data: Result) !void {
    const cwd = std.Io.Dir.cwd();
    const file = try cwd.openFile(io, "/tmp/cluster_ping", .{});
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

fn check_cluster_connection(io: std.Io, allocator: std.mem.Allocator, data: Result, env_map: *std.process.Environ.Map) !void {
    try exit_if_running(io, allocator, data);
    const kube = read_kube_config(io, allocator, data) catch |err| switch (err) {
        MyError.NotFound => {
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
        MyError.NotFound => return,
        else => return err,
    };

    if (none_user(kube_config, user)) {
        std.debug.print("This was a none user\n", .{});
        return MyError.NotImplemented;
    }

    const connected = try can_connect(io, allocator, data.path, env_map);

    try write_data(io, allocator, data, connected);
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

fn write_data(io: std.Io, allocator: std.mem.Allocator, data: Result, connected: bool) !void {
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

fn none_user(kc: KubeConfig, user: []const u8) bool {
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

fn get_user(kc: KubeConfig, cluster: []const u8) ![]const u8 {
    var user: []const u8 = "";
    var c_cluster: []const u8 = "";
    if (kc.contexts) |contexts| {
        for (contexts) |context| {
            if (context.name) |name| {
                if (std.mem.eql(u8, name, cluster)) {
                    if (context.context) |c| {
                        if (c.cluster) |cluster_| {
                            if (cluster_.len == 0) {
                                return MyError.NotFound;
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

    return MyError.NotFound;
}

fn commandToEnum(command: []const u8) Command {
    if (std.mem.eql(u8, command, "check")) return .check;
    if (std.mem.eql(u8, command, "validate")) return .validate;
    return .not_valid;
}

fn parseArgs(args: []const []const u8) !Result {
    var result = Result{ .help = true, .name = "", .path = "", .command = Command.not_valid };

    if (args.len == 1) {
        return result;
    }

    for (args) |arg| {
        if (std.mem.eql(u8, arg, "--help")) {
            return result;
        }
    }

    if (args.len >= 4) {
        result.help = false;
        result.path = args[2];
        result.name = args[3];
        result.command = commandToEnum(args[1]);
    }
    if (args.len == 5) {
        const num = try std.fmt.parseInt(u32, args[4], 10);
        result.delay = num;
    }

    return result;
}

test "help bool set if on args" {
    var more_sources: []const [:0]const u8 = &[_][:0]const u8{ "program", "--help" };
    var result = try parseArgs(more_sources);
    try std.testing.expectEqual(true, result.help);

    more_sources = &[_][:0]const u8{"program"};
    result = try parseArgs(more_sources);
    try std.testing.expectEqual(true, result.help);
}

test "Correct args for cluster ping have being set" {
    const more_sources: []const [:0]const u8 = &[_][:0]const u8{ "program", "check", "file path", "cluster name" };
    const result = try parseArgs(more_sources);
    try std.testing.expectEqual(false, result.help);
    try std.testing.expectEqual("file path", result.path);
    try std.testing.expectEqual("cluster name", result.name);
    try std.testing.expectEqual(Command.check, result.command);
}

test "Correct args for cluster validate have being set" {
    const more_sources: []const [:0]const u8 = &[_][:0]const u8{ "program", "validate", "file path", "cluster name" };
    const result = try parseArgs(more_sources);
    try std.testing.expectEqual(false, result.help);
    try std.testing.expectEqual("file path", result.path);
    try std.testing.expectEqual("cluster name", result.name);
    try std.testing.expectEqual(Command.validate, result.command);
}

fn help_string() []const u8 {
    const str =
        \\ usage: cluster_ping command kubeconfig cluster seconds
        \\
        \\ Check if current kube user can ping the current cluster
        \\ 
        \\ positional arguments:
        \\   command     which task to do check|validate
        \\   kubeconfig  path to kubeconfig file
        \\   cluster     name of cluster to ping
        \\   seconds     Time for valid check, default 300
    ;

    return str;
}

fn exit_if_running(io: std.Io, allocator: std.mem.Allocator, result: Result) !void {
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

fn findProcessLinux(io: std.Io, allocator: std.mem.Allocator, target_args: []const u8) !?std.ArrayList(ProcessInfo) {
    const cwd = std.Io.Dir.cwd();
    // var proc_dir = try std.fs.openDirAbsolute("/proc", .{ .iterate = true });
    var proc_dir = try cwd.openDir(io, "/proc", .{ .iterate = true });
    defer proc_dir.close(io);

    var process_list: std.ArrayList(ProcessInfo) = .empty;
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

            try process_list.append(allocator, ProcessInfo{ .pid = pid, .name = cp_name, .args = cp_args });
        }
    }

    return process_list;
}

fn read_kube_config(io: std.Io, allocator: std.mem.Allocator, data: Result) !struct { parsed: std.json.Parsed(KubeConfig), json_data: []const u8 } {
    const cwd = std.Io.Dir.cwd();
    try cwd.access(io, data.path, .{});

    const json_data = convertYamlToJson(io, allocator, data.path) catch |err| {
        std.debug.print("Failed to convert YAML to JSON: {}\n", .{err});
        return err;
    };
    errdefer allocator.free(json_data);

    const parsed = std.json.parseFromSlice(KubeConfig, allocator, json_data, .{ .ignore_unknown_fields = true }) catch |err| switch (err) {
        std.json.ParseFromValueError.MissingField => return MyError.NotFound,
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
        return MyError.YqCommandFailed;
    }
    return result.stdout;
}

test "Valid config used" {
    const config =
        \\{
        \\  "apiVersion": "v1",
        \\  "clusters": [
        \\    {
        \\      "cluster": {
        \\        "certificate-authority-data": "asdf",
        \\        "server": "https://127.0.0.1:43199"
        \\      },
        \\      "name": "kind-kind"
        \\    }
        \\  ],
        \\  "contexts": [
        \\    {
        \\      "context": {
        \\        "cluster": "kind-kind",
        \\        "user": "kind-kind"
        \\      },
        \\      "name": "kind-kind"
        \\    }
        \\  ],
        \\  "current-context": "kind-kind",
        \\  "kind": "Config",
        \\  "preferences": {},
        \\  "users": [
        \\    {
        \\      "name": "kind-kind",
        \\      "user": {
        \\        "client-certificate-data": "asdf",
        \\        "client-key-data": "asdf"
        \\      }
        \\    }
        \\  ]
        \\}
    ;

    const parsed = try std.json.parseFromSlice(KubeConfig, std.testing.allocator, config, .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
}

test "more_missing_fields_testing" {
    const config =
        \\ {
        \\   "apiVersion": "v1",
        \\   "clusters": [
        \\     {
        \\       "cluster": {
        \\         "insecure-skip-tls-verify": true,
        \\         "server": "https://api.ci-ln-y9m1772-76ef8.aws-2.ci.openshift.org:6443"
        \\       },
        \\       "name": "api-ci-ln-y9m1772-76ef8-aws-2-ci-openshift-org:6443"
        \\     },
        \\     {
        \\       "cluster": {
        \\         "certificate-authority-data": "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0t...short_cert_1",
        \\         "server": "https://127.0.0.1:37609"
        \\       },
        \\       "name": "kind-kuadrant-dns-local-1"
        \\     },
        \\     {
        \\       "cluster": {
        \\         "certificate-authority-data": "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0t...short_cert_2",
        \\         "server": "https://127.0.0.1:39733"
        \\       },
        \\       "name": "kind-kind"
        \\     }
        \\   ],
        \\   "contexts": [
        \\     {
        \\       "context": {
        \\         "cluster": "api-ci-ln-y9m1772-76ef8-aws-2-ci-openshift-org:6443",
        \\         "namespace": "default",
        \\         "user": "kube:admin/api-ci-ln-y9m1772-76ef8-aws-2-ci-openshift-org:6443"
        \\       },
        \\       "name": "default/api-ci-ln-y9m1772-76ef8-aws-2-ci-openshift-org:6443/kube:admin"
        \\     },
        \\     {
        \\       "context": {
        \\         "cluster": "kind-kuadrant-dns-local-1",
        \\         "user": "kind-kuadrant-dns-local-1"
        \\       },
        \\       "name": "kind-kuadrant-dns-local-1"
        \\     },
        \\     {
        \\       "context": {
        \\         "cluster": "kind-kind",
        \\         "user": "kind-kind"
        \\       },
        \\       "name": "kind-kind"
        \\     }
        \\   ],
        \\   "current-context": "kind-kind",
        \\   "kind": "Config",
        \\   "preferences": {},
        \\   "users": [
        \\     {
        \\       "name": "kube:admin/api-ci-ln-y9m1772-76ef8-aws-2-ci-openshift-org:6443",
        \\       "user": {
        \\         "token": "sha256~7ZbrxBOxmTIBJweKwDWoOh5HldwDaSEuQrIHxX0wRZ8"
        \\       }
        \\     },
        \\     {
        \\       "name": "kind-kuadrant-dns-local-1",
        \\       "user": {
        \\         "client-certificate-data": "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0t...short_client_cert_1",
        \\         "client-key-data": "LS0tLS1CRUdJTiBSU0EgUFJJVkFURSBLRVktLS0tLQ...short_client_key_1"
        \\       }
        \\     },
        \\     {
        \\       "name": "kind-kind",
        \\       "user": {
        \\         "client-certificate-data": "LS0tLS1CRUdJTiBDRVJUSUZJQ0FURS0tLS0t...short_client_cert_2",
        \\         "client-key-data": "LS0tLS1CRUdJTiBSU0EgUFJJVkFURSBLRVktLS0tLQ...short_client_key_2"
        \\       }
        \\     }
        \\   ]
        \\ }
    ;

    const parsed = std.json.parseFromSlice(KubeConfig, std.testing.allocator, config, .{ .ignore_unknown_fields = true }) catch |err| switch (err) {
        std.json.ParseFromValueError.MissingField => {
            std.debug.print("Found the error, {any}\n", .{err});
            return err;
        },
        else => {
            std.debug.print("This was found {any}\n", .{err});
            return err;
        },
    };
    defer parsed.deinit();
}

test "Valid_empty_config_used" {
    const config =
        \\{
        \\  "apiVersion": "v1",
        \\  "kind": "Config",
        \\  "preferences": {}
        \\}
    ;

    const parsed = std.json.parseFromSlice(KubeConfig, std.testing.allocator, config, .{ .ignore_unknown_fields = true }) catch |err| switch (err) {
        std.json.ParseFromValueError.MissingField => {
            std.debug.print("Found the error, {any}\n", .{err});
            return err;
        },
        else => {
            std.debug.print("This was found {any}\n", .{err});
            return err;
        },
    };
    defer parsed.deinit();
}
