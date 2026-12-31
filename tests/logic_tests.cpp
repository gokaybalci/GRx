#include "../Logic.h"
#include <cstdio>
static int failed;
#define CHECK(x) do { if (!(x)) { printf("FAIL line %d: %s\n", __LINE__, #x); failed++; } } while (0)
int main() {
    CHECK(IGTThresholdFails(999, "<1000"));
    CHECK(!IGTThresholdFails(1000, "<1000"));
    CHECK(IGTThresholdFails(100001, ">100000"));
    CHECK(!IGTThresholdFails(100000, ">100000"));
    CHECK(!IGTThresholdFails(5, ""));
    CHECK(!IGTThresholdFails(5, "<"));
    CHECK(!IGTThresholdFails(5, "x10"));
    CHECK(IGTIsDayHour(12, 7, 19));
    CHECK(!IGTIsDayHour(19, 7, 19));
    CHECK(!IGTIsDayHour(3, 7, 19));
    CHECK(IGTIsDayHour(23, 18, 6));  // day wraps midnight
    CHECK(IGTIsDayHour(2, 18, 6));
    CHECK(!IGTIsDayHour(12, 18, 6));
    bool w[] = {true, true, false, true};
    auto watched = [&](unsigned long i) { return w[i]; };
    CHECK(IGTFirstUnwatched(0, 4, watched) == 2); // A, B watched: opens at C
    CHECK(IGTFirstUnwatched(2, 4, watched) == 2); // Instagram's pick not watched: unchanged
    CHECK(IGTFirstUnwatched(3, 4, watched) == 3); // all watched from there: unchanged
    CHECK(IGTFirstUnwatched(0, 2, watched) == 0);
    CHECK(IGTIsInstantsPush("ig_peek_sent", nullptr));
    CHECK(IGTIsInstantsPush("shots_peek_sent", ""));
    CHECK(IGTIsInstantsPush("other", "quick_snaps_from_author?author_id=1"));
    CHECK(!IGTIsInstantsPush("direct_v2_message", "direct_v2?id=1"));
    CHECK(!IGTIsInstantsPush(nullptr, nullptr));
    printf(failed ? "%d failed\n" : "all passed\n", failed);
    return failed != 0;
}
