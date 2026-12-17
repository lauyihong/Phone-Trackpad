// Loads the built driver bundle inside this test process and drives it with a fake audio cycle.
// It is never installed and coreaudiod is not involved. Usage: driver BUNDLE MIC_UID FEED_UID
#include <CoreAudio/AudioServerPlugIn.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static int failures;
static void check(int ok, const char *name) { printf("%s %s\n", ok ? "PASS" : "FAIL", name); failures += !ok; }
static AudioServerPlugInDriverRef d;

static UInt32 number(AudioObjectID o, UInt32 selector, UInt32 scope) {
    AudioObjectPropertyAddress a = {selector, scope, 0};
    UInt32 v = 0xdead, size = 0;
    return (*d)->GetPropertyData(d, o, 0, &a, 0, NULL, sizeof v, &size, &v) ? 0xdead : size ? v : 0;
}
static AudioObjectID device(const char *uid) {
    AudioObjectPropertyAddress a = {kAudioPlugInPropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal, 0};
    CFStringRef s = CFStringCreateWithCString(NULL, uid, kCFStringEncodingUTF8);
    AudioObjectID id = 0; UInt32 size;
    (*d)->GetPropertyData(d, kAudioObjectPlugInObject, 0, &a, sizeof s, &s, sizeof id, &size, &id);
    CFRelease(s);
    return id;
}
static void io(AudioObjectID o, UInt32 op, double t, UInt32 n, float *buffer) {
    AudioServerPlugInIOCycleInfo c = {0};
    c.mInputTime.mSampleTime = c.mOutputTime.mSampleTime = t;
    (*d)->DoIOOperation(d, o, o + 1, 1, op, n, &c, buffer, NULL);
}

int main(int argc, char **argv) {
    if (argc < 4) return 2;
    CFURLRef url = CFURLCreateFromFileSystemRepresentation(NULL, (const UInt8 *)argv[1], (CFIndex)strlen(argv[1]), true);
    CFPlugInRef plug = CFPlugInCreate(NULL, url);
    CFArrayRef factories = plug ? CFPlugInFindFactoriesForPlugInTypeInPlugIn(kAudioServerPlugInTypeUUID, plug) : NULL;
    check(factories && CFArrayGetCount(factories) == 1, "Info.plist declares one audio server factory");
    if (failures) return 1;
    IUnknownVTbl **unknown = CFPlugInInstanceCreate(NULL, CFArrayGetValueAtIndex(factories, 0), kAudioServerPlugInTypeUUID);
    check(unknown && (*unknown)->QueryInterface(unknown, CFUUIDGetUUIDBytes(kAudioServerPlugInDriverInterfaceUUID), (LPVOID *)&d) == S_OK && d, "driver interface loads");
    if (failures) return 1;
    AudioServerPlugInHostInterface host = {0};
    check((*d)->Initialize(d, &host) == 0, "initialize");

    const AudioObjectID mic = device(argv[2]), feed = device(argv[3]);
    const UInt32 G = kAudioObjectPropertyScopeGlobal, I = kAudioObjectPropertyScopeInput, O = kAudioObjectPropertyScopeOutput;
    check(mic && feed && mic != feed && !device("nope"), "UIDs match the ones the Mac app uses");
    check(number(mic, kAudioDevicePropertyIsHidden, G) == 0 && number(mic, kAudioDevicePropertyDeviceCanBeDefaultDevice, I) == 1, "microphone is visible and selectable as input");
    check(number(feed, kAudioDevicePropertyIsHidden, G) == 1 && number(feed, kAudioDevicePropertyDeviceCanBeDefaultDevice, O) == 0, "feed is hidden and cannot become the default output");
    check(number(mic, kAudioDevicePropertyStreams, I) == mic + 1 && number(mic, kAudioDevicePropertyStreams, O) == 0, "microphone has input only");
    check(number(feed, kAudioDevicePropertyStreams, O) == feed + 1 && number(feed, kAudioDevicePropertyStreams, I) == 0, "feed has output only");

    const UInt32 selectors[] = {'bcls', 'clas', 'stdv', 'ownd', 'lnam', 'lmak', 'uid ', 'muid', 'tran', 'akin', 'clkd', 'livn', 'goin', 'dflt', 'sflt',
        'ltnc', 'stm#', 'ctrl', 'saft', 'nsrt', 'nsr#', 'hidn', 'dch2', 'srnd', 'ring', 'sact', 'sdir', 'term', 'schn', 'sfmt', 'sfma', 'pft ', 'pfta', 'dev#', 'uidd', 'rsrc'};
    int consistent = 1, found = 0;
    for (AudioObjectID o = 0; o < 8; o++) for (size_t i = 0; i < sizeof selectors / 4; i++) {
        AudioObjectPropertyAddress a = {selectors[i], G, 0};
        UInt32 size = 0, got = 0; Boolean settable = true;
        Boolean has = (*d)->HasProperty(d, o, 0, &a);
        OSStatus e = (*d)->GetPropertyDataSize(d, o, 0, &a, 0, NULL, &size);
        if (has != (e == 0)) consistent = 0;
        if (!has) continue;
        found++;
        CFStringRef q = CFSTR("x");
        void *exact = malloc(size + 1), *small = malloc(1);
        if ((*d)->GetPropertyData(d, o, 0, &a, sizeof q, &q, size, &got, exact) || got != size) consistent = 0;
        if (size && (*d)->GetPropertyData(d, o, 0, &a, sizeof q, &q, 0, &got, small) == 0 && got != 0) consistent = 0;
        if ((*d)->IsPropertySettable(d, o, 0, &a, &settable) || settable) consistent = 0;
        free(exact); free(small);
    }
    check(consistent && found > 60, "every property reports a consistent size and rejects short buffers");

    const UInt32 delay = number(mic, kAudioDevicePropertyLatency, I);
    check(delay == 1024 && number(feed, kAudioDevicePropertyLatency, O) == 0, "delay reported on input only");
    float in[512], out[512];
    for (int i = 0; i < 512; i++) in[i] = (i + 1) / 512.0f;
    (*d)->StartIO(d, mic, 1);
    io(mic, kAudioServerPlugInIOOperationReadInput, 0, 512, out);
    int ok = 1; for (int i = 0; i < 512; i++) ok &= out[i] == 0;
    check(ok, "microphone is silent without a feed");
    (*d)->StartIO(d, feed, 2);
    ok = 1;
    for (int c = 0; c < 200; c++) { // passes the ring end several times
        double t = 16000 + c * 512;
        for (int i = 0; i < 512; i++) in[i] = (float)(c * 512 + i);
        io(feed, kAudioServerPlugInIOOperationWriteMix, t, 512, in);
        io(mic, kAudioServerPlugInIOOperationReadInput, t + delay, 512, out);
        ok &= !memcmp(in, out, sizeof in);
    }
    check(ok, "fed samples reach the microphone unchanged across 200 cycles");
    io(mic, kAudioServerPlugInIOOperationReadInput, 16000 + 200 * 512 + delay, 512, out);
    ok = 1; for (int i = 0; i < 512; i++) ok &= out[i] == 0;
    check(ok, "silence, not a repeat, after the feed stops");
    io(feed, kAudioServerPlugInIOOperationWriteMix, 900000, 512, in);
    io(mic, kAudioServerPlugInIOOperationReadInput, 900000 - 512 + delay, 512, out);
    ok = 1; for (int i = 0; i < 512; i++) ok &= out[i] == 0;
    check(ok, "old audio is not replayed after a gap");

    // Independent HAL devices may consume each cycle before the producer runs.
    // A continuous nonzero feed must not yield permanent silence in that order.
    for (int frames = 128; frames <= 512; frames *= 2) {
        int received = 0, ordered = 1;
        for (int c = 0; c < 100; c++) {
            double t = 1000000 + frames * 1000 + c * frames;
            io(mic, kAudioServerPlugInIOOperationReadInput, t, frames, out);
            if (c >= 16 && out[0] != 0) received++;
            for (int i = 0; i < frames; i++) {
                int index = c * frames + i;
                float expected = index < (int)delay ? 0 : (float)(index + 1 - delay);
                if (out[i] != expected) ordered = 0;
                in[i] = (float)(index + 1);
            }
            io(feed, kAudioServerPlugInIOOperationWriteMix, t, frames, in);
        }
        printf("read first, %d frames: %d/84 non-silent blocks after warmup\n", frames, received);
        check(ordered, "read-first samples arrive in order after the declared latency");
        check(received == 84, "read-first scheduling delivers the feed");
    }

    (*d)->StopIO(d, feed, 2);
    io(mic, kAudioServerPlugInIOOperationReadInput, 1000000 + 512 * 1100, 512, out);
    ok = 1; for (int i = 0; i < 512; i++) ok &= out[i] == 0;
    check(ok, "last feed stop discards pending audio even while the microphone remains open");
    (*d)->StartIO(d, feed, 2);

    Float64 s1, s2; UInt64 h1, h2, seed1, seed2;
    (*d)->GetZeroTimeStamp(d, mic, 1, &s1, &h1, &seed1);
    usleep(700000);
    (*d)->GetZeroTimeStamp(d, feed, 2, &s2, &h2, &seed2);
    check(s2 - s1 >= 16384 && s2 - s1 <= 49152 && h2 > h1 && seed1 == seed2, "both devices share an advancing clock");
    (*d)->StopIO(d, mic, 1); (*d)->StopIO(d, feed, 2);
    check(number(mic, kAudioDevicePropertyDeviceIsRunning, G) == 0, "stop");
    return failures != 0;
}
