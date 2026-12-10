// cltest - minimal public-API CoreLocation client used to verify GeoShim end to end.
// Privacy: never prints the raw coordinate. It prints accuracy/age and, with
// --expect lat,lon, the distance to that point; the coordinate itself is printed
// only when it lies within 1 km of the expected (i.e. spoofed) point.
#import <Foundation/Foundation.h>
#import <CoreLocation/CoreLocation.h>
#import <objc/runtime.h>

// --trace: count which CLLocation initialisers build incoming fixes in THIS
// process, to learn the client transport on this iOS version.
static IMP gOrigDecCls, gOrigDecClss, gOrigDecKey; static int gDecLogs; static BOOL gDecOn;
static NSData *gLastLocData;
static void tr_logDec(const char *how, NSString *key, id v) {
    if ([v isKindOfClass:[NSDictionary class]] && [v[@"Locations"] isKindOfClass:[NSData class]]) gLastLocData = v[@"Locations"];
    if (!gDecOn || gDecLogs++ >= 40) return;
    printf("trace: unarchive %s key=%s -> %s", how, key.UTF8String, class_getName([v class]));
    if ([v isKindOfClass:[NSData class]]) printf(" len=%lu", (unsigned long)[v length]);
    if ([v isKindOfClass:[NSArray class]]) { printf(" n=%lu", (unsigned long)[v count]);
        id e = [v firstObject]; if (e) printf(" first=%s", class_getName([e class]));
        if ([e isKindOfClass:[NSData class]]) printf(" len=%lu", (unsigned long)[e length]); }
    if ([v isKindOfClass:[NSDictionary class]]) { printf(" keys=");
        for (id k in v) { id x = v[k]; printf("%s:%s", [[k description] UTF8String], class_getName([x class]));
            if ([x isKindOfClass:[NSData class]]) printf("(len=%lu)", (unsigned long)[x length]);
            if ([x isKindOfClass:[NSArray class]] && [x count]) { id e = [x firstObject];
                printf("(n=%lu first=%s", (unsigned long)[x count], class_getName([e class]));
                if ([e isKindOfClass:[NSData class]]) printf(" len=%lu", (unsigned long)[e length]);
                printf(")"); }
            printf(","); } }
    printf("\n"); fflush(stdout);
}
static id tr_decCls(id self, SEL _cmd, Class c, NSString *k) {
    id v = ((id (*)(id, SEL, Class, NSString *))gOrigDecCls)(self, _cmd, c, k); tr_logDec("ofClass", k, v); return v; }
static id tr_decClss(id self, SEL _cmd, NSSet *c, NSString *k) {
    id v = ((id (*)(id, SEL, NSSet *, NSString *))gOrigDecClss)(self, _cmd, c, k); tr_logDec("ofClasses", k, v); return v; }
static id tr_decKey(id self, SEL _cmd, NSString *k) {
    id v = ((id (*)(id, SEL, NSString *))gOrigDecKey)(self, _cmd, k); tr_logDec("forKey", k, v); return v; }
static IMP gOrigInitCoder;
static int gCoderInits;
static id tr_initWithCoder(id self, SEL _cmd, NSCoder *c) {
    gCoderInits++;
    if (gCoderInits <= 2) printf("trace: -[CLLocation initWithCoder:] coder=%s\n", class_getName([c class]));
    return ((id (*)(id, SEL, NSCoder *))gOrigInitCoder)(self, _cmd, c);
}
static void tr_dumpInits(Class c) {
    unsigned n = 0; Method *ms = class_copyMethodList(c, &n);
    printf("trace: %s init methods:", class_getName(c));
    for (unsigned i = 0; i < n; i++) { const char *nm = sel_getName(method_getName(ms[i]));
        if (!strncmp(nm, "init", 4)) printf(" %s", nm); }
    printf("\n"); free(ms);
}
static BOOL gTrace;
__attribute__((unused)) static void tr_dumpAll(const char *cn) {
    Class c = objc_getClass(cn); if (!c) { printf("trace: no class %s\n", cn); return; }
    for (int meta = 0; meta < 2; meta++) {
        unsigned n = 0; Method *ms = class_copyMethodList(meta ? object_getClass(c) : c, &n);
        printf("trace: %s %s methods:", cn, meta ? "class" : "instance");
        for (unsigned i = 0; i < n; i++) printf(" %s(%s)", sel_getName(method_getName(ms[i])), method_getTypeEncoding(ms[i]));
        printf("\n"); free(ms);
    }
}
// Log every payload object the client pulls out of a CLConnectionMessage:
// key, class, and for NSData its length - never the content.
static IMP gOrigPayload; static int gPayloadLogs;
static id tr_payload(id self, SEL _cmd) {
    id p = ((id (*)(id, SEL))gOrigPayload)(self, _cmd);
    if (gPayloadLogs++ < 6) {
        NSString *nm = [self respondsToSelector:@selector(name)] ? [self performSelector:@selector(name)] : @"?";
        printf("trace: msg %s payload=%s", nm.UTF8String, class_getName([p class]));
        if ([p isKindOfClass:[NSDictionary class]]) for (id k in p) {
            id v = p[k]; printf(" [%s:%s", [[k description] UTF8String], class_getName([v class]));
            if ([v isKindOfClass:[NSData class]]) printf(" len=%lu", (unsigned long)[v length]);
            if ([v isKindOfClass:[NSArray class]]) { printf(" n=%lu", (unsigned long)[v count]);
                if ([v count]) { id e = [v firstObject]; printf(" first=%s", class_getName([e class]));
                    if ([e isKindOfClass:[NSData class]]) printf(" len=%lu", (unsigned long)[e length]); } }
            printf("]");
        }
        printf("\n"); fflush(stdout);
    }
    return p;
}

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
        if (gTrace && self.n == 3) {
            NSArray *st = [NSThread callStackSymbols];
            for (NSUInteger i = 0; i < st.count && i < 25; i++) printf("trace-stack: %s\n", [st[i] UTF8String]);
            printf("trace: class=%s coderInits=%d\n", class_getName([l class]), gCoderInits);
            NSData *d = gLastLocData; const uint8_t *b = d.bytes;
            struct { const char *n; double v; } f[] = {
                {"lat", l.coordinate.latitude}, {"lon", l.coordinate.longitude}, {"hacc", l.horizontalAccuracy},
                {"alt", l.altitude}, {"vacc", l.verticalAccuracy}, {"speed", l.speed}, {"course", l.course},
                {"ts", l.timestamp.timeIntervalSinceReferenceDate}, {"ellAlt", l.ellipsoidalAltitude} };
            printf("trace: struct len=%lu fields:", (unsigned long)d.length);
            for (unsigned k = 0; k < sizeof f / sizeof f[0]; k++)
                for (NSUInteger o = 0; o + 8 <= d.length; o += 4) { double x; memcpy(&x, b + o, 8);
                    if (x == f[k].v) printf(" %s@%lu", f[k].n, (unsigned long)o); }
            // near-equal doubles to lat/lon (e.g. a raw coordinate copy), offsets only
            for (NSUInteger o = 0; o + 8 <= d.length; o += 4) { double x; memcpy(&x, b + o, 8);
                if (x != l.coordinate.latitude && fabs(x - l.coordinate.latitude) < 0.01) printf(" ~lat@%lu", (unsigned long)o);
                if (x != l.coordinate.longitude && fabs(x - l.coordinate.longitude) < 0.01) printf(" ~lon@%lu", (unsigned long)o); }
            for (NSUInteger o = 0; o + 4 <= d.length; o += 4) { int32_t iv; memcpy(&iv, b + o, 4);
                if (iv == (int32_t)l.floor.level && l.floor) printf(" floor@%lu", (unsigned long)o); }
            printf("\n");
        }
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
            else if (!strcmp(argv[i], "--trace")) gTrace = YES;
            else if (!strcmp(argv[i], "--bundle") && i + 1 < argc) bundle = @(argv[++i]);
            else if (!strcmp(argv[i], "--expect") && i + 1 < argc) {
                double la, lo; if (sscanf(argv[++i], "%lf,%lf", &la, &lo) == 2)
                    expect = [[CLLocation alloc] initWithLatitude:la longitude:lo];
            }
        }
        if (gTrace) {
            tr_dumpInits([CLLocation class]);
            Class li = objc_getClass("CLLocationInternal"); if (li) tr_dumpInits(li);
            Class ku = [NSKeyedUnarchiver class];
            gOrigDecCls = method_setImplementation(class_getInstanceMethod(ku, @selector(decodeObjectOfClass:forKey:)), (IMP)tr_decCls);
            gOrigDecClss = method_setImplementation(class_getInstanceMethod(ku, @selector(decodeObjectOfClasses:forKey:)), (IMP)tr_decClss);
            gOrigDecKey = method_setImplementation(class_getInstanceMethod(ku, @selector(decodeObjectForKey:)), (IMP)tr_decKey);
            Class cm = objc_getClass("CLConnectionMessage");
            Method pm = cm ? class_getInstanceMethod(cm, sel_registerName("payload")) : NULL;
            if (pm) gOrigPayload = method_setImplementation(pm, (IMP)tr_payload);
            else printf("trace: CLConnectionMessage has no -payload\n");
            Method m = class_getInstanceMethod([CLLocation class], @selector(initWithCoder:));
            gOrigInitCoder = method_setImplementation(m, (IMP)tr_initWithCoder);
        }
        printf("servicesEnabled=%d\n", [CLLocationManager locationServicesEnabled]);
        T *t = [T new]; t.expect = expect;
        t.m = bundle ? [[CLLocationManager alloc] initWithEffectiveBundlePath:bundle] : [CLLocationManager new];
        t.m.delegate = t;
        t.m.desiredAccuracy = kCLLocationAccuracyBest;
        [t.m startUpdatingLocation];
        gDecOn = gTrace;
        [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:secs]];
        [t.m stopUpdatingLocation];
        printf("done fixes=%d\n", t.n);
        return t.n > 0 ? 0 : 3;
    }
}
