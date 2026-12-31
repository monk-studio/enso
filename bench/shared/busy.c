#include <pthread.h>
#include <pthread/qos.h>
#include <sys/qos.h>

// One more thread, which only counts. run.mjs puts it into every app when it measures the main thread: the system moves an app with little to do
// to slow cores, and then the times tell more about the core than about the app. With this, all of them run on fast ones.
static void *busy(void *x) {
  pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0);
  volatile unsigned long n = 0;
  for (;;) n++;
}
__attribute__((constructor)) static void start(void) {
  pthread_t thread;
  pthread_create(&thread, 0, busy, 0);
}
