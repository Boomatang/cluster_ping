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

pub const KubeConfig = struct {
    clusters: ?[]Cluster = null,
    contexts: ?[]Context = null,
    users: ?[]User = null,
};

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
