/* libuv backend for Cosmopolitan Libc: one binary for Linux and macOS, so
   every OS decision is made at run time. The event loop is posix-poll.c. */
#include "uv.h"
#include "internal.h"

#include <cosmo.h>
#include <libc/dce.h>
#include <errno.h>
#include <sched.h>
#include <string.h>
#include <sys/resource.h>
#include <sys/sysinfo.h>
#include <time.h>
#include <unistd.h>

int uv_uptime(double* uptime) {
  struct timespec ts;
  if (clock_gettime(CLOCK_BOOTTIME, &ts) && clock_gettime(CLOCK_MONOTONIC, &ts))
    return UV__ERR(errno);
  *uptime = ts.tv_sec;
  return 0;
}

int uv_resident_set_memory(size_t* rss) {
  struct rusage ru;
  if (getrusage(RUSAGE_SELF, &ru))
    return UV__ERR(errno);
  *rss = (size_t) ru.ru_maxrss * 1024;
  return 0;
}

int uv_cpu_info(uv_cpu_info_t** cpu_infos, int* count) {
  int i, n = cosmo_cpu_count();
  if (n < 1)
    n = 1;
  *cpu_infos = uv__calloc(n, sizeof(**cpu_infos));
  if (*cpu_infos == NULL)
    return UV_ENOMEM;
  for (i = 0; i < n; i++)
    (*cpu_infos)[i].model = uv__strdup("unknown");
  *count = n;
  return 0;
}

int uv_exepath(char* buffer, size_t* size) {
  const char* p;
  size_t n;
  if (buffer == NULL || size == NULL || *size == 0)
    return UV_EINVAL;
  p = GetProgramExecutableName();
  if (p == NULL || !*p)
    return UV_ENOENT;
  n = strlen(p);
  if (n > *size - 1)
    n = *size - 1;
  memcpy(buffer, p, n);
  buffer[n] = '\0';
  *size = n;
  return 0;
}

uint64_t uv_get_free_memory(void) {
  struct sysinfo info;
  if (sysinfo(&info) == 0)
    return (uint64_t) info.freeram * info.mem_unit;
  return 0;
}

uint64_t uv_get_total_memory(void) {
  struct sysinfo info;
  if (sysinfo(&info) == 0)
    return (uint64_t) info.totalram * info.mem_unit;
  return 0;
}

uint64_t uv_get_constrained_memory(void) {
  return uv__get_rlimit_max_memory();
}

uint64_t uv_get_available_memory(void) {
  return uv_get_free_memory();
}

void uv_loadavg(double avg[3]) {
  if (getloadavg(avg, 3) != 3)
    avg[0] = avg[1] = avg[2] = 0;
}

/* Cosmopolitan has no interface-index API; scoped IPv6 addresses such as
   fe80::1%en0 are therefore not resolved. */
unsigned if_nametoindex(const char* name) {
  errno = ENXIO;
  return 0;
}

char* if_indextoname(unsigned index, char* name) {
  errno = ENXIO;
  return NULL;
}
