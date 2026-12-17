// User-space Core Audio plug-in (AudioServerPlugIn) with two mono 48 kHz devices:
//   "iPhone Microphone"   visible input device that any Mac app can select
//   "Phone Trackpad Feed" hidden output device that only the Phone Trackpad app looks up
// Samples written to the feed appear on the microphone. Without a feed the microphone is silent.
// It does no networking, no file access and no allocation after loading.
#include <CoreAudio/AudioServerPlugIn.h>
#include <mach/mach_time.h>
#include <math.h>
#include <pthread.h>
#include <stdatomic.h>
#include <string.h>

enum { kMic = 2, kMicStream = 3, kFeed = 4, kFeedStream = 5 };
// Feed and input are independent HAL callbacks. Read completed blocks even
// when the microphone runs first. 1024 frames = 21.3 ms at 48 kHz.
enum { kRing = 16384, kPeriod = 16384, kInputDelay = 1024 };
static const Float64 kRate = 48000.0;

static AudioServerPlugInDriverInterface gInterface;
static AudioServerPlugInDriverInterface *gInterfacePtr = &gInterface;
static AudioServerPlugInDriverRef gDriver = &gInterfacePtr;
static atomic_uint gRefs = 1;

static pthread_mutex_t gLock = PTHREAD_MUTEX_INITIALIZER;
static UInt32 gRunning[2]; // mic, feed; guarded by gLock
static Float64 gTicksPerFrame;
static _Atomic UInt64 gAnchor, gSeed = 1;
static _Atomic Float32 gSamples[kRing];
static _Atomic SInt64 gStart, gEnd; // valid sample times are [gStart, gEnd)

static Boolean isDevice(AudioObjectID o) { return o == kMic || o == kFeed; }
static Boolean isStream(AudioObjectID o) { return o == kMicStream || o == kFeedStream; }

static AudioStreamBasicDescription format(void) {
    return (AudioStreamBasicDescription){kRate, kAudioFormatLinearPCM,
        kAudioFormatFlagIsFloat | kAudioFormatFlagsNativeEndian | kAudioFormatFlagIsPacked, 4, 1, 4, 1, 32, 0};
}

// MARK: Properties. With out == NULL only the size is reported.

#define PUT(T, V) do { if (out) { if (size < sizeof(T)) return kAudioHardwareBadPropertySizeError; *(T *)out = (V); } *outSize = sizeof(T); return 0; } while (0)
#define PUT_STRING(S) do { if (out) { if (size < sizeof(CFStringRef)) return kAudioHardwareBadPropertySizeError; *(CFStringRef *)out = CFRetain(CFSTR(S)); } *outSize = sizeof(CFStringRef); return 0; } while (0)

static OSStatus putIDs(const AudioObjectID *ids, UInt32 n, UInt32 size, UInt32 *outSize, void *out) {
    if (out) { if (n > size / sizeof(AudioObjectID)) n = size / sizeof(AudioObjectID); memcpy(out, ids, n * sizeof(AudioObjectID)); }
    *outSize = n * sizeof(AudioObjectID);
    return 0;
}

static OSStatus plugInProperty(const AudioObjectPropertyAddress *a, UInt32 qSize, const void *q, UInt32 size, UInt32 *outSize, void *out) {
    static const AudioObjectID devices[] = {kMic, kFeed};
    switch (a->mSelector) {
    case kAudioObjectPropertyBaseClass: PUT(AudioClassID, kAudioObjectClassID);
    case kAudioObjectPropertyClass: PUT(AudioClassID, kAudioPlugInClassID);
    case kAudioObjectPropertyOwner: PUT(AudioObjectID, kAudioObjectUnknown);
    case kAudioObjectPropertyManufacturer: PUT_STRING("Phone Trackpad");
    case kAudioPlugInPropertyResourceBundle: PUT_STRING("");
    case kAudioObjectPropertyOwnedObjects:
    case kAudioPlugInPropertyDeviceList: return putIDs(devices, 2, size, outSize, out);
    case kAudioPlugInPropertyTranslateUIDToDevice: {
        AudioObjectID found = kAudioObjectUnknown;
        if (out) {
            if (qSize != sizeof(CFStringRef) || !q) return kAudioHardwareBadPropertySizeError;
            CFStringRef uid = *(const CFStringRef *)q;
            if (uid && CFEqual(uid, CFSTR("PhoneTrackpadMicrophone"))) found = kMic;
            if (uid && CFEqual(uid, CFSTR("PhoneTrackpadFeed"))) found = kFeed;
        }
        PUT(AudioObjectID, found);
    }
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus deviceProperty(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 size, UInt32 *outSize, void *out) {
    const Boolean mic = o == kMic;
    const AudioObjectID stream = mic ? kMicStream : kFeedStream;
    const Boolean scopeHasStream = a->mScope == kAudioObjectPropertyScopeGlobal
        || a->mScope == (mic ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput);
    switch (a->mSelector) {
    case kAudioObjectPropertyBaseClass: PUT(AudioClassID, kAudioObjectClassID);
    case kAudioObjectPropertyClass: PUT(AudioClassID, kAudioDeviceClassID);
    case kAudioObjectPropertyOwner: PUT(AudioObjectID, kAudioObjectPlugInObject);
    case kAudioObjectPropertyName: if (mic) PUT_STRING("iPhone Microphone"); PUT_STRING("Phone Trackpad Feed");
    case kAudioObjectPropertyManufacturer: PUT_STRING("Phone Trackpad");
    case kAudioDevicePropertyDeviceUID: if (mic) PUT_STRING("PhoneTrackpadMicrophone"); PUT_STRING("PhoneTrackpadFeed");
    case kAudioDevicePropertyModelUID: PUT_STRING("PhoneTrackpadAudio");
    case kAudioObjectPropertyOwnedObjects:
    case kAudioDevicePropertyStreams: return putIDs(&stream, scopeHasStream ? 1 : 0, size, outSize, out);
    case kAudioObjectPropertyControlList: *outSize = 0; return 0;
    case kAudioDevicePropertyRelatedDevices: return putIDs(&o, 1, size, outSize, out);
    case kAudioDevicePropertyTransportType: PUT(UInt32, kAudioDeviceTransportTypeVirtual);
    case kAudioDevicePropertyClockDomain: PUT(UInt32, 0);
    case kAudioDevicePropertyDeviceIsAlive: PUT(UInt32, 1);
    case kAudioDevicePropertyDeviceIsRunning: {
        pthread_mutex_lock(&gLock);
        UInt32 running = gRunning[mic ? 0 : 1] > 0;
        pthread_mutex_unlock(&gLock);
        PUT(UInt32, running);
    }
    case kAudioDevicePropertyIsHidden: PUT(UInt32, mic ? 0 : 1);
    case kAudioDevicePropertyDeviceCanBeDefaultDevice: PUT(UInt32, mic && a->mScope == kAudioObjectPropertyScopeInput);
    case kAudioDevicePropertyDeviceCanBeDefaultSystemDevice: PUT(UInt32, 0);
    case kAudioDevicePropertyLatency: PUT(UInt32, mic ? kInputDelay : 0);
    case kAudioDevicePropertySafetyOffset: PUT(UInt32, 0);
    case kAudioDevicePropertyZeroTimeStampPeriod: PUT(UInt32, kPeriod);
    case kAudioDevicePropertyNominalSampleRate: PUT(Float64, kRate);
    case kAudioDevicePropertyAvailableNominalSampleRates: PUT(AudioValueRange, ((AudioValueRange){kRate, kRate}));
    case kAudioDevicePropertyPreferredChannelsForStereo:
        if (out) { if (size < 8) return kAudioHardwareBadPropertySizeError; ((UInt32 *)out)[0] = ((UInt32 *)out)[1] = 1; }
        *outSize = 8; return 0;
    case kAudioDevicePropertyPreferredChannelLayout: {
        AudioChannelLayout l;
        memset(&l, 0, sizeof l);
        l.mChannelLayoutTag = kAudioChannelLayoutTag_Mono;
        l.mChannelDescriptions[0].mChannelLabel = kAudioChannelLabel_Mono;
        PUT(AudioChannelLayout, l);
    }
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus streamProperty(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 size, UInt32 *outSize, void *out) {
    const Boolean mic = o == kMicStream;
    switch (a->mSelector) {
    case kAudioObjectPropertyBaseClass: PUT(AudioClassID, kAudioObjectClassID);
    case kAudioObjectPropertyClass: PUT(AudioClassID, kAudioStreamClassID);
    case kAudioObjectPropertyOwner: PUT(AudioObjectID, mic ? kMic : kFeed);
    case kAudioObjectPropertyOwnedObjects: *outSize = 0; return 0;
    case kAudioStreamPropertyIsActive: PUT(UInt32, 1);
    case kAudioStreamPropertyDirection: PUT(UInt32, mic ? 1 : 0);
    case kAudioStreamPropertyTerminalType: PUT(UInt32, mic ? kAudioStreamTerminalTypeMicrophone : kAudioStreamTerminalTypeSpeaker);
    case kAudioStreamPropertyStartingChannel: PUT(UInt32, 1);
    case kAudioStreamPropertyLatency: PUT(UInt32, 0);
    case kAudioStreamPropertyVirtualFormat:
    case kAudioStreamPropertyPhysicalFormat: PUT(AudioStreamBasicDescription, format());
    case kAudioStreamPropertyAvailableVirtualFormats:
    case kAudioStreamPropertyAvailablePhysicalFormats:
        PUT(AudioStreamRangedDescription, ((AudioStreamRangedDescription){format(), {kRate, kRate}}));
    }
    return kAudioHardwareUnknownPropertyError;
}

static OSStatus property(AudioObjectID o, const AudioObjectPropertyAddress *a, UInt32 qSize, const void *q, UInt32 size, UInt32 *outSize, void *out) {
    if (!a || !outSize) return kAudioHardwareIllegalOperationError;
    if (o == kAudioObjectPlugInObject) return plugInProperty(a, qSize, q, size, outSize, out);
    if (isDevice(o)) return deviceProperty(o, a, size, outSize, out);
    if (isStream(o)) return streamProperty(o, a, size, outSize, out);
    return kAudioHardwareBadObjectError;
}

static Boolean HasProperty(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a) {
    UInt32 size;
    return property(o, a, 0, NULL, 0, &size, NULL) == 0;
}
static OSStatus IsPropertySettable(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, Boolean *settable) {
    UInt32 size;
    if (!settable) return kAudioHardwareIllegalOperationError;
    *settable = false;
    return property(o, a, 0, NULL, 0, &size, NULL);
}
static OSStatus GetPropertyDataSize(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, UInt32 qSize, const void *q, UInt32 *outSize) {
    return property(o, a, qSize, q, 0, outSize, NULL);
}
static OSStatus GetPropertyData(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, UInt32 qSize, const void *q, UInt32 size, UInt32 *outSize, void *out) {
    return out ? property(o, a, qSize, q, size, outSize, out) : kAudioHardwareIllegalOperationError;
}
static OSStatus SetPropertyData(AudioServerPlugInDriverRef d, AudioObjectID o, pid_t pid, const AudioObjectPropertyAddress *a, UInt32 qSize, const void *q, UInt32 size, const void *data) {
    UInt32 s;
    OSStatus e = property(o, a, 0, NULL, 0, &s, NULL);
    return e ? e : kAudioHardwareUnsupportedOperationError;
}

// MARK: IO. Both devices share one clock, so their sample times can be compared.

static OSStatus StartIO(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client) {
    if (!isDevice(o)) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gLock);
    if (gRunning[0] + gRunning[1] == 0) {
        atomic_store(&gStart, 0);
        atomic_store(&gEnd, 0);
        atomic_store(&gAnchor, mach_absolute_time());
        atomic_fetch_add(&gSeed, 1);
    }
    gRunning[o == kMic ? 0 : 1]++;
    pthread_mutex_unlock(&gLock);
    return 0;
}

static OSStatus StopIO(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client) {
    if (!isDevice(o)) return kAudioHardwareBadObjectError;
    pthread_mutex_lock(&gLock);
    UInt32 *n = &gRunning[o == kMic ? 0 : 1];
    if (*n) (*n)--;
    // Don't drain the delay line into an open microphone after feed stop.
    if (o == kFeed && !*n) {
        atomic_store(&gStart, 0);
        atomic_store(&gEnd, 0);
    }
    pthread_mutex_unlock(&gLock);
    return 0;
}

static OSStatus GetZeroTimeStamp(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, Float64 *sample, UInt64 *host, UInt64 *seed) {
    if (!isDevice(o)) return kAudioHardwareBadObjectError;
    const UInt64 anchor = atomic_load(&gAnchor), now = mach_absolute_time();
    const Float64 ticks = gTicksPerFrame * kPeriod;
    const UInt64 n = now > anchor ? (UInt64)((Float64)(now - anchor) / ticks) : 0;
    *sample = (Float64)(n * kPeriod);
    *host = anchor + (UInt64)((Float64)n * ticks);
    *seed = atomic_load(&gSeed);
    return 0;
}

static OSStatus WillDoIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, UInt32 op, Boolean *will, Boolean *inPlace) {
    if (!isDevice(o)) return kAudioHardwareBadObjectError;
    if (will) *will = op == (o == kMic ? kAudioServerPlugInIOOperationReadInput : kAudioServerPlugInIOOperationWriteMix);
    if (inPlace) *inPlace = true;
    return 0;
}
static OSStatus BeginIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, UInt32 op, UInt32 n, const AudioServerPlugInIOCycleInfo *c) { return 0; }
static OSStatus EndIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, UInt32 client, UInt32 op, UInt32 n, const AudioServerPlugInIOCycleInfo *c) { return 0; }

static OSStatus DoIOOperation(AudioServerPlugInDriverRef d, AudioObjectID o, AudioObjectID stream, UInt32 client, UInt32 op, UInt32 n,
                              const AudioServerPlugInIOCycleInfo *cycle, void *main, void *secondary) {
    if (!isDevice(o)) return kAudioHardwareBadObjectError;
    if (!main || !cycle || n > kRing) return kAudioHardwareIllegalOperationError;
    Float32 *buffer = main;
    if (o == kFeed && op == kAudioServerPlugInIOOperationWriteMix) {
        const SInt64 t = (SInt64)cycle->mOutputTime.mSampleTime;
        if (t < 0) return 0;
        if (t != atomic_load(&gEnd)) { atomic_store(&gEnd, t); atomic_store(&gStart, t); } // gap: forget old audio
        for (UInt32 i = 0; i < n; i++) atomic_store_explicit(&gSamples[(t + i) % kRing], buffer[i], memory_order_relaxed);
        atomic_store(&gEnd, t + n);
    } else if (o == kMic && op == kAudioServerPlugInIOOperationReadInput) {
        const SInt64 t = (SInt64)cycle->mInputTime.mSampleTime - kInputDelay;
        const SInt64 start = atomic_load(&gStart), end = atomic_load(&gEnd);
        for (UInt32 i = 0; i < n; i++) {
            const SInt64 k = t + i;
            buffer[i] = k >= start && k < end && end - k <= kRing ? atomic_load_explicit(&gSamples[k % kRing], memory_order_relaxed) : 0;
        }
    }
    return 0;
}

// MARK: Plug-in plumbing

static OSStatus Initialize(AudioServerPlugInDriverRef d, AudioServerPlugInHostRef host) {
    mach_timebase_info_data_t tb;
    mach_timebase_info(&tb);
    gTicksPerFrame = 1e9 / kRate * tb.denom / tb.numer;
    return 0;
}
static OSStatus CreateDevice(AudioServerPlugInDriverRef d, CFDictionaryRef desc, const AudioServerPlugInClientInfo *c, AudioObjectID *out) { return kAudioHardwareUnsupportedOperationError; }
static OSStatus DestroyDevice(AudioServerPlugInDriverRef d, AudioObjectID o) { return kAudioHardwareUnsupportedOperationError; }
static OSStatus AddDeviceClient(AudioServerPlugInDriverRef d, AudioObjectID o, const AudioServerPlugInClientInfo *c) { return 0; }
static OSStatus RemoveDeviceClient(AudioServerPlugInDriverRef d, AudioObjectID o, const AudioServerPlugInClientInfo *c) { return 0; }
static OSStatus PerformConfigChange(AudioServerPlugInDriverRef d, AudioObjectID o, UInt64 action, void *info) { return 0; }
static OSStatus AbortConfigChange(AudioServerPlugInDriverRef d, AudioObjectID o, UInt64 action, void *info) { return 0; }

static ULONG AddRef(void *d) { return atomic_fetch_add(&gRefs, 1) + 1; }
static ULONG Release(void *d) {
    unsigned n = atomic_load(&gRefs); // the single static instance is never freed
    while (n > 0 && !atomic_compare_exchange_weak(&gRefs, &n, n - 1)) {}
    return n > 0 ? n - 1 : 0;
}
static HRESULT QueryInterface(void *d, REFIID iid, LPVOID *out) {
    if (!out) return E_POINTER;
    CFUUIDRef u = CFUUIDCreateFromUUIDBytes(NULL, iid);
    const Boolean ok = u && (CFEqual(u, IUnknownUUID) || CFEqual(u, kAudioServerPlugInDriverInterfaceUUID));
    if (u) CFRelease(u);
    *out = ok ? gDriver : NULL;
    if (!ok) return E_NOINTERFACE;
    AddRef(d);
    return S_OK;
}

static AudioServerPlugInDriverInterface gInterface = {
    NULL, QueryInterface, AddRef, Release, Initialize, CreateDevice, DestroyDevice, AddDeviceClient, RemoveDeviceClient,
    PerformConfigChange, AbortConfigChange, HasProperty, IsPropertySettable, GetPropertyDataSize, GetPropertyData, SetPropertyData,
    StartIO, StopIO, GetZeroTimeStamp, WillDoIOOperation, BeginIOOperation, DoIOOperation, EndIOOperation};

/// Named in Config/Driver-Info.plist.
__attribute__((visibility("default"))) void *PhoneTrackpadDriver_Create(CFAllocatorRef allocator, CFUUIDRef type) {
    return CFEqual(type, kAudioServerPlugInTypeUUID) ? gDriver : NULL;
}
