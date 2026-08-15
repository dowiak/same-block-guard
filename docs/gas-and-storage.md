# Gas and storage notes

## Storage layout

| Slot | Field | Type | Notes |
| --- | --- | --- | --- |
| 0 | admin | address | role address |
| 1 | paused | bool | shares slot with admin |
| 2 | maxBatchSize | uint256 | bounded to 256 |
| 3 | minCooldownBlocks | uint256 | zero disables |
| 4 | operators | mapping | one slot per operator |
| 5 | _records | mapping | one record per caller |

A `GuardRecord` packs a `uint64` block number, a `uint32` count, and a `bool` active flag into one storage slot when the compiler packs the struct.

## Gas notes

- A first `guarded()` call writes one record slot and emits one event.
- A repeat call in the same block reverts before any write.
- A cooldown check adds one storage read and one comparison.
- Batch helpers allocate memory for the returned flags and do not write storage.
- `clearRecord` deletes a record and refunds part of the storage cost.

## Limits

The guard is intentionally narrow. It does not track nested calls inside one transaction unless the same account calls `guarded()` twice. It also does not protect functions that bypass the guard.
