#!/bin/sh
# Diagnostics/DumpRequest.m: a request file in, the screen written out (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/Diagnostics" build_app DumpRequestHarness pw.taurus.dumprequestharness "" "Diagnostics/DumpRequest.m"
