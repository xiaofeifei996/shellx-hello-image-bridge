#ifndef WUQIN_SHELLXHELLOBRIDGE_METADATA_H
#define WUQIN_SHELLXHELLOBRIDGE_METADATA_H

// Wakeups only: no URL, image, preference key or arbitrary payload is accepted.
// Completion means the native sync attempt returned, not that the file write succeeded.
#define WUQIN_SHELLX_METADATA_REQUEST "com.wuqin.shellxhellobridge.metadata.request"
#define WUQIN_SHELLX_METADATA_COMPLETED "com.wuqin.shellxhellobridge.metadata.completed"

#import <Foundation/Foundation.h>

// Each bar maps full SHELLX row IDs to {title, checkIcon}. Missing entries stay native.
NSArray<NSDictionary *> *wuqin_shellxsettingsnames_bars(void);

#endif
