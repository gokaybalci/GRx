// Pure rules with no Foundation, so tests/logic_tests.cpp can compile them on the build machine (make test).
#pragma once
#include <cstdlib>

// Filter threshold rule: "<1000" hides counts below it, ">100000" hides counts above it. Anything else hides nothing.
inline bool IGTThresholdFails(long long n, const char *rule) {
    if (!rule || !rule[0] || !rule[1]) return false;
    long long limit = atoll(rule + 1);
    return rule[0] == '<' ? n < limit : rule[0] == '>' ? n > limit : false;
}

// Day & Night: whether hour h (0-23) is day, for a day that starts at `day` and a night at `night` (may wrap midnight).
inline bool IGTIsDayHour(int h, int day, int night) {
    return day < night ? (h >= day && h < night) : (h >= day || h < night);
}

// Story start: the first index from `from` whose story wasn't watched(i); `from` when every one from there was.
template <class Watched> unsigned long IGTFirstUnwatched(unsigned long from, unsigned long count, Watched watched) {
    for (unsigned long i = from; i < count; i++) if (!watched(i)) return i;
    return from;
}
