//
//  MCLogger.m
//  Mousecape
//

#import "MCLogger.h"
#import <AppKit/AppKit.h>
#include <os/lock.h>
#include <stdatomic.h>
#include <sys/stat.h>
#include <sys/sysctl.h>
#include <unistd.h>

static CFStringRef const preferenceDomain = CFSTR("com.sdmj76.Mousecape");
static CFStringRef const preferenceKey = CFSTR("MCDebugModeEnabled");
static NSString *const preferenceChanged = @"com.sdmj76.Mousecape.debugModeChanged";
static const off_t maxLogSize = 5 * 1024 * 1024;
static const unsigned long long maxTotalSize = 100 * 1024 * 1024;

static atomic_bool enabled;
static atomic_bool consoleEnabled;
static os_unfair_lock logLock = OS_UNFAIR_LOCK_INIT;
static FILE *logFile;
static NSISO8601DateFormatter *timestampFormatter;

NSURL *MCLoggerLogsDirectory(void) {
    return [NSURL fileURLWithPath:[NSHomeDirectory() stringByAppendingPathComponent:@"Library/Logs/Mousecape"]
                     isDirectory:YES];
}

static void pruneOldLogs(NSURL *directory) {
    NSFileManager *manager = NSFileManager.defaultManager;
    NSArray *keys = @[NSURLContentModificationDateKey, NSURLFileSizeKey, NSURLIsRegularFileKey];
    NSArray<NSURL *> *files = [manager contentsOfDirectoryAtURL:directory includingPropertiesForKeys:keys
                                                       options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    NSDate *cutoff = [NSDate dateWithTimeIntervalSinceNow:-24 * 60 * 60];
    NSMutableArray<NSURL *> *logs = [NSMutableArray array];
    for (NSURL *file in files) {
        if (![file.pathExtension isEqualToString:@"log"]) continue;
        NSDictionary *values = [file resourceValuesForKeys:keys error:nil];
        if (![values[NSURLIsRegularFileKey] boolValue] || !values[NSURLContentModificationDateKey]) continue;
        if ([values[NSURLContentModificationDateKey] compare:cutoff] == NSOrderedAscending) {
            [manager removeItemAtURL:file error:nil];
        } else {
            [logs addObject:file];
        }
    }

    [logs sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) {
        return [[b resourceValuesForKeys:keys error:nil][NSURLContentModificationDateKey]
                compare:[a resourceValuesForKeys:keys error:nil][NSURLContentModificationDateKey]];
    }];
    unsigned long long retainedSize = 0;
    for (NSURL *file in logs) {
        unsigned long long size = [[file resourceValuesForKeys:keys error:nil][NSURLFileSizeKey] unsignedLongLongValue];
        if (retainedSize + size > maxTotalSize - maxLogSize) {
            [manager removeItemAtURL:file error:nil];
        } else {
            retainedSize += size;
        }
    }
}

static NSString *systemValue(const char *key) {
    char value[256] = {0};
    size_t size = sizeof(value);
    if (sysctlbyname(key, value, &size, NULL, 0) == 0 && size < sizeof(value)) {
        return [NSString stringWithUTF8String:value] ?: @"unknown";
    }
    return @"unknown";
}

static NSString *timestamp(void) {
    if (!timestampFormatter) {
        timestampFormatter = [[NSISO8601DateFormatter alloc] init];
        timestampFormatter.formatOptions = NSISO8601DateFormatWithInternetDateTime | NSISO8601DateFormatWithFractionalSeconds;
    }
    return [timestampFormatter stringFromDate:NSDate.date];
}

static void closeLog(void) {
    if (!logFile) return;
    fclose(logFile);
    logFile = NULL;
}

/// Open a fresh file after a toggle, rotation, or removal from Finder.
static void ensureLogOpen(void) {
    if (logFile) {
        struct stat status;
        if (fstat(fileno(logFile), &status) == 0 && status.st_nlink > 0 && status.st_size < maxLogSize) return;
        closeLog();
    }

    NSURL *directory = MCLoggerLogsDirectory();
    NSFileManager *manager = NSFileManager.defaultManager;
    if (![manager createDirectoryAtURL:directory withIntermediateDirectories:YES attributes:nil error:nil]) return;
    pruneOldLogs(directory);

    NSProcessInfo *process = NSProcessInfo.processInfo;
    NSString *name = [NSString stringWithFormat:@"%@-%d-XXXXXX.log", process.processName, process.processIdentifier];
    NSURL *file = [directory URLByAppendingPathComponent:name];
    char *path = strdup(file.fileSystemRepresentation);
    if (!path) return;
    int fd = mkstemps(path, 4);
    if (fd >= 0) {
        logFile = fdopen(fd, "a");
        if (!logFile) {
            close(fd);
            unlink(path);
        }
    }
    free(path);
    if (!logFile) return;

    NSDictionary *info = NSBundle.mainBundle.infoDictionary;
    uint32_t displayCount = 0;
    CGGetActiveDisplayList(0, NULL, &displayCount);
    fprintf(logFile, "[%s] Mousecape Debug Mode | process=%s pid=%d version=%s build=%s log_schema=2\n",
            timestamp().UTF8String, process.processName.UTF8String, process.processIdentifier,
            [info[@"CFBundleShortVersionString"] UTF8String] ?: "unknown",
            [info[@"CFBundleVersion"] UTF8String] ?: "unknown");
    fprintf(logFile, "[%s] System | macOS=%s model=%s architecture=%s logicalCPUs=%lu RAM=%llu MiB activeDisplays=%u\n",
            timestamp().UTF8String, process.operatingSystemVersionString.UTF8String, systemValue("hw.model").UTF8String,
            systemValue("hw.machine").UTF8String, (unsigned long)process.processorCount,
            process.physicalMemory / (1024 * 1024), displayCount);
    fflush(logFile);
}

static void refreshSetting(void) {
    CFPreferencesSynchronize(preferenceDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    id value = CFBridgingRelease(CFPreferencesCopyValue(preferenceKey, preferenceDomain,
                                                       kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    BOOL requested = [value isKindOfClass:NSNumber.class] && [value boolValue];

    os_unfair_lock_lock(&logLock);
    atomic_store(&enabled, requested);
    if (requested) {
        ensureLogOpen();
    } else {
        closeLog();
    }
    os_unfair_lock_unlock(&logLock);
}

void MCLoggerStart(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [NSDistributedNotificationCenter.defaultCenter
            addObserverForName:preferenceChanged object:nil queue:NSOperationQueue.mainQueue
                    usingBlock:^(NSNotification *note) { refreshSetting(); }];

        NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
        NSDictionary<NSNotificationName, NSString *> *events = @{
            NSWorkspaceWillSleepNotification: @"System will sleep",
            NSWorkspaceDidWakeNotification: @"System woke",
            NSWorkspaceScreensDidSleepNotification: @"Displays slept",
            NSWorkspaceScreensDidWakeNotification: @"Displays woke",
            NSWorkspaceSessionDidResignActiveNotification: @"Session became inactive",
            NSWorkspaceSessionDidBecomeActiveNotification: @"Session became active",
            NSWorkspaceWillPowerOffNotification: @"System will shut down or log out"
        };
        for (NSNotificationName event in events) {
            NSString *message = events[event];
            [workspace addObserverForName:event object:nil queue:NSOperationQueue.mainQueue
                               usingBlock:^(NSNotification *note) { MCLoggerWriteString(message.UTF8String); }];
        }
        refreshSetting();
    });
}

void MCLoggerEnableConsole(void) {
    atomic_store(&consoleEnabled, true);
    refreshSetting();
}

void MCLoggerDisableConsole(void) {
    atomic_store(&consoleEnabled, false);
}

BOOL MCLoggerIsEnabled(void) {
    return atomic_load(&enabled);
}

BOOL MCLoggerSetEnabled(BOOL requested) {
    BOOL previous = MCLoggerIsEnabled();
    CFPreferencesSetValue(preferenceKey, requested ? kCFBooleanTrue : NULL, preferenceDomain,
                          kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (!CFPreferencesSynchronize(preferenceDomain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)) {
        CFPreferencesSetValue(preferenceKey, previous ? kCFBooleanTrue : NULL, preferenceDomain,
                              kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
        return NO;
    }
    refreshSetting();
    [NSDistributedNotificationCenter.defaultCenter postNotificationName:preferenceChanged object:nil
                                                               userInfo:nil deliverImmediately:YES];
    return YES;
}

BOOL MCLoggerShouldLog(void) {
    return MCLoggerIsEnabled() || atomic_load(&consoleEnabled);
}

void MCLoggerWrite(const char *format, ...) {
    if (!MCLoggerShouldLog()) return;

    os_unfair_lock_lock(&logLock);
    if (atomic_load(&consoleEnabled)) {
        va_list args;
        va_start(args, format);
        vfprintf(stdout, format, args);
        va_end(args);
        fputc('\n', stdout);
        fflush(stdout);
    }
    if (MCLoggerIsEnabled()) {
        ensureLogOpen();
        if (logFile) {
            fprintf(logFile, "[%s] ", timestamp().UTF8String);
            va_list args;
            va_start(args, format);
            vfprintf(logFile, format, args);
            va_end(args);
            fputc('\n', logFile);
            fflush(logFile);
        }
    }
    os_unfair_lock_unlock(&logLock);
}

void MCLoggerWriteString(const char *message) {
    MCLoggerWrite("%s", message);
}

void MCLoggerClose(void) {
    os_unfair_lock_lock(&logLock);
    atomic_store(&enabled, false);
    closeLog();
    os_unfair_lock_unlock(&logLock);
}
