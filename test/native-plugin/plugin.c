#include <stdlib.h>
#include <string.h>
extern long host_var;
long host_add(long, long); long host_tls(void); char *host_alloc(size_t); long host_call(long (*)(long), long);
long plugin_data = 77;
static long twice(long x) { return host_add(x, x); }
long plugin_run(long x) {
  char *s = host_alloc(32);
  long r = strcmp(s, "alloc 32") == 0 ? 0 : 1000000;
  __atomic_fetch_add(&host_var, 1, __ATOMIC_RELAXED);
  return r + host_call(twice, x) + host_tls() * 0 + 1;
}
