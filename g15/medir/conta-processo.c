// conta-processo <pid>: instrucoes, ciclos e ns de CPU que o processo ja gastou, e quantos quadros o kext ja entregou a tela. De outro usuario, so com sudo.
//   clang -O2 g15/medir/conta-processo.c -o out/conta-processo
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/sysctl.h>
#include <mach/mach_time.h>
int main(int c, char **v) { struct rusage_info_v4 r = {0}; if (c < 2 || proc_pid_rusage(atoi(v[1]), RUSAGE_INFO_V4, (rusage_info_t *)&r)) { perror("conta-processo"); return 1; }
    long long q = 0; size_t n = sizeof q; if (sysctlbyname("debug.xeaccel_iop_ok", &q, &n, NULL, 0)) q = 0; else if (n == 4) q &= 0xffffffffLL;
    mach_timebase_info_data_t t; mach_timebase_info(&t);
    printf("%llu %llu %llu %lld\n", r.ri_instructions, r.ri_cycles, (r.ri_user_time + r.ri_system_time) * t.numer / t.denom, q); return 0; }
