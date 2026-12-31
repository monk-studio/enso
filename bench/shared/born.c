// Runs when the system has loaded the app and everything it links to, just before the app's own code
#include <time.h>
__attribute__((visibility("default"), used)) double bench_loaded = 0;
__attribute__((constructor)) static void loaded(void) { bench_loaded = (double)clock_gettime_nsec_np(CLOCK_REALTIME) / 1e9; }
