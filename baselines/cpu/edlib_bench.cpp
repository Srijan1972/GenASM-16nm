// baselines/cpu/edlib_bench.cpp -- the CPU baseline of the M3 evaluation (task L3-1): Edlib on
// the same pairs the chip filters.
//
//   edlib_bench --pairs FILE [--dist FILE] [--cpus LIST] [--min-seconds S] [--runs R]
//
// FILE is a pair file of gen_pairs.py: id, text, pattern, k, ... separated by tabs. Every pair
// is one call
//   edlibAlign(pattern, m, text, n, edlibNewAlignConfig(k, EDLIB_MODE_SHW, EDLIB_TASK_DISTANCE, NULL, 0))
// SHW is the whole pattern against the best prefix of the text, which is what the chip's
// FILTER task computes (model/tools/edit_dp.c). The result is the edit distance, or -1 when it
// is above k: the chip's "no match".
//
//   --dist FILE       write "id <tab> distance" for every pair (one pass, not timed)
//   --cpus LIST       comma-separated CPU numbers: one process per CPU, each pinned to it, all
//                     measuring at the same time (default: one process, not pinned by this
//                     program; use taskset)
//   --min-seconds S   a measurement repeats the whole set until it has run this long (default 1)
//   --runs R          measurements per process; the median is reported (default 5)
//
// Output, one line:  pairs=<count> processes=<P> seconds_per_pass=<median, mean over the processes>
//                    tasks_per_s=<sum of the processes' medians>
// The timed loop holds only the edlibAlign and edlibFreeAlignResult calls; the pairs are in
// memory before it starts.

#include <algorithm>
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <sstream>
#include <string>
#include <vector>

#include <sched.h>
#include <sys/wait.h>
#include <unistd.h>

#include "edlib.h"

struct Pair {
    std::string id, text, pattern;
    int k;
};

static double now_seconds()
{
    using namespace std::chrono;
    return duration<double>(steady_clock::now().time_since_epoch()).count();
}

// One pass over the set. Returns the sum of the distances, so that the calls cannot be removed.
static long one_pass(const std::vector<Pair> &pairs, std::vector<int> *dist)
{
    long sum = 0;
    for (size_t i = 0; i < pairs.size(); i++) {
        const Pair &p = pairs[i];
        EdlibAlignResult r = edlibAlign(p.pattern.data(), (int)p.pattern.size(), p.text.data(), (int)p.text.size(),
                                        edlibNewAlignConfig(p.k, EDLIB_MODE_SHW, EDLIB_TASK_DISTANCE, NULL, 0));
        if (r.status != EDLIB_STATUS_OK) {
            fprintf(stderr, "error: edlibAlign failed on %s\n", p.id.c_str());
            exit(1);
        }
        sum += r.editDistance;
        if (dist) (*dist)[i] = r.editDistance;
        edlibFreeAlignResult(r);
    }
    return sum;
}

// Median seconds per pass over `runs` measurements of at least min_seconds each.
static double measure(const std::vector<Pair> &pairs, double min_seconds, int runs)
{
    volatile long sink = 0;
    std::vector<double> per_pass;
    sink += one_pass(pairs, NULL);  // warm-up
    for (int r = 0; r < runs; r++) {
        long   passes = 0;
        double t0 = now_seconds(), t1;
        do {
            sink += one_pass(pairs, NULL);
            passes++;
            t1 = now_seconds();
        } while (t1 - t0 < min_seconds);
        per_pass.push_back((t1 - t0) / (double)passes);
    }
    std::sort(per_pass.begin(), per_pass.end());
    return per_pass[per_pass.size() / 2];
}

int main(int argc, char **argv)
{
    std::string      pairs_file, dist_file;
    std::vector<int> cpus;
    double           min_seconds = 1.0;
    int              runs = 5;

    for (int i = 1; i < argc; i++) {
        std::string a = argv[i];
        if (a == "--pairs" && i + 1 < argc) pairs_file = argv[++i];
        else if (a == "--dist" && i + 1 < argc) dist_file = argv[++i];
        else if (a == "--min-seconds" && i + 1 < argc) min_seconds = atof(argv[++i]);
        else if (a == "--runs" && i + 1 < argc) runs = atoi(argv[++i]);
        else if (a == "--cpus" && i + 1 < argc) {
            std::stringstream ss(argv[++i]);
            std::string       item;
            while (std::getline(ss, item, ',')) cpus.push_back(atoi(item.c_str()));
        } else {
            fprintf(stderr, "usage: edlib_bench --pairs FILE [--dist FILE] [--cpus LIST] [--min-seconds S] [--runs R]\n");
            return 2;
        }
    }
    if (pairs_file.empty() || runs < 1) {
        fprintf(stderr, "error: --pairs FILE is required and --runs must be at least 1\n");
        return 2;
    }

    std::vector<Pair> pairs;
    std::ifstream     in(pairs_file);
    if (!in) {
        fprintf(stderr, "error: cannot read %s\n", pairs_file.c_str());
        return 1;
    }
    std::string line;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        std::stringstream ss(line);
        Pair              p;
        std::string       k;
        if (!std::getline(ss, p.id, '\t') || !std::getline(ss, p.text, '\t') || !std::getline(ss, p.pattern, '\t') ||
            !std::getline(ss, k, '\t')) {
            fprintf(stderr, "error: %s: a line has fewer than 4 columns\n", pairs_file.c_str());
            return 1;
        }
        p.k = atoi(k.c_str());
        pairs.push_back(p);
    }
    if (pairs.empty()) {
        fprintf(stderr, "error: %s has no pairs\n", pairs_file.c_str());
        return 1;
    }

    if (!dist_file.empty()) {
        std::vector<int> dist(pairs.size());
        one_pass(pairs, &dist);
        FILE *f = fopen(dist_file.c_str(), "w");
        if (!f) {
            fprintf(stderr, "error: cannot write %s\n", dist_file.c_str());
            return 1;
        }
        for (size_t i = 0; i < pairs.size(); i++) fprintf(f, "%s\t%d\n", pairs[i].id.c_str(), dist[i]);
        fclose(f);
    }

    double seconds_sum = 0.0, rate_sum = 0.0;
    size_t processes = cpus.empty() ? 1 : cpus.size();
    if (cpus.empty()) {
        double s = measure(pairs, min_seconds, runs);
        seconds_sum = s;
        rate_sum    = (double)pairs.size() / s;
    } else {
        // One child per CPU. Each warms up, then waits for the start byte, so that all measure
        // at the same time.
        std::vector<int> result_fd, start_fd;
        for (size_t c = 0; c < cpus.size(); c++) {
            int res[2], go[2];
            if (pipe(res) != 0 || pipe(go) != 0) {
                perror("pipe");
                return 1;
            }
            pid_t pid = fork();
            if (pid < 0) {
                perror("fork");
                return 1;
            }
            if (pid == 0) {
                cpu_set_t set;
                CPU_ZERO(&set);
                CPU_SET(cpus[c], &set);
                if (sched_setaffinity(0, sizeof(set), &set) != 0) {
                    perror("sched_setaffinity");
                    _exit(1);
                }
                close(res[0]);
                close(go[1]);
                volatile long sink = one_pass(pairs, NULL);
                (void)sink;
                char b;
                if (read(go[0], &b, 1) != 1) _exit(1);
                double s = measure(pairs, min_seconds, runs);
                if (write(res[1], &s, sizeof(s)) != (ssize_t)sizeof(s)) _exit(1);
                _exit(0);
            }
            close(res[1]);
            close(go[0]);
            result_fd.push_back(res[0]);
            start_fd.push_back(go[1]);
        }
        sleep(1);  // let every child finish its warm-up pass
        for (int fd : start_fd) {
            if (write(fd, "g", 1) != 1) {
                perror("write");
                return 1;
            }
        }
        for (int fd : result_fd) {
            double s;
            if (read(fd, &s, sizeof(s)) != (ssize_t)sizeof(s)) {
                fprintf(stderr, "error: a process did not report\n");
                return 1;
            }
            seconds_sum += s;
            rate_sum += (double)pairs.size() / s;
        }
        while (wait(NULL) > 0) {}
    }
    printf("pairs=%zu processes=%zu seconds_per_pass=%.6g tasks_per_s=%.6g\n", pairs.size(), processes,
           seconds_sum / (double)processes, rate_sum);
    return 0;
}
