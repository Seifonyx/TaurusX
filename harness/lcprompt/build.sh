#!/bin/sh
# App/About/LCPromptGuard.x against a stand-in for LiveContainer and its switch prompts (see main.m).
. "$(dirname "$0")/../common.sh"
HARNESS_CFLAGS="-I$SRC/App/About" build_app LCPromptHarness pw.taurus.lcpromptharness "App/About/LCPromptGuard.x" ""
