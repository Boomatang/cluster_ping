const std = @import("std");
const build_options = @import("build_options");

const clap = @import("clap");

const arg = @import("args.zig");
const check = @import("check.zig");
const help = @import("help.zig");
const validate = @import("validate.zig");

pub fn main(init: std.process.Init) !void {
    var iter = try init.minimal.args.iterateAllocator(init.gpa);
    defer iter.deinit();

    _ = iter.next();

    var diag = clap.Diagnostic{};
    var res = clap.parseEx(clap.Help, &arg.main_params, arg.main_parsers, &iter, .{
        .allocator = init.gpa,
        .diagnostic = &diag,
        .terminating_positional = 0,
    }) catch |err| {
        try diag.reportToFile(init.io, .stderr(), err);
        return err;
    };
    defer res.deinit();

    if (res.args.help != 0) {
        try help.main(init.io, .stdout());
        std.process.exit(0);
    }

    if (res.args.version != 0) {
        const version = try std.fmt.allocPrint(init.gpa, "{s}, {s}\n", .{ build_options.name, build_options.version });
        defer init.gpa.free(version);
        var buf: [1024]u8 = undefined;
        var writer = std.Io.File.stdout().writer(init.io, &buf);
        try writer.interface.writeAll(version);
        try writer.interface.flush();
        std.process.exit(0);
    }

    const command = res.positionals[0] orelse {
        try help.main(init.io, .stdout());
        return error.MissingCommand;
    };
    switch (command) {
        .check => try check.command(init.io, init.gpa, init.environ_map, &iter),
        .validate => try validate.command(init.io, init.gpa, &iter),
    }
}

test {
    std.testing.refAllDecls(@This());
    _ = @import("validate.zig");
}
