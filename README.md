# Driver Tracker: Location Tracking with Offline Sync

A small Flutter app that records driver locations, stores them on the device first, and syncs them to a REST API when the device is online. Uploads that fail are retried with backoff. Every record has a stable ID, so retries never create duplicates.

- **Tracking**: start and stop GPS tracking, using either the real device GPS (`geolocator`) or a built-in simulator that drives a realistic path.
- **Offline storage**: every fix is written to SQLite before any network call, so pending records survive app restarts and crashes.
- **Automatic sync**: sync runs on reconnect, after each new fix, when the app returns to the foreground, and on a backoff timer. It uses exponential backoff with jitter and retries forever (location data is not dropped).
- **No duplicates**: the UUID is assigned at capture time and reused on every retry, the server is idempotent on that ID, and only one sync runs at a time.
- **Architecture**: Cubit (flutter_bloc), with the UI, state, repository, persistence, API and sync layers kept separate behind interfaces.
- **Tests**: offline persistence across restart, reconnect sync, retry with backoff, lost-response deduplication, and concurrent-trigger safety.

---

## Setup

Requirements: Flutter 3.24+ (Dart 3.5+).

```bash
git clone <this repo>
cd driver_tracker

# Generate the platform folders (lib/ and test/ are left untouched)
flutter create . --project-name driver_tracker --platforms android,ios

flutter pub get
flutter test          # runs on the host, no device needed
flutter run           # emulator or device
```

> `flutter test` uses `sqflite_common_ffi`, so it runs real SQLite on your machine. macOS and Windows ship with SQLite. On Linux, run `sudo apt install libsqlite3-dev`.

### Platform permissions (needed only for real GPS; the simulator works without them)

**Android**: add to `android/app/src/main/AndroidManifest.xml`, inside `<manifest>`:

```xml
<uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" />
<uses-permission android:name="android.permission.ACCESS_COARSE_LOCATION" />
<uses-permission android:name="android.permission.INTERNET" />
```

**iOS**: add to `ios/Runner/Info.plist`:

```xml
<key>NSLocationWhenInUseUsageDescription</key>
<string>Your location is recorded while you are on a trip.</string>
```

### Using a real backend

By default the app uses an in-process mock server. To point it at a real API:

```bash
flutter run --dart-define=API_BASE_URL=https://your-host/api/
```

API contract (`HttpLocationApi`):

```
POST {base}/locations/batch
{ "records": [ { "id": "uuid", "lat": 22.57, "lng": 88.36, "accuracy": 8.0, "recordedAt": "2026-01-01T12:00:00Z" } ] }

200 → { "accepted": ["uuid", ...] }   // includes ids the server already had
```

The server must **upsert by `id`** (for example `INSERT ... ON CONFLICT (id) DO NOTHING`) and return already-known IDs as accepted.

---

## Demo walkthrough

1. Tap **Start tracking** (Simulated GPS is on by default). A fix arrives every 2 s and shows up as *Synced* almost immediately.
2. Open **Demo controls** and turn on **Simulate offline**. New fixes stay *Pending* and the counter goes up.
3. Kill the app and reopen it. The pending records are still there.
4. Turn **Simulate offline** off. Everything pending uploads at once.
5. Turn on **Flaky server**. Some uploads fail, records show *Retry N* with the error, and *Next retry* counts down using backoff.
6. Tap **Lose next response**. The server stores the batch, but the app sees a failure and retries. The server stats then show **duplicates ignored: N** while the **stored** count does not double.

---

## Architecture

```
lib/
├── main.dart                     Composition root: builds and wires every dependency
├── app.dart                      MultiBlocProvider + MaterialApp
├── domain/
│   └── location_record.dart      Entity: stable id, coordinates, sync bookkeeping
├── data/
│   ├── location_repository.dart  Offline-first write path used by the UI layer
│   ├── local/
│   │   ├── location_store.dart         interface
│   │   └── sqlite_location_store.dart  sqflite implementation
│   ├── remote/
│   │   ├── location_api.dart           interface + UploadResult + SyncApiException
│   │   ├── http_location_api.dart      real REST client
│   │   └── mock_location_api.dart      idempotent mock server with fault injection
│   ├── location/
│   │   ├── location_source.dart              interface
│   │   ├── geolocator_location_source.dart   device GPS
│   │   └── simulated_location_source.dart    simulated drive
│   └── connectivity/
│       └── connectivity_monitor.dart   connectivity_plus + "simulate offline" wrapper
├── sync/
│   ├── sync_service.dart         Upload engine: single-flight, batching, backoff, triggers
│   └── retry_policy.dart         Exponential backoff with jitter and a cap
├── features/
│   ├── tracking/                 TrackingCubit + TrackingState
│   └── sync/                     SyncCubit + SyncState
└── ui/                           Widgets only. They read Cubit state and call Cubit methods.
```

### Data flow

```
LocationSource ──fix──▶ TrackingCubit ──▶ LocationRepository ──insert──▶ SQLite
                                                   │
                                            onRecordSaved()
                                                   ▼
ConnectivityMonitor ──online──▶ SyncService ◀── retry timer / app resume / button
                                   │  ▲
                     pendingDue()  │  │ markSynced / markFailed
                                   ▼  │
                                 SQLite ──batch──▶ LocationApi
```

The UI never touches SQLite or HTTP. Cubits depend on the repository and `SyncService`, and those depend on interfaces (`LocationStore`, `LocationApi`, `LocationSource`, `ConnectivityMonitor`). Concrete classes are chosen only in `main.dart`, which is why the tests can swap in FFI SQLite, a fake clock, fake connectivity and the mock API without touching production code.

### Technical decisions

**Write locally first, always.** A fix is saved to SQLite before any network call. Connectivity only decides *when* to upload, never *whether* a record is kept. If the app is killed between capture and upload, the record is still in the database and the next `SyncService.start()` sends it.

**SQLite (`sqflite`) rather than SharedPreferences or a key-value box.** Writes are transactional and crash-safe, and the "what is due now" query (`status = pending AND next_attempt_at <= now ORDER BY recorded_at`) is indexed. A busy driver produces thousands of rows a day, so a JSON blob or a key-value store would mean rewriting or scanning everything.

**Duplicate prevention works at three levels.**
1. *Stable ID.* A UUID v4 is assigned when the fix is captured, never at upload time.
2. *Idempotent server.* The server stores each ID once and acknowledges it every time. This handles the hardest case: the request succeeded but the response was lost (timeout, network drop, app killed mid-request). The client can't tell that apart from a failure, so it must retry, and the retry is harmless.
3. *Single-flight sync.* Only one upload run happens at a time. Triggers that arrive during a run (new fix, reconnect, timer, button) wait behind it and then start a fresh run, so two runs can never read and send the same pending rows. `INSERT ... ON CONFLICT IGNORE` locally also makes re-inserting a record a no-op.

**Records are marked synced only when the server acknowledges them.** The server returns the accepted IDs. Any ID in the batch that it did not acknowledge stays pending and enters backoff, which also handles partial batch acceptance.

**Retry and backoff state is stored per record.** `attempts`, `next_attempt_at` and `last_error` are columns, so backoff survives restarts and is visible in the UI. The delay is `base × 2^(attempt−1)`, capped at 5 minutes, with ±20% jitter so a fleet of drivers reconnecting together (leaving a tunnel, or a cell outage ending) doesn't hit the backend in lockstep. A run stops at the first failed batch rather than hammering a struggling server. When connectivity comes back, backoff is skipped and everything is retried immediately, because the most likely cause of earlier failures is gone.

**Connectivity is a hint, not the truth.** `connectivity_plus` reports a network interface, not whether the backend can be reached (captive portals, dead Wi-Fi). So "online" only means "try now". Correctness comes from the failure handling, not from the connectivity check.

**Cubit rather than Bloc.** Tracking and sync are each driven by a few commands (`start`, `stop`, `syncNow`), with no event transformations to justify full Bloc. The upload logic lives in `SyncService`, a plain Dart class, rather than in a Cubit. That lets it run without a widget tree, which matters for background execution (see below) and makes it easy to test.

**Batching.** Up to 50 records go in each request, which cuts request overhead and radio wake-ups.

### Trade-offs and what I'd add for production

- **Permanent failures**: a 4xx such as a validation error should move a record to a dead-letter state instead of retrying forever.
- **Retention**: delete synced rows after N days, or once they are confirmed server-side.
- **Fix filtering**: drop fixes with poor accuracy or impossible jumps, and adjust the distance filter to speed.
- **Auth**: token refresh before retries, where a 401 triggers a refresh, not backoff.
- **Observability**: metrics for queue depth, the age of the oldest pending record, and retry counts.
- **Server-side ordering**: use `recordedAt` for ordering, never arrival time, since offline batches arrive late.
- **Multi-isolate access**: if a background isolate also writes, keep one owner of the database (or use WAL mode with a single writer).

---

## Automated tests

```bash
flutter test
```

| Test | What it proves |
| --- | --- |
| `sqlite_location_store_test` › *pending records survive an app restart* | Closing and reopening the DB keeps unsynced rows and drops synced ones |
| `sqlite_location_store_test` › *inserting the same id twice keeps a single row* | Local idempotency |
| `sqlite_location_store_test` › *failed record hidden until backoff expires* | Per-record backoff persisted and queried correctly |
| `sync_service_test` › *records stay pending offline and upload when connectivity returns* | No requests while offline; reconnect triggers the upload |
| `sync_service_test` › *a failed upload is retried after backoff and then succeeds* | Attempts and error are recorded; no retry inside the backoff window; success afterwards |
| `sync_service_test` › *a retry after a lost response does not create a duplicate* | Server stored once, duplicate recognised by stable ID, client marked synced |
| `sync_service_test` › *concurrent sync triggers never upload the same record twice* | The single-flight guarantee |
| `sync_service_test` › *records captured offline are uploaded after an app restart* | End-to-end recovery after a process kill |

The tests use real SQLite (through FFI, file-backed), the real `SyncService`, the mock server with fault injection, fake connectivity and an injected clock. There are no `sleep`s, so the tests are deterministic and fast.

---

## Background GPS on Android and iOS

The current app tracks in the foreground. For reliable tracking during a real trip, here is the approach and the OS rules that shape it.

### Design principle

Capture, storage and upload must keep working **without the Flutter UI**. In this codebase that already holds: `LocationSource` → `LocationRepository` → `LocationStore` → `SyncService` have no widget dependencies. A background engine is one more `LocationSource` that writes into the same SQLite database. Upload then happens either in-process while the service is alive, or through an OS-scheduled job (WorkManager / BGTaskScheduler) that runs `SyncService.syncNow()` with no UI at all.

### Android

| Concern | Approach |
| --- | --- |
| App minimized or screen locked | Run a **foreground service** with `android:foregroundServiceType="location"` and a persistent notification ("Trip in progress"). Without one, Android 8+ throttles background apps to a few location updates per hour. |
| Permissions | `ACCESS_FINE_LOCATION`, then **`ACCESS_BACKGROUND_LOCATION`** (Android 10+). On Android 11+ background access must be a separate request, and the user grants it in Settings ("Allow all the time"). Also `FOREGROUND_SERVICE` + `FOREGROUND_SERVICE_LOCATION` (Android 14+), and `POST_NOTIFICATIONS` (Android 13+) so the notification shows. Google Play requires a background-location declaration and a justification video. |
| Starting the service | Android 12+ blocks starting foreground services from the background, so start it while the app is visible (when the driver taps "Go online" or accepts a trip). |
| Location provider | Use the **Fused Location Provider** with `PRIORITY_HIGH_ACCURACY` and a fitting interval or distance (for example 5 s / 10 m while driving). Batch updates with `setMaxUpdateDelayMillis` to save battery. |
| Doze / App Standby | A foreground service with a location type keeps running in Doze. Network access may still be deferred, which is why every fix is written to SQLite first. |
| OEM battery killers | Xiaomi, Oppo, Vivo, Samsung and others kill background apps aggressively. This matters a lot in the Indian market. Ask the driver to exempt the app (`REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`, where policy allows) and link to OEM-specific auto-start settings. |
| Connectivity lost | Keep capturing to SQLite. Enqueue a **WorkManager** one-time job with a `NetworkType.CONNECTED` constraint and exponential backoff. WorkManager survives process death and reboots, so the upload finishes even if the app never reopens. |
| Swiped away from recents | A foreground service survives this if it is declared with `stopWithTask="false"`. If the process is reclaimed, `START_STICKY` lets the system restart it. |
| **Force-stopped** (Settings → Force stop) | Android stops everything: services, alarms and WorkManager jobs. **Nothing can run until the user opens the app again.** This is by design and can't be worked around. The mitigation is UX: detect the gap on next launch (last fix timestamp vs. now), flag it to the backend, and resume. |
| Reboot | A `BOOT_COMPLETED` receiver can resume tracking if a trip was active. Rules for starting a foreground service from boot have tightened in recent Android versions (15+), so check them against the target SDK. Otherwise, prompt the driver with a notification. |

### iOS

| Concern | Approach |
| --- | --- |
| App backgrounded or locked | Turn on the **Background Modes → Location updates** capability (`UIBackgroundModes: location`) and set `CLLocationManager.allowsBackgroundLocationUpdates = true` and `showsBackgroundLocationIndicator = true` (blue pill). Set `activityType = .automotiveNavigation` and `pausesLocationUpdatesAutomatically = false` during an active trip. |
| Permissions | Request **When In Use** first, then escalate to **Always** (`NSLocationAlwaysAndWhenInUseUsageDescription`). iOS may grant "provisional Always" and ask the user again later. Users can also downgrade to *Approximate* location, so handle reduced accuracy. App Review expects a clear reason for Always. |
| Newer APIs | On iOS 17+, `CLLocationUpdate.liveUpdates()` with a `CLBackgroundActivitySession` (and `CLServiceSession` on iOS 18) is the modern way to keep updates flowing in the background. |
| Suspended or terminated by the system | Also start **Significant Location Change** monitoring (and optionally **region monitoring** around the current position). These can **relaunch the app in the background** after it was terminated. On relaunch (`launchOptions[.location]`), restart standard high-accuracy updates. |
| **Force-quit** (swiped up in the app switcher) | Standard location updates stop. Significant-change and region events can still relaunch the app, but the behaviour has changed across iOS versions, so it needs testing on the target versions. The mitigation is the same as Android: gap detection plus asking drivers not to swipe the app away during trips. |
| Connectivity lost | Keep capturing to SQLite. Upload through a **background `URLSession`** (the OS finishes transfers even if the app is suspended) and/or a **`BGProcessingTask` / `BGAppRefreshTask`** that requires network. Neither runs on a fixed schedule, since iOS decides when, so also sync opportunistically whenever a location event wakes the app. |
| Execution time | Background time after a location callback is short (seconds), so the callback should only write to SQLite and enqueue an upload, not do heavy work. |

### Flutter implementation options

1. **`geolocator` with background settings**: `AndroidSettings(foregroundNotificationConfig: ...)` starts a foreground service, and `AppleSettings(allowBackgroundLocationUpdates: true, showBackgroundLocationIndicator: true)` covers iOS. This is the smallest change and works while the Flutter engine is alive. It is not enough for relaunch after the process is killed.
2. **A dedicated plugin** such as `flutter_background_geolocation` (commercial license on Android): it covers the foreground service, motion-activity detection (stops GPS when the vehicle is stationary, which saves a lot of battery), headless Dart callbacks after termination, and its own SQLite buffer and HTTP sync.
3. **Native services with a thin Dart bridge**: a Kotlin foreground service with FusedLocationProvider, and a Swift `CLLocationManager` delegate, writing to the same SQLite file. Dart reads from it and runs `SyncService` when alive, and WorkManager / BGTask runs a headless Dart entry point (or native code) for uploads. This gives the most control and is what I would pick for a ride-hailing driver app, where tracking reliability is the core product.

Whichever option is chosen, the rules from this assessment still hold: **persist first, give every record a stable ID, upload idempotently, retry with backoff, and keep one sync at a time.**
