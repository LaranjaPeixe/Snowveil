// SPDX-License-Identifier: GPL-3.0-only
// Resolve a test-only hosts entry with Android's local resolver. Exercise both
// address families without ever sending a packet to a non-loopback address.
#include <arpa/inet.h>
#include <assert.h>
#include <errno.h>
#include <netdb.h>
#include <string.h>
#include <unistd.h>

static void check(int family, const char *address) {
    struct addrinfo hints = {.ai_family = family, .ai_socktype = SOCK_STREAM};
    struct addrinfo *list;
    assert(!getaddrinfo("block.test", "43210", &hints, &list));
    char ip[INET6_ADDRSTRLEN];
    assert(!getnameinfo(list->ai_addr, list->ai_addrlen, ip, sizeof(ip), NULL, 0, NI_NUMERICHOST));
    assert(!strcmp(ip, address));
    int fd = socket(family, SOCK_STREAM, 0);
    assert(fd >= 0);
    assert(connect(fd, list->ai_addr, list->ai_addrlen) == -1 && errno == ECONNREFUSED);
    close(fd);
    fd = socket(family, SOCK_DGRAM, 0);
    assert(fd >= 0);
    assert(sendto(fd, "x", 1, 0, list->ai_addr, list->ai_addrlen) == -1 && errno == EPERM);
    close(fd);
    freeaddrinfo(list);
}

int main(void) {
    alarm(5);
    check(AF_INET, "127.83.86.1");
    check(AF_INET6, "::ffff:127.83.86.1");
    return 0;
}
