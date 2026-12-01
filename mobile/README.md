# StackForce driver mobile app

Existing workflow: Login → Home → Start/Resume Trip → GPS Tracking → End Trip.
The temporary GPS Test Mode has been removed.

## Build

The default backend is `https://shuttle-bus-tracking-system.onrender.com`.
`BACKEND_URL` remains overridable for local development. Never put credentials or
vehicle IDs into source code or build arguments. From `mobile`:

```powershell
flutter pub get
flutter analyze
flutter test
flutter build apk --release --dart-define=BACKEND_URL=https://shuttle-bus-tracking-system.onrender.com
```

APK: `build/app/outputs/flutter-apk/app-release.apk`.
The existing Android release configuration uses the debug signing key, suitable
for team sideloading but not a configured store release.

## Tracking behavior

- Login posts entered `sourceId` and `secret` to `/api/auth/vehicle/login`.
  Returned `token`, `sourceId`, and `vehicleId` must all be nonblank strings.
  The returned vehicle ID is used without substituting one.
- Sessions are in memory; restarting requires login. Home's logout action clears
  the session but does not end a backend trip. Login and use Start Trip → Resume
  Active Trip to recover it.
- Normal broadcasts retain the authenticated Socket.IO `location:update` event.
  Connected means the socket connected, not that each reading was acknowledged.
- The initial GPS fix and single position stream also feed comparison uploads.
  Android requests fixes approximately every 10 seconds without a movement
  threshold. Actual timing depends on Android/GPS. Comparison POSTs are limited
  to one per 10 seconds and one in flight; there is no extra GPS stream or timer.
- `POST /api/comparison/readings` includes the bearer token and sends the session
  vehicle ID, `source: MOBILE`, live latitude/longitude, GPS timestamp, and speed
  converted from Geolocator m/s to documented km/h. Unavailable/negative speed
  uses zero. HTTP 201 is displayed as a saved reading.
- Comparison failures are displayed separately from socket status. Later fresh
  fixes retry uploads; offline history is not stored or replayed.
- End Trip stops GPS/socket updates and drains the pending comparison upload
  before posting the end request. A still-pending upload blocks ending with a
  retry message. After a failed end request, GPS remains stopped; retrying End
  Trip or Start GPS Tracking rechecks the active trip first.
- Leaving the tracking screen cancels GPS and disconnects Socket.IO. An already
  submitted POST may finish. Shared pending-upload bookkeeping survives screen
  visits so resuming cannot bypass the end-trip drain.

## Android phone check

1. Obtain an approved active mobile Source ID/Secret from the backend teammate.
   Its tracking source must reference an existing vehicle. Keep secrets/tokens
   out of screenshots and logs.
2. Install the APK above. Enable internet and Location. Open the app and confirm
   the original login screen has no GPS Test Mode.
3. Enter approved credentials. If login reports invalid `vehicleId`, ask the
   teammate to fix the source's vehicle assignment; do not substitute an ID.
4. Confirm Home loads vehicles/routes/stops. Tap Start Trip, verify the assigned
   vehicle, select a route and start, or resume the existing active trip.
5. Grant precise location **while using the app**. If permanently denied, use
   Open App Settings, grant permission, return and tap Start GPS Tracking.
6. Keep the screen visible and phone awake, preferably outdoors. Check real
   coordinates, GPS Tracking Active, Backend connection: Connected, and GPS
   comparison: Latest GPS reading saved. Walk safely and check updates.
7. Have the teammate verify MOBILE readings for the actual vehicle in the
   comparison view/database and verify socket broadcasts. Do not call reset or
   seed-demo endpoints. Historical limits can hide new data in the comparison view.
8. Briefly disable internet. Confirm errors without a crash. Restore internet;
   verify socket reconnection and a later successful comparison upload.
9. End Trip and confirm. Wait for Home, reopen Start Trip and check that no active
   trip remains. Have the teammate verify mobile uploads stop after the final
   pending upload and end confirmation.
10. Test denied location permission and Location disabled, restore them and retry.
    If End Trip fails, keep internet on and retry; stopped GPS alone does not
    prove that the backend trip ended.

Internet, fine and coarse location permissions already exist in the main Android
manifest. Tracking is foreground only; reliable background/screen-off tracking
is not implemented. No background-location permissions were added.

Local validation on December 1, 2026: `flutter pub get` succeeded,
`flutter analyze` reported no issues, and all 23 unit/widget tests passed.
The merged release manifest has minimum Android API 24 and target API 36.

## Contract evidence and remaining verification

Reviewed remote backend commit `6b2322219127dcd40a1f64e726096f4488666f55`:

- [Authentication](https://github.com/itssugabooo-stack/StackForce_Shuttle-Bus-Project/blob/6b2322219127dcd40a1f64e726096f4488666f55/src/routes/auth.routes.ts)
- [Trips](https://github.com/itssugabooo-stack/StackForce_Shuttle-Bus-Project/blob/6b2322219127dcd40a1f64e726096f4488666f55/src/routes/trip.routes.ts)
- [Comparison](https://github.com/itssugabooo-stack/StackForce_Shuttle-Bus-Project/blob/6b2322219127dcd40a1f64e726096f4488666f55/src/routes/comparison.routes.ts)
- [Socket server](https://github.com/itssugabooo-stack/StackForce_Shuttle-Bus-Project/blob/6b2322219127dcd40a1f64e726096f4488666f55/src/server.ts)

The user supplied the relevant `Hardware_Devices_comparison.md` contract: MOBILE,
km/h, approximately 10–15-second testing cadence. The full document is not in this
checkout. Remote source is contract evidence, not proof of Render's deployed commit.

On December 1, 2026 (Asia/Bangkok), production returned HTTP 200 for health
(database connected), vehicles, routes, stops, route-stops, comparison GET and an
Engine.IO handshake. Empty-credential login returned HTTP 400 (`sourceId and secret
are required`); unauthenticated active-trip lookup returned HTTP 401. No comparison
writes, trip mutations, resets or seed requests were sent during validation.

No approved credentials or connected Android device were available. Successful
production login, token identity, phone GPS, authenticated socket delivery,
comparison writes, phone reconnection and real start/end requests still require
the phone check above. Unit/widget tests use mocks, not production readings.

Backend limitations to discuss with the teammate (backend files were not changed):
the reviewed comparison route does not enforce bearer authentication and creates
a trip if none is active. The app requires login and an active trip, but server
identity/trip enforcement is needed for guarantees when other devices end trips
or a request's server outcome is uncertain. Comparison GET reads only the earliest
300 readings and groups per-source relative time windows, so new readings may not
appear for a vehicle with existing history. Do not clear history just to demo.
