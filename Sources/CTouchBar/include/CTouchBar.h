#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Cầu nối tới API Touch Bar riêng của macOS (DFRFoundation), nạp bằng dlopen.
BOOL CBLoadPrivateAPI(void);
void CBAddTrayItem(NSTouchBarItem *item);
void CBSetTrayPresence(NSString *identifier, BOOL present);
void CBPresentModal(NSTouchBar *bar, NSString *trayIdentifier);
void CBDismissModal(NSTouchBar *bar);

NS_ASSUME_NONNULL_END
