#!/bin/env bash

VERSION=1.26.0

DOWNLOAD=https://github.com/miniscruff/changie/releases/download

zig fetch --save=changie_linux_amd64 "$DOWNLOAD"/v"$VERSION"/changie_"$VERSION"_linux_amd64.tar.gz
zig fetch --save=changie_linux_arm64 "$DOWNLOAD"/v"$VERSION"/changie_"$VERSION"_linux_arm64.tar.gz
zig fetch --save=changie_darwin_amd64 "$DOWNLOAD"/v"$VERSION"/changie_"$VERSION"_darwin_amd64.tar.gz
zig fetch --save=changie_darwin_arm64 "$DOWNLOAD"/v"$VERSION"/changie_"$VERSION"_darwin_arm64.tar.gz
