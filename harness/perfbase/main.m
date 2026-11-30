// harness/perf with no hooks compiled in: what the same screen and passes cost UIKit alone on this machine, the
// baseline harness/perf is measured against (harness/test.sh runs this first and hands its numbers over).
#define SG_PERF_BASELINE 1
#include "../perf/main.m"
