// Moves the focus down by one, as the remote does. There is no public way to do that from within an app; this is the request UIKit itself makes.
#import <UIKit/UIKit.h>

@interface _UIFocusMovementInfo : NSObject
- (instancetype)initWithHeading:(UIFocusHeading)heading linearHeading:(NSUInteger)linear isInitial:(BOOL)initial shouldLoadScrollableContainer:(BOOL)load looping:(BOOL)looping groupFilter:(NSInteger)filter;
@end
@interface _UIFocusSearchInfo : NSObject
+ (instancetype)defaultInfo;
@end
@interface _UIFocusMovementRequest : NSObject
- (instancetype)initWithFocusSystem:(UIFocusSystem *)system;
@property (nonatomic, copy) _UIFocusMovementInfo *movementInfo;
@property (nonatomic, strong) _UIFocusSearchInfo *searchInfo;
@end
@interface UIFocusSystem (Bench)
- (BOOL)_performFocusMovement:(_UIFocusMovementRequest *)request;
@end

__attribute__((visibility("default"), used)) bool bench_down(UIFocusSystem *system) {
  _UIFocusMovementRequest *request = [[NSClassFromString(@"_UIFocusMovementRequest") alloc] initWithFocusSystem:system];
  request.movementInfo = [[NSClassFromString(@"_UIFocusMovementInfo") alloc] initWithHeading:UIFocusHeadingDown linearHeading:0 isInitial:YES shouldLoadScrollableContainer:YES looping:NO groupFilter:0];
  request.searchInfo = [NSClassFromString(@"_UIFocusSearchInfo") defaultInfo];
  return [system _performFocusMovement:request];
}
