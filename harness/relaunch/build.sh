#!/bin/sh
# App/About/Relaunch.m against a stand-in for LiveContainer's LCSharedUtils (see main.m).
. "$(dirname "$0")/../common.sh"
build_app RelaunchHarness pw.taurus.relaunchharness "" "App/About/Relaunch.m"
