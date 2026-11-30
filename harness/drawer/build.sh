#!/bin/sh
# Spotify's side drawer list with App/DrawerAddAccount.x on it (see main.m).
. "$(dirname "$0")/../common.sh"
build_app DrawerHarness pw.taurus.drawerharness "App/DrawerAddAccount.x" \
    "Core/SGLog.m Core/SGPrefs.m Core/SGViewTree.m Core/SGFlagForce.m Core/SGUIMode.m"
