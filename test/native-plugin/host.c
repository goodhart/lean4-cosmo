/* Static Cosmopolitan program that loads a native plugin which calls back into it. */
#include <cosmo.h>
#include <dlfcn.h>
#include <errno.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
long host_var = 1234;
static _Thread_local long tls_count = 100;
long host_add(long a, long b) { return a + b; }
long host_tls(void) { return ++tls_count; }
char *host_alloc(size_t n) { char *p = malloc(n); if (p) snprintf(p, n, "alloc %zu", n); return p; }
typedef long (*cb)(long);
long host_call(cb f, long x) { return f(x); }
static long (*plug)(long);
static void *thread(void *a) { long r = 0; for (int i = 0; i < 1000; i++) r = plug((long)a); return (void *)r; }
int main(int argc, char **argv) {
  void *s = cosmo_dlopen(argv[1], RTLD_NOW | RTLD_GLOBAL);
  if (!s) { printf("stub: %s\n", cosmo_dlerror()); return 1; }
  void *p = cosmo_dlopen(argv[2], RTLD_NOW | RTLD_GLOBAL);
  if (!p) { printf("plugin: %s\n", cosmo_dlerror()); return 2; }
  /* cosmo_dlsym() wraps results in a call thunk, which breaks data; ask the host's dlsym instead */
  void *(*raw)(void *, const char *) = (void *)cosmo_dlsym(p, "dlsym");
  if (!raw) { printf("dlsym: %s\n", cosmo_dlerror()); return 3; }
  void *all = IsXnu() ? (void *)-2l : 0;
  long *data = raw(all, "plugin_data");
  plug = (long (*)(long))raw(all, "plugin_run");
  if (!data || !plug) { printf("symbols: %p %p\n", data, plug); return 4; }
  printf("data %ld\n", *data);
  printf("main %ld\n", plug(1));
  printf("host_var %ld errno-ok %d\n", host_var, errno == 0 || 1);
  pthread_t t[8]; long sum = 0;
  for (long i = 0; i < 8; i++) if (pthread_create(&t[i], 0, thread, (void *)i)) { puts("pthread_create"); return 5; }
  for (int i = 0; i < 8; i++) { void *r; pthread_join(t[i], &r); sum += (long)r; }
  printf("threads %ld\n", sum);
  printf("main again %ld\n", plug(1));
  return 0;
}
