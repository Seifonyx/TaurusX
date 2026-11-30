#!/bin/sh
# The player's header row alone: Redesigned/Player/PlayerHeader.x with the real Core and the Kit's glass, on a
# mock of Spotify's HeaderElementsUnit (see main.m).
. "$(dirname "$0")/../common.sh"
build_app HeaderHarness pw.taurus.headerharness "Redesigned/Player/PlayerHeader.x" \
    "Core/SGLog.m Core/SGPrefs.m Core/SGViewTree.m Core/SGGlass.m Core/SGFlagForce.m Core/SGUIMode.m Redesigned/Kit/SGRTokens.m Redesigned/Kit/SGRGlass.m Redesigned/Kit/SGRRestyle.m"
