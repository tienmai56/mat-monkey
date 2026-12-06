# Mobile latency changes

The mobile clients opt in to compact feed cards with the `x-matmonkey-feed` request header. Mutation receipts, gallery reservations, batched creates and targeted notification reads are enabled by the `mobile_latency_v1` flag returned by the server. Existing clients continue receiving their original snapshot. Apply the database migration before deploying the notification worker or releasing the clients.

| Interaction | Critical path |
| --- | --- |
| Create training | A past session, its attendees and completion commit together. Multiple one-off dates use batches of up to 16 with a stable key per date. A recurring creation also returns its materialized sessions. |
| Save training | Acknowledged edits, attendance and gallery writes install the authorized server rows. Normal navigation can proceed while reconciliation runs. |
| Publish a memory | Up to five missing gallery entries can be reserved together. Two file uploads can run at once. Retry receipts preserve gallery order. Large videos resume from server-confirmed byte offsets. An iOS manifest and the Android WorkManager job survive a restart. The publish acknowledgement provides the post and streak credits. |
| Open a notification | The client can route from the recipient-scoped push payload and refresh the destination. Reading the inbox acknowledges the displayed unread IDs. Delivery workers claim four jobs at a time with joined inputs and per-device receipts. Storage cleanup runs independently of provider sends. |
| Open the app | iOS restores its account cache ahead of archive discovery. Warm refreshes send section hashes and receive changed sections and removals. The core read returns feed cards and a bounded personal schedule. Private check-ins load independently. Training and Stats can request the full calendar separately. |
| Scroll Activity | Each older page takes one metadata RPC. A card carries the viewer's like, aggregate counts and one comment preview. New uploads can produce private JPEG previews or video posters with dimensions, byte size and optional duration. Android pages through each gallery and reserves its layout before the image arrives. An older video without a poster can still be opened. |

## Local measurements

The fixture creates completed sessions for one reader, one like and six comments per post. It runs under the authenticated role inside a rolled-back PostgreSQL transaction. The figures below are uncompressed JSON text sizes.

| Measurement | Result |
| --- | ---: |
| 300 posts, legacy page plus 30 detail responses | 80,310 bytes |
| 300 posts, one new card page | 27,026 bytes |
| 300 posts, legacy bootstrap | 365,558 bytes |
| 3,000 posts, legacy bootstrap | 2,520,154 bytes |
| 3,000 posts, compact bootstrap | 127,828 bytes |
| 3,000 posts, unchanged warm refresh | 2,881 bytes |

The first card page stayed at 27,026 bytes with 3,000 posts. A 30-post page used to need up to 31 sequential metadata requests and now needs one. Authenticated SQL produced the compact bootstrap and unchanged refresh from the same fixture. Section hashes save transfer bytes. The database still evaluates the authorized projection to detect membership changes.

A separate local two-connection sample measured account-lock wait and the completed-training command independently. With an uncontended account the wait was 0.2 ms and execution took 110 ms. With a competing transaction holding the same lock for one second, the wait was 621 ms and execution took 97 ms. Batch reservations reduce the number of lock acquisitions. The existing lock scope and receipt semantics are preserved.

Run the fixture in the disposable test database after running `sh scripts/test-database.sh`.

```sh
docker exec -i matmind-v2-postgres psql -U postgres -d matmind_test \
  -v size=300 -f - < supabase/tests/profile_mobile_feed.sql
docker exec -i matmind-v2-postgres psql -U postgres -d matmind_test \
  -v size=3000 -v compare_legacy=false -v compare_snapshot=true -f - < supabase/tests/profile_mobile_feed.sql
python3 scripts/profile-training-lock.py
```

The iOS interval category is `Mobile latency`. Android exposes asynchronous refresh and feed-page sections through Perfetto. The worker response includes oldest queue age in milliseconds. Videos larger than 6 MiB use TUS. A persisted, account-scoped receipt identifies the resumable resource and the client verifies its offset before retransmission. An older Storage deployment that rejects TUS creation can use the original file upload. On iOS the durable queue continues when the app is running or reopens. Original images and videos without a stored preview retain an on-demand display path.

## Verification and rollout

The disposable database regression suite covers retry receipts, training batches, bounded feed counts, audience changes, preview access, incremental removals, and worker claims. Network tests exercise a failed video chunk followed by HEAD and PATCH from the acknowledged offset. The worker suite covers per-device retries and a blocked cleanup request during delivery.

Apply the migration before deploying the notification worker, then release the clients. Before a wider rollout, compare cold and warm launches, write acknowledgements, push-tap-to-destination and missed frame counts on physical devices. Include a media-heavy account and a slow network. The SQL fixture measures response size and local database work. It does not measure mobile latency percentiles or provider delivery time.
