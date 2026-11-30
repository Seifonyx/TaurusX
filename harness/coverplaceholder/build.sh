#!/bin/sh
# Shared/LocalFiles/CoverPlaceholder.x against stand-ins for Encore's image view and its PlaceholderView (see main.m).
. "$(dirname "$0")/../common.sh"
build_app CoverPlaceholderHarness pw.taurus.coverplaceholderharness "Shared/LocalFiles/CoverPlaceholder.x" ""
