#import "LuxCarLogger.h"

static dispatch_queue_t LuxCarLogQueue(void) {
    static dispatch_queue_t q = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        q = dispatch_queue_create("com.luxcar.hud.logger", DISPATCH_QUEUE_SERIAL);
    });
    return q;
}

void LuxCarHUDLog(NSString *tag, NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *msg = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);

    dispatch_async(LuxCarLogQueue(), ^{
        NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"AIza[0-9A-Za-z_\\-]{20,}" options:0 error:nil];
        NSString *safeMsg = [regex stringByReplacingMatchesInString:msg options:0 range:NSMakeRange(0, msg.length) withTemplate:@"AIza***REDACTED***"];

        static NSDateFormatter *fmt = nil;
        static dispatch_once_t fmtToken;
        dispatch_once(&fmtToken, ^{
            fmt = [[NSDateFormatter alloc] init];
            fmt.dateFormat = @"HH:mm:ss.SSS";
        });
        NSString *line = [NSString stringWithFormat:@"[%@] [%@] %@\n", [fmt stringFromDate:[NSDate date]], tag ?: @"HUD", safeMsg];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        if (!data) return;

        NSString *dir = @"/var/mobile/Media/LuxCar";
        NSString *path = [dir stringByAppendingPathComponent:@"luxcar_hud.log"];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];

        if ([fm fileExistsAtPath:path]) {
            NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
            if ([attrs fileSize] > 256 * 1024) {
                [data writeToFile:path atomically:YES];
                return;
            }
            NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
            if (fh) {
                [fh seekToEndOfFile];
                [fh writeData:data];
                [fh closeFile];
                return;
            }
        }
        [data writeToFile:path atomically:YES];
    });
}
