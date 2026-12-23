#define _GNU_SOURCE
#include <pthread.h>
#include <stdatomic.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include "test_common.h"

struct record { uint32_t writer, seq; unsigned char payload[56]; };
_Static_assert(sizeof(struct record) == WIDTH, "record layout");
static struct record record_for(unsigned int writer, unsigned int seq)
{
	struct record rec = { .writer = writer, .seq = seq };
	for (size_t i = 0; i < sizeof(rec.payload); i++)
		rec.payload[i] = (writer * 71 + seq * 17 + (seq >> 8) + i * 23) & 255;
	return rec;
}

struct worker { unsigned int id, count; int fd; };
static atomic_bool stop;
static pthread_barrier_t start;
struct seen { unsigned char *bits; size_t bytes; };
static struct seen seen[WORKERS];
static pthread_mutex_t seen_lock = PTHREAD_MUTEX_INITIALIZER;

static void *writer(void *arg)
{
	struct worker *w = arg;
	pthread_barrier_wait(&start);
	while (!atomic_load(&stop)) {
		struct record rec = record_for(w->id, w->count);
		CHECK(write(w->fd, &rec, WIDTH) == WIDTH);
		w->count++;
	}
	close(w->fd);
	return NULL;
}

static void *reader(void *arg)
{
	struct worker *r = arg;
	pthread_barrier_wait(&start);
	for (;;) {
		struct record rec;
		ssize_t n = read(r->fd, &rec, WIDTH);
		if (!n)
			break;
		CHECK(n == WIDTH && rec.writer < WORKERS);
		struct record expected = record_for(rec.writer, rec.seq);
		CHECK(!memcmp(&rec, &expected, WIDTH));
		size_t index = rec.seq / 8;
		unsigned char bit = 1u << (rec.seq % 8);
		pthread_mutex_lock(&seen_lock);
		struct seen *s = &seen[rec.writer];
		if (index >= s->bytes) {
			size_t size = 2 * (index + 1);
			s->bits = realloc(s->bits, size);
			CHECK(s->bits);
			memset(s->bits + s->bytes, 0, size - s->bytes);
			s->bytes = size;
		}
		CHECK(!(s->bits[index] & bit));
		s->bits[index] |= bit;
		pthread_mutex_unlock(&seen_lock);
		r->count++;
	}
	close(r->fd);
	return NULL;
}

int main(void)
{
	test = "TC17";
	alarm(120);
	pthread_t wt[WORKERS], rt[WORKERS];
	struct worker w[WORKERS] = {0}, r[WORKERS] = {0};
	CHECK(pthread_barrier_init(&start, NULL, 2 * WORKERS + 1) == 0);
	for (unsigned int i = 0; i < WORKERS; ++i) {
		w[i].id = i;
		w[i].fd = device(PATH0, O_WRONLY);
		r[i].fd = device(PATH0, O_RDONLY);
		CHECK(pthread_create(&wt[i], NULL, writer, &w[i]) == 0);
		CHECK(pthread_create(&rt[i], NULL, reader, &r[i]) == 0);
	}
	pthread_barrier_wait(&start);
	struct timespec left = { .tv_sec = 60 };
	while (nanosleep(&left, &left) && errno == EINTR) {}
	atomic_store(&stop, 1);
	unsigned long sent = 0, got = 0;
	for (int i = 0; i < WORKERS; ++i) {
		CHECK(pthread_join(wt[i], NULL) == 0 && pthread_join(rt[i], NULL) == 0);
		CHECK(w[i].count && r[i].count);
		sent += w[i].count;
		got += r[i].count;
		for (unsigned int j = 0; j < w[i].count; ++j)
			CHECK(j / 8 < seen[i].bytes && (seen[i].bits[j / 8] & (1u << (j % 8))));
		free(seen[i].bits);
	}
	CHECK(sent == got);
	printf("4 writers + 4 readers, 60s: %lu records, %lu bytes\n", got, got * WIDTH);
}
