// cltest - minimal public-API CoreLocation client used to verify GeoShim end to end.
// Privacy: never prints the raw coordinate. It prints accuracy/age and, with
// --expect lat,lon, the distance to that point; the coordinate itself is printed
// only when it lies within 1 km of the expected (i.e. spoofed) point.
#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>

// Private: lets an entitled, bundle-less tool register with locationd under a
// system LocationBundle's identity (needs com.apple.locationd.effective_bundle).
@interface CLLocationManager (GSTestPrivate)
- (instancetype)initWithEffectiveBundlePath:(NSString *)path;
@end

@interface T : NSObject <CLLocationManagerDelegate>
@property CLLocationManager *m; @property CLLocation *expect; @property int n;
@end
@implementation T
- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)m {
    printf("auth=%d accuracyAuth=%ld\n", m.authorizationStatus, (long)m.accuracyAuthorization);
    fflush(stdout);
}
- (void)locationManager:(CLLocationManager *)m didUpdateLocations:(NSArray<CLLocation *> *)locs {
    for (CLLocation *l in locs) {
        self.n++;
        double age = -[l.timestamp timeIntervalSinceNow];
        BOOL sim = NO, acc = NO;
        CLLocationSourceInformation *si = l.sourceInformation;  // deployment target is 15.0
        if (si) { sim = si.isSimulatedBySoftware; acc = si.isProducedByAccessory; }
        printf("fix#%d valid=%d hacc=%.0f age=%.1fs simulated=%d accessory=%d srcinfo=%s",
               self.n, CLLocationCoordinate2DIsValid(l.coordinate), l.horizontalAccuracy, age,
               sim, acc, si ? "yes" : "nil");
        if (self.expect) {
            double d = [l distanceFromLocation:self.expect];
            printf(" dist_to_expected_m=%.0f", d);
            if (d < 1000) printf(" coord=%.5f,%.5f", l.coordinate.latitude, l.coordinate.longitude);
        }
        printf("\n"); fflush(stdout);
    }
}
- (void)locationManager:(CLLocationManager *)m didFailWithError:(NSError *)e {
    printf("error domain=%s code=%ld\n", e.domain.UTF8String, (long)e.code); fflush(stdout);
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        double secs = 20; CLLocation *expect = nil; NSString *bundle = nil;
        for (int i = 1; i < argc; i++) {
            if (!strcmp(argv[i], "--seconds") && i + 1 < argc) secs = atof(argv[++i]);
            else if (!strcmp(argv[i], "--bundle") && i + 1 < argc) bundle = @(argv[++i]);
            else if (!strcmp(argv[i], "--expect") && i + 1 < argc) {
                double la, lo; if (sscanf(argv[++i], "%lf,%lf", &la, &lo) == 2)
                    expect = [[CLLocation alloc] initWithLatitude:la longitude:lo];
            }
        }
        printf("servicesEnabled=%d\n", [CLLocationManager locationServicesEnabled]);
        T *t = [T new]; t.expect = expect;
        t.m = bundle ? [[CLLocationManager alloc] initWithEffectiveBundlePath:bundle] : [CLLocationManager new];
        t.m.delegate = t;
        t.m.desiredAccuracy = kCLLocationAccuracyBest;
        [t.m startUpdatingLocation];
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:secs]];
        [t.m stopUpdatingLocation];
        printf("done fixes=%d\n", t.n);
        return t.n > 0 ? 0 : 3;
    }
}
