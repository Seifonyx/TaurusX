#!/bin/sh
# Shared/LocalFiles/LocalMatch.m on catalog answers written out in main.m.
. "$(dirname "$0")/../common.sh"
build_app LocalMatchHarness pw.taurus.localmatchharness "" "Shared/LocalFiles/LocalMatch.m"
