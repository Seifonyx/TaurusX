#!/bin/sh
# Spotify's Settings and Vesper's on one page: App/SettingsMerge.m on a stand-in for Spotify's Settings list (see main.m).
. "$(dirname "$0")/../common.sh"
build_app SettingsMergeHarness pw.taurus.settingsmergeharness "" \
    "App/SettingsMerge.m Core/SGLog.m Core/SGPrefs.m Core/SGViewTree.m Core/SGFlagForce.m Core/SGUIMode.m"
