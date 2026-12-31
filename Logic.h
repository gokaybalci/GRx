// Pure rules with no Foundation, so tests/logic_tests.cpp can compile them on the build machine (make test).
#pragma once
#include <cstdlib>
#include <cstring>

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

// A push about Instants, by the fields Instagram 460's own extension checks: its category ("ig_peek_sent",
// "ig_peek_sent_scheduled", "shots_peek_sent"; "peek" is Instagram's inside name) or its link ("quick_snaps_from_author?…").
inline bool IGTIsInstantsPush(const char *category, const char *link) {
    auto starts = [](const char *s, const char *prefix) { return s && !strncmp(s, prefix, strlen(prefix)); };
    return starts(category, "ig_peek") || starts(category, "shots_peek") || starts(link, "quick_snap");
}
