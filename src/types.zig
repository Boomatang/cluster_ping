const std = @import("std");

pub const Command = enum {
    check,
    validate,
    not_valid,
};

pub const Result = struct {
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

pub const ProcessInfo = struct {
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

pub const Cluster = struct {
    name: ?[]const u8 = null,
};

pub const SubContext = struct {
    cluster: ?[]const u8 = null,
    user: ?[]const u8 = null,
};

pub const Context = struct {
    context: ?SubContext = null,
    name: ?[]const u8 = null,
};

pub const SubUser = struct {
    @"client-certificate-data": ?[]const u8 = null,
    @"client-key-data": ?[]const u8 = null,
};

pub const User = struct {
    name: ?[]const u8 = null,
    user: ?SubUser = null,
};

pub const KubeConfig = struct {
    clusters: ?[]Cluster = null,
    contexts: ?[]Context = null,
    users: ?[]User = null,
};
