# same-block-guard

A small Solidity guard for protocols that want to reject a second action from the same account in one block. It is useful when a router, hook, or keeper path should not be reused by a same-block flash sequence.

## What it does

- `guarded()` checks the caller marker and reverts with `SameBlockReentry` when the marker already points at `block.number`.
- A successful call writes the current block and emits `Guarded`.
- Operators can call `guardedFor` for relayed integrations.
- Admins can pause entry points, set batch limits, and add an optional cooldown.
- View helpers expose the marker, the call count, and batch blocked flags.

## Behavior and edge cases

- The marker is per account, not per function.
- A marker only blocks inside the block where it was written.
- A zero cooldown keeps the guard focused on same-block reuse.
- Batch helpers are bounded by `maxBatchSize` to avoid unbounded loops.
- Clearing a record is an operator recovery action and emits `RecordCleared`.
- The contract makes no external calls and imports nothing.

## Usage

```solidity
SameBlockFlashGuard guard = new SameBlockFlashGuard(admin, 32, 0);
guard.guarded();
```

For a relayer path:

```solidity
guard.guardedFor(account);
```

## Build and check

```sh
./scripts/compile.sh
solc --bin --abi SameBlockFlashGuard.sol
```

## Limitations

The guard is a same-block marker, not a full reentrancy lock. It does not replace checks-effects-interactions, access control on business logic, or a protocol-wide pause. Storage is intentionally small, and the optional cooldown adds one storage read on guarded calls.
