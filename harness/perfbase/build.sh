#!/bin/sh
# harness/perf without any hook (see main.m).
. "$(dirname "$0")/../common.sh"
build_app PerfBaseline pw.taurus.perfbaseline "" ""
