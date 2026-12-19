#ifndef WUQIN_NAMES_FIXTURE_NOTIFY_H
#define WUQIN_NAMES_FIXTURE_NOTIFY_H
#include <stdint.h>
#include <dispatch/dispatch.h>
#define NOTIFY_STATUS_OK 0
#define NOTIFY_STATUS_FAILED 1000000
uint32_t notify_register_dispatch(const char *name, int *token, dispatch_queue_t queue,
                                  void (^handler)(int));
uint32_t notify_post(const char *name);
uint32_t notify_cancel(int token);
#endif
