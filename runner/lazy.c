// Loaded into the model runner. Nearly half of Gemma's file is a lookup table with a small row for every word it knows.
// llama.cpp asks macOS to read the whole file into memory up front. Skipping that request means only the rows
// that get used are ever read, which saves 2.3 GB and changes nothing about the answers.
#include <stddef.h>
#include <sys/mman.h>

static int lazy_madvise(void *address, size_t length, int advice) {
    return advice == POSIX_MADV_WILLNEED ? 0 : posix_madvise(address, length, advice);
}

__attribute__((used, section("__DATA,__interpose"))) static struct { const void *ours, *theirs; } swap = {
    (const void *)lazy_madvise, (const void *)posix_madvise
};
