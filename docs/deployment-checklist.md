# Deployment checklist

1. Confirm the compiler version is 0.8.20 or newer.
2. Run `./scripts/compile.sh` and inspect the ABI.
3. Choose an admin address that is controlled by a multisig or timelock.
4. Pick `initialMaxBatchSize` between 1 and 256.
5. Set `initialCooldownBlocks` to zero for same-block-only behavior.
6. Deploy `SameBlockFlashGuard` with the admin and limits.
7. Verify `guarded()` on a test network.
8. Verify a second call in the same block reverts with `SameBlockReentry`.
9. Add operators only for relayers that need `guardedFor`.
10. Record the deployment block and address in the protocol runbook.

## Post-deployment checks

- `admin()` returns the expected address.
- `paused()` is false.
- `maxBatchSize()` matches the deployment input.
- `minCooldownBlocks()` matches the deployment input.
- A blocked account returns true from `isBlockedNow` after one guarded call.
