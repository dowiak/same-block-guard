// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title SameBlockFlashGuard
/// @notice Rejects repeat guarded calls from one account inside the same block.
/// @dev The guard is intentionally small and self-contained. It stores a marker
/// per caller, exposes a guarded entry point, and adds admin controls for
/// operational limits. No external calls are made.
contract SameBlockFlashGuard {
    /// @notice Record describing the last guarded call for an account.
    struct GuardRecord {
        uint64 blockNumber;
        uint32 count;
        bool active;
    }

    /// @notice Admin allowed to change limits and operator permissions.
    address public admin;
    /// @notice Emergency pause for guarded entry points.
    bool public paused;
    /// @notice Maximum number of addresses accepted by batch helpers.
    uint256 public maxBatchSize;
    /// @notice Optional number of blocks required between guarded calls.
    uint256 public minCooldownBlocks;
    /// @notice Addresses allowed to call batch administration helpers.
    mapping(address => bool) public operators;
    /// @notice Last guard marker and call count by caller.
    mapping(address => GuardRecord) private _records;

    /// @notice Emitted when a caller passes the same-block guard.
    event Guarded(address indexed caller, uint256 indexed blockNumber, uint256 count);
    /// @notice Emitted when the admin role changes.
    event AdminChanged(address indexed previousAdmin, address indexed newAdmin);
    /// @notice Emitted when an operator permission changes.
    event OperatorUpdated(address indexed operator, bool allowed);
    /// @notice Emitted when guarded entry points are paused.
    event Paused(address indexed account);
    /// @notice Emitted when guarded entry points are unpaused.
    event Unpaused(address indexed account);
    /// @notice Emitted when the batch limit changes.
    event BatchLimitUpdated(uint256 previousLimit, uint256 newLimit);
    /// @notice Emitted when the optional cooldown changes.
    event CooldownUpdated(uint256 previousCooldown, uint256 newCooldown);
    /// @notice Emitted when an operator clears a caller marker.
    event RecordCleared(address indexed caller, uint256 indexed blockNumber);

    /// @notice Thrown when a caller repeats a guarded call in the same block.
    error SameBlockReentry(address caller, uint256 blockNumber);
    /// @notice Thrown when a required address is the zero address.
    error ZeroAddress();
    /// @notice Thrown when the caller lacks the required role.
    error Unauthorized(address caller);
    /// @notice Thrown when a guarded entry point is paused.
    error ContractPaused();
    /// @notice Thrown when an input array is empty or above the batch limit.
    error InvalidBatchSize(uint256 size, uint256 max);
    /// @notice Thrown when the cooldown value is outside its allowed range.
    error InvalidCooldown(uint256 cooldown);
    /// @notice Thrown when the optional cooldown has not elapsed.
    error CooldownActive(address caller, uint256 nextBlock);
    /// @notice Thrown when a marker cannot be cleared because it is inactive.
    error RecordInactive(address caller);

    /// @notice Restricts a function to the admin account.
    modifier onlyAdmin() {
        if (msg.sender != admin) revert Unauthorized(msg.sender);
        _;
    }

    /// @notice Restricts a function to an enabled operator or the admin.
    modifier onlyOperator() {
        if (msg.sender != admin && !operators[msg.sender]) revert Unauthorized(msg.sender);
        _;
    }

    /// @notice Restricts a function while the contract is not paused.
    modifier whenNotPaused() {
        if (paused) revert ContractPaused();
        _;
    }

    /// @notice Deploys the guard with an admin and initial limits.
    /// @param initialAdmin Address that receives admin rights.
    /// @param initialMaxBatchSize Maximum batch size for helper calls.
    /// @param initialCooldownBlocks Optional cooldown in blocks; zero disables it.
    constructor(address initialAdmin, uint256 initialMaxBatchSize, uint256 initialCooldownBlocks) {
        if (initialAdmin == address(0)) revert ZeroAddress();
        if (initialMaxBatchSize == 0 || initialMaxBatchSize > 256) {
            revert InvalidBatchSize(initialMaxBatchSize, 256);
        }
        if (initialCooldownBlocks > 1_000_000) revert InvalidCooldown(initialCooldownBlocks);
        admin = initialAdmin;
        maxBatchSize = initialMaxBatchSize;
        minCooldownBlocks = initialCooldownBlocks;
        emit AdminChanged(address(0), initialAdmin);
        emit BatchLimitUpdated(0, initialMaxBatchSize);
        emit CooldownUpdated(0, initialCooldownBlocks);
    }

    /// @notice Main protected entry point.
    /// @dev Reverts with SameBlockReentry when the caller already used this block.
    /// @return callCount Number of guarded calls made by the caller in this block.
    function guarded() external whenNotPaused returns (uint256 callCount) {
        callCount = _enterGuard(msg.sender);
    }

    /// @notice Records a guarded call for a specific account.
    /// @dev Operator helper for integrations that route actions through a relayer.
    /// @param account Account whose marker is checked and updated.
    /// @return callCount Number of guarded calls for the account in this block.
    function guardedFor(address account) external onlyOperator whenNotPaused returns (uint256 callCount) {
        if (account == address(0)) revert ZeroAddress();
        callCount = _enterGuard(account);
    }

    /// @notice Returns the last block in which an account passed the guard.
    /// @param account Account to inspect.
    /// @return blockNumber Last guarded block, or zero when never used.
    function lastGuardedBlock(address account) external view returns (uint256 blockNumber) {
        return _records[account].blockNumber;
    }

    /// @notice Returns the number of guarded calls in the last guarded block.
    /// @param account Account to inspect.
    /// @return count Call count stored for the account.
    function guardedCount(address account) external view returns (uint256 count) {
        return _records[account].count;
    }

    /// @notice Reports whether an account is blocked in the current block.
    /// @param account Account to inspect.
    /// @return blocked True when the same-block marker is already set.
    function isBlockedNow(address account) external view returns (bool blocked) {
        GuardRecord storage record = _records[account];
        return record.active && record.blockNumber == block.number;
    }

    /// @notice Reports whether an account would be blocked at a specific block.
    /// @param account Account to inspect.
    /// @param blockNumber Block number to test.
    /// @return blocked True when the marker matches the supplied block.
    function isBlockedAt(address account, uint256 blockNumber) public view returns (bool blocked) {
        GuardRecord storage record = _records[account];
        return record.active && record.blockNumber == blockNumber;
    }

    /// @notice Batch view helper for integrations and dashboards.
    /// @param accounts Accounts to inspect in the current block.
    /// @return blockedFlags One flag per account.
    function blockedBatch(address[] calldata accounts) external view returns (bool[] memory blockedFlags) {
        uint256 size = accounts.length;
        if (size == 0 || size > maxBatchSize) revert InvalidBatchSize(size, maxBatchSize);
        blockedFlags = new bool[](size);
        for (uint256 i = 0; i < size; i++) {
            blockedFlags[i] = isBlockedAt(accounts[i], block.number);
        }
    }

    /// @notice Sets the maximum batch size used by helpers.
    /// @param newMaxBatchSize New maximum, bounded to 1..256.
    function setMaxBatchSize(uint256 newMaxBatchSize) external onlyAdmin {
        if (newMaxBatchSize == 0 || newMaxBatchSize > 256) {
            revert InvalidBatchSize(newMaxBatchSize, 256);
        }
        uint256 previous = maxBatchSize;
        maxBatchSize = newMaxBatchSize;
        emit BatchLimitUpdated(previous, newMaxBatchSize);
    }

    /// @notice Sets the optional cooldown between guarded calls.
    /// @param newCooldownBlocks New cooldown, bounded to 0..1_000_000.
    function setMinCooldownBlocks(uint256 newCooldownBlocks) external onlyAdmin {
        if (newCooldownBlocks > 1_000_000) revert InvalidCooldown(newCooldownBlocks);
        uint256 previous = minCooldownBlocks;
        minCooldownBlocks = newCooldownBlocks;
        emit CooldownUpdated(previous, newCooldownBlocks);
    }

    /// @notice Grants or revokes operator permission for several addresses.
    /// @param accounts Addresses to update.
    /// @param allowed New operator status.
    function setOperators(address[] calldata accounts, bool allowed) external onlyAdmin {
        uint256 size = accounts.length;
        if (size == 0 || size > maxBatchSize) revert InvalidBatchSize(size, maxBatchSize);
        for (uint256 i = 0; i < size; i++) {
            address account = accounts[i];
            if (account == address(0)) revert ZeroAddress();
            operators[account] = allowed;
            emit OperatorUpdated(account, allowed);
        }
    }

    /// @notice Pauses guarded entry points.
    function pause() external onlyAdmin {
        paused = true;
        emit Paused(msg.sender);
    }

    /// @notice Unpauses guarded entry points.
    function unpause() external onlyAdmin {
        paused = false;
        emit Unpaused(msg.sender);
    }

    /// @notice Transfers the admin role to a new account.
    /// @param newAdmin Address that receives admin rights.
    function transferAdmin(address newAdmin) external onlyAdmin {
        if (newAdmin == address(0)) revert ZeroAddress();
        address previous = admin;
        admin = newAdmin;
        emit AdminChanged(previous, newAdmin);
    }

    /// @notice Clears a caller marker for operational recovery.
    /// @param account Account whose record is cleared.
    function clearRecord(address account) external onlyOperator {
        GuardRecord storage record = _records[account];
        if (!record.active) revert RecordInactive(account);
        uint256 previousBlock = record.blockNumber;
        delete _records[account];
        emit RecordCleared(account, previousBlock);
    }

    /// @notice Internal guard check shared by external entry points.
    /// @param account Account whose marker is checked and updated.
    /// @return callCount Number of guarded calls in this block.
    function _enterGuard(address account) internal returns (uint256 callCount) {
        GuardRecord storage record = _records[account];
        uint256 currentBlock = block.number;
        if (record.active && record.blockNumber == currentBlock) {
            revert SameBlockReentry(account, currentBlock);
        }
        if (record.active && minCooldownBlocks != 0) {
            uint256 nextBlock = uint256(record.blockNumber) + minCooldownBlocks;
            if (currentBlock < nextBlock) revert CooldownActive(account, nextBlock);
        }
        record.blockNumber = uint64(currentBlock);
        record.count = 1;
        record.active = true;
        emit Guarded(account, currentBlock, record.count);
        return record.count;
    }
}

/// @title GuardWindow
/// @notice Small helpers for block-number arithmetic used by the guard.
library GuardWindow {
    /// @notice Returns true when two block numbers match and are non-zero.
    function sameBlock(uint256 left, uint256 right) internal pure returns (bool) {
        return left != 0 && left == right;
    }

    /// @notice Returns the later of two block numbers.
    function later(uint256 left, uint256 right) internal pure returns (uint256) {
        return left >= right ? left : right;
    }
}
