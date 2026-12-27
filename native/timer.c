// SPDX-License-Identifier: GPL-3.0-only
// One blocking wait for the next wall-clock deadline or a settings change.
// CLOCK_REALTIME (not *_ALARM) does not wake a suspended phone.
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/inotify.h>
#include <sys/stat.h>
#include <sys/timerfd.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

static time_t deadline(void) {
    char buf[32] = {0};
    int fd = open("schedule", O_RDONLY | O_CLOEXEC);
    if (fd < 0) return 0;
    ssize_t n = read(fd, buf, sizeof(buf)-1);
    close(fd);
    return n > 0 ? (time_t)strtoll(buf, NULL, 10) : 0;
}

static void run_update(const char *ctl) {
    pid_t child = fork();
    if (!child) {
        execl("/system/bin/sh", "sh", ctl, "sync", (char *)NULL);
        _exit(127);
    }
    if (child > 0) while (waitpid(child, NULL, 0) < 0 && errno == EINTR) {}
}

int main(int argc, char **argv) {
    if (argc != 3 || chdir(argv[1]) < 0) return 1;
    int lock = open("timer.lock", O_CREAT | O_CLOEXEC | O_RDWR, 0600);
    if (lock < 0) return 1;
    if (flock(lock, LOCK_EX | LOCK_NB) != 0) return errno == EWOULDBLOCK ? 0 : 1;
    int notify = inotify_init1(IN_CLOEXEC | IN_NONBLOCK);
    int timer = timerfd_create(CLOCK_REALTIME, TFD_CLOEXEC | TFD_NONBLOCK);
    if (timer < 0 || notify < 0) return 1;
    if (inotify_add_watch(notify, ".", IN_DELETE | IN_MOVED_TO | IN_MOVE_SELF | IN_DELETE_SELF) < 0 ||
        inotify_add_watch(notify, argv[2], IN_CREATE | IN_MOVE_SELF | IN_DELETE_SELF | IN_MOVED_TO) < 0) return 1;
    char ctl[512];
    snprintf(ctl, sizeof(ctl), "%s/ctl.sh", argv[2]);
    signal(SIGHUP, SIG_IGN);
    pid_t pid = fork();
    if (pid < 0) return 1;
    if (pid) return 0;
    setsid();
    struct pollfd fds[] = {{notify,POLLIN,0}, {timer,POLLIN,0}};
    time_t floor = 0;
    for (;;) {
        time_t due = deadline();
        if (due <= 0 || access(ctl, R_OK)) return 0;
        if (due < floor) due = floor;
        struct itimerspec it = {.it_value.tv_sec = due};
        if (timerfd_settime(timer, TFD_TIMER_ABSTIME, &it, NULL) != 0) return 1;
        int result = poll(fds, 2, -1);
        if (result < 0) { if (errno == EINTR) continue; return 1; }
        if (fds[0].revents & POLLIN) {
            union { struct inotify_event align; char bytes[4096]; } buf;
            ssize_t n;
            while ((n = read(notify, buf.bytes, sizeof(buf))) > 0) {
                for (ssize_t i=0; i<n;) {
                    struct inotify_event *event = (struct inotify_event *)(buf.bytes+i);
                    if (event->mask & (IN_MOVE_SELF|IN_DELETE_SELF|IN_IGNORED)) return 0;
                    if (event->len && (!strcmp(event->name,"disable") || !strcmp(event->name,"remove"))) return 0;
                    i += sizeof(*event)+event->len;
                }
            }
            continue;
        }
        if (!(fds[1].revents & POLLIN)) return 1;
        uint64_t ticks;
        if (read(timer, &ticks, sizeof(ticks)) != sizeof(ticks)) continue;
        // Avoid a tight retry loop if another operation owns the engine lock.
        floor = time(NULL) + 900;
        run_update(ctl);
    }
}
