//! Provides help strings for the commands defined in the application.
//! The help documentation is manually formatted.

const std = @import("std");

const main_msg =
    \\USAGE:
    \\  cluster_ping <COMMAND> [ARGS...] [FLAGS]
    \\
    \\Check if current kube user can ping the current cluster
    \\ 
    \\COMMANDS:
    \\check         Test the connectivity to a cluster and store the result.
    \\validate      Check if there has being recent connectivity to a give cluster with a timeframe.
    \\
    \\GLOBAL FLAGS:
    \\-h, --help    Display this help and exit.
    \\--version     Display version, and exit.
    \\
;

const check_msg =
    \\USAGE:
    \\  cluster_ping check <KUBECONFIG> <CONTEXT-NAME> [FLAGS]
    \\
    \\Test the connectivity to a cluster and store the result.
    \\
    \\ARGUMENTS:
    \\KUBECONFIG    Path to the kubeconfig file for the target cluster
    \\CONTEXT-NAME  Name of the context for the target cluster in the kubeconfig file.
    \\
    \\FLAGS:
    \\-h, --help    Display this help and exit.
    \\
;

const validate_msg =
    \\USAGE:
    \\  cluster_ping validate <KUBECONFIG> <CONTEXT-NAME> <SECONDS>[FLAGS]
    \\
    \\Check if there has being recent connectivity to a give cluster with a timeframe.
    \\Default timeframe is 300 seconds.
    \\
    \\ARGUMENTS:
    \\KUBECONFIG    Path to the kubeconfig file for the target cluster
    \\CONTEXT-NAME  Name of the context for the target cluster in the kubeconfig file.
    \\SECONDS       Timeframe for valid connectivity check. [default: 300]
    \\
    \\FLAGS:
    \\-h, --help    Display this help and exit.
    \\
;

fn print(io: std.Io, file: std.Io.File, msg: []const u8) !void {
    var buf: [1024]u8 = undefined;
    var writer = file.writer(io, &buf);
    try writer.interface.writeAll(msg);
    return writer.interface.flush();
}

pub fn main(io: std.Io, file: std.Io.File) !void {
    return print(io, file, main_msg);
}

pub fn check(io: std.Io, file: std.Io.File) !void {
    return print(io, file, check_msg);
}

pub fn validate(io: std.Io, file: std.Io.File) !void {
    return print(io, file, validate_msg);
}
