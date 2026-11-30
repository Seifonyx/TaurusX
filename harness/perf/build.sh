#!/bin/sh
# A busy screen laid out again and again with the hooks that run on every view, label, collection view and
# notification in the app compiled in (see main.m).
. "$(dirname "$0")/../common.sh"
build_app PerfHarness pw.taurus.perfharness \
    "Redesigned/Kit/SGRPlainCheck.x Shared/WedgeForensics.x App/DrawerAddAccount.x Redesigned/Player/PlayerHeader.x" \
    "Core/SGLog.m Core/SGPrefs.m Core/SGViewTree.m Core/SGGlass.m Core/SGFlagForce.m Core/SGUIMode.m Redesigned/Kit/SGRTokens.m Redesigned/Kit/SGRGlass.m Redesigned/Kit/SGRRestyle.m"
