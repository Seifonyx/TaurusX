// Sing's controller test (harness/sing/controller_test.m) run in CI: the real controller's lifecycle at deterministic
// player, worker and AudioUnit boundaries, now including an AirPlay route (Sing plays over AirPlay, since AirPlay is a
// local route) and a route change mid-song. Any failed assert ends the app before it logs PASS, which test.sh reports.
#define main sg_controller_test_main
#import "../sing/controller_test.m"
#undef main

int main(void) {
    int result = sg_controller_test_main();
    printf("[harness] singcontroller checks: %s -- %s\n", result == 0 ? "all asserts held" : "failed",
           result == 0 ? "PASS" : "FAIL");
    fflush(stdout);
    return result;
}
