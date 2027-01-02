#import <UIKit/UIKit.h>
#import <Preferences/PSViewController.h>
#import <objc/runtime.h>
#import <objc/message.h>

static NSString *const kLuxCarPrefsPath = @"/var/mobile/Library/Preferences/com.luxcar.hud.plist";

@interface LuxCarAppPickerController : PSViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray<NSDictionary *> *installedApps;
@property (nonatomic, strong) NSMutableSet<NSString *> *selectedBundleIDs;
@end

@implementation LuxCarAppPickerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"App hiển thị trên CarPlay";

    self.selectedBundleIDs = [NSMutableSet set];
    [self loadSavedSelection];
    [self loadInstalledApps];

    self.tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleInsetGrouped];
    self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    self.tableView.dataSource = self;
    self.tableView.delegate = self;
    [self.view addSubview:self.tableView];
}

- (void)loadSavedSelection {
    NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:kLuxCarPrefsPath];
    NSArray *saved = [dict[@"selectedCarPlayApps"] isKindOfClass:[NSArray class]] ? dict[@"selectedCarPlayApps"] : nil;
    if (saved) {
        for (id item in saved) {
            if ([item isKindOfClass:[NSString class]]) {
                [self.selectedBundleIDs addObject:(NSString *)item];
            }
        }
    } else {
        // Default CarPlay / CarBridge apps
        [self.selectedBundleIDs addObjectsFromArray:@[
            @"com.google.Maps",
            @"vn.vietmap.live",
            @"com.google.ios.youtube",
            @"com.spotify.client",
            @"vn.com.vng.zingmp3",
            @"com.apple.Music",
            @"com.nct.nhaccuatui"
        ]];
    }
}

- (void)saveSelection {
    NSDictionary *existing = [NSDictionary dictionaryWithContentsOfFile:kLuxCarPrefsPath];
    NSMutableDictionary *dict = [existing isKindOfClass:[NSDictionary class]] ? [existing mutableCopy] : [NSMutableDictionary dictionary];
    NSArray<NSString *> *arr = [[self.selectedBundleIDs allObjects] sortedArrayUsingSelector:@selector(compare:)];
    dict[@"selectedCarPlayApps"] = arr;
    [dict writeToFile:kLuxCarPrefsPath atomically:YES];

    NSUserDefaults *suite = [[NSUserDefaults alloc] initWithSuiteName:@"com.luxcar.hud"];
    [suite setObject:arr forKey:@"selectedCarPlayApps"];
    [suite synchronize];

    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                         CFSTR("com.luxcar.hud/prefsChanged"),
                                         NULL, NULL, YES);
}

- (void)loadInstalledApps {
    NSMutableArray<NSDictionary *> *list = [NSMutableArray array];
    @try {
        Class wsCls = objc_getClass("LSApplicationWorkspace");
        if (wsCls) {
            id ws = ((id (*)(id, SEL))objc_msgSend)(wsCls, @selector(defaultWorkspace));
            SEL allSel = NSSelectorFromString(@"allInstalledApplications");
            if (ws && [ws respondsToSelector:allSel]) {
                NSArray *proxies = ((id (*)(id, SEL))objc_msgSend)(ws, allSel);
                NSSet *extraSystemAllowed = [NSSet setWithArray:@[@"com.apple.Music", @"com.apple.Maps"]];
                for (id proxy in proxies) {
                    NSString *bid = [proxy respondsToSelector:@selector(applicationIdentifier)]
                        ? ((id (*)(id, SEL))objc_msgSend)(proxy, @selector(applicationIdentifier)) : nil;
                    NSString *appType = [proxy respondsToSelector:@selector(applicationType)]
                        ? ((id (*)(id, SEL))objc_msgSend)(proxy, @selector(applicationType)) : @"";
                    if (bid.length == 0) continue;
                    BOOL isUser = [appType isEqualToString:@"User"];
                    if (!isUser && ![extraSystemAllowed containsObject:bid]) continue;

                    NSString *name = nil;
                    SEL locSel = NSSelectorFromString(@"localizedName");
                    if ([proxy respondsToSelector:locSel]) {
                        name = ((id (*)(id, SEL))objc_msgSend)(proxy, locSel);
                    }
                    if (name.length == 0) name = bid;
                    [list addObject:@{ @"bundleID": bid, @"name": name }];
                }
            }
        }
    } @catch (NSException *ex) {}

    // Sort: selected apps first, then alphabetical
    [list sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        BOOL selA = [self.selectedBundleIDs containsObject:a[@"bundleID"]];
        BOOL selB = [self.selectedBundleIDs containsObject:b[@"bundleID"]];
        if (selA != selB) return selA ? NSOrderedAscending : NSOrderedDescending;
        return [a[@"name"] localizedCaseInsensitiveCompare:b[@"name"]];
    }];
    self.installedApps = list;
}

- (UIImage *)iconForBundleID:(NSString *)bundleID {
    SEL iconSel = NSSelectorFromString(@"_applicationIconImageForBundleIdentifier:format:scale:");
    if ([[UIImage class] respondsToSelector:iconSel]) {
        CGFloat scale = [UIScreen mainScreen].scale;
        return ((UIImage * (*)(id, SEL, id, int, CGFloat))objc_msgSend)([UIImage class], iconSel, bundleID, 0, scale);
    }
    return nil;
}

#pragma mark - UITableViewDataSource

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.installedApps.count;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return [NSString stringWithFormat:@"Chọn app hiển thị & ra lệnh trên CarPlay (%lu đã chọn)", (unsigned long)self.selectedBundleIDs.count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const kCellID = @"LuxCarAppCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:kCellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:kCellID];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    NSDictionary *info = self.installedApps[indexPath.row];
    NSString *bid = info[@"bundleID"];
    cell.textLabel.text = info[@"name"];
    cell.detailTextLabel.text = bid;
    cell.detailTextLabel.textColor = [UIColor secondaryLabelColor];
    cell.imageView.image = [self iconForBundleID:bid];

    UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
    sw.on = [self.selectedBundleIDs containsObject:bid];
    sw.tag = indexPath.row;
    [sw addTarget:self action:@selector(toggleAppSwitch:) forControlEvents:UIControlEventValueChanged];
    cell.accessoryView = sw;
    return cell;
}

- (void)toggleAppSwitch:(UISwitch *)sw {
    if (sw.tag < 0 || sw.tag >= (NSInteger)self.installedApps.count) return;
    NSString *bid = self.installedApps[sw.tag][@"bundleID"];
    if (sw.isOn) {
        [self.selectedBundleIDs addObject:bid];
    } else {
        [self.selectedBundleIDs removeObject:bid];
    }
    [self saveSelection];
    [self.tableView reloadSectionIndexTitles];
}

@end
