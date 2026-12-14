const std = @import("std");

const clap = @import("clap");

const types = @import("types.zig");

const SubCommands = enum {
    check,
    validate,
};

pub const main_parsers = .{
    .command = clap.parsers.enumeration(SubCommands),
};

pub const main_params = clap.parseParamsComptime(
    \\-h, --help Display this help and exit.
    \\--version Display version, and exit.
    \\<command>
    \\
);

pub const check_parsers = .{
    .KUBECONFIG = clap.parsers.string,
    .CONTEXT = clap.parsers.string,
};

pub const check_params = clap.parseParamsComptime(
    \\-h, --help             Display this help and exit.
    \\<KUBECONFIG> Path to the kubeconfig file for the target cluster
    \\<CONTEXT> Name of the context for the target cluster in the kubeconfig file.
    \\
);

pub const validate_parsers = .{
    .KUBECONFIG = clap.parsers.string,
    .CONTEXT = clap.parsers.string,
    .TIMEFRAME = clap.parsers.int(u32, 10),
};

pub const validate_params = clap.parseParamsComptime(
    \\-h, --help             Display this help and exit.
    \\<KUBECONFIG> Path to the kubeconfig file for the target cluster
    \\<CONTEXT> Name of the context for the target cluster in the kubeconfig file.
    \\<TIMEFRAME> Time range for the valid connection.
    \\
);
