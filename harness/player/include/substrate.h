// The harness's Substrate: the one call the compiled hooks make, done with the runtime in stubs.m.
#import <objc/runtime.h>
#ifdef __cplusplus
extern "C" {
#endif
void MSHookMessageEx(Class cls, SEL selector, IMP replacement, IMP *original);
#ifdef __cplusplus
}
#endif
