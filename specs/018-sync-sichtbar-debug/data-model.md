# Data Model: Spec 018 (nur im Speicher)

- **debug**: `{ lastKind, lastAtMs, lastClock, lastOk, lastReason, lastDetail, keepAliveOff }`
- **logRing**: Array der letzten 20 `SYNC-HTTP`/`SYNC-TIMING`-Zeilen (bereits ohne Geheimnisse)
- **debugView**: `{ top }` solange offen (Scroll-Position)
