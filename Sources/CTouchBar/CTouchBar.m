#import "CTouchBar.h"
#import <dlfcn.h>

@interface NSTouchBar (CBPrivate)
+ (void)presentSystemModalTouchBar:(NSTouchBar *)bar placement:(long long)placement systemTrayItemIdentifier:(NSString *)ident;
+ (void)presentSystemModalFunctionBar:(NSTouchBar *)bar placement:(long long)placement systemTrayItemIdentifier:(NSString *)ident;
+ (void)dismissSystemModalTouchBar:(NSTouchBar *)bar;
+ (void)dismissSystemModalFunctionBar:(NSTouchBar *)bar;
@end

@interface NSTouchBarItem (CBPrivate)
+ (void)addSystemTrayItem:(NSTouchBarItem *)item;
@end

static void (*pSetPresence)(NSString *, BOOL) = NULL;
static void (*pShowsCloseBox)(BOOL) = NULL;

BOOL CBLoadPrivateAPI(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/DFRFoundation.framework/DFRFoundation", RTLD_LAZY);
    if (!h) return NO;
    pSetPresence = dlsym(h, "DFRElementSetControlStripPresenceForIdentifier");
    pShowsCloseBox = dlsym(h, "DFRSystemModalShowsCloseBoxWhenFrontMost");
    return pSetPresence != NULL;
}

void CBAddTrayItem(NSTouchBarItem *item) {
    if ([NSTouchBarItem respondsToSelector:@selector(addSystemTrayItem:)])
        [NSTouchBarItem addSystemTrayItem:item];
}

void CBSetTrayPresence(NSString *identifier, BOOL present) {
    if (pSetPresence) pSetPresence(identifier, present);
}

void CBPresentModal(NSTouchBar *bar, NSString *trayIdentifier) {
    if (pShowsCloseBox) pShowsCloseBox(NO);
    if ([NSTouchBar respondsToSelector:@selector(presentSystemModalTouchBar:placement:systemTrayItemIdentifier:)])
        [NSTouchBar presentSystemModalTouchBar:bar placement:1 systemTrayItemIdentifier:trayIdentifier];
    else if ([NSTouchBar respondsToSelector:@selector(presentSystemModalFunctionBar:placement:systemTrayItemIdentifier:)])
        [NSTouchBar presentSystemModalFunctionBar:bar placement:1 systemTrayItemIdentifier:trayIdentifier];
}

void CBDismissModal(NSTouchBar *bar) {
    if ([NSTouchBar respondsToSelector:@selector(dismissSystemModalTouchBar:)])
        [NSTouchBar dismissSystemModalTouchBar:bar];
    else if ([NSTouchBar respondsToSelector:@selector(dismissSystemModalFunctionBar:)])
        [NSTouchBar dismissSystemModalFunctionBar:bar];
}
