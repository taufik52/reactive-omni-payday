// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {IReactive} from "reactive-lib/interfaces/IReactive.sol";
import {AbstractReactive} from "reactive-lib/abstract-base/AbstractReactive.sol";

/// @title PaydayReactive
/// @notice Reactive contract on Reactive Lasna that turns the network's own CRON
///         ticks into recurring payments — no keeper, no bot, no polling.
/// @dev Built against reactive-lib v0.2.0 (the published library). Its API differs
///      from the current docs site (which documents a newer, unpublished API):
///      - Subscriptions go through `service` (the legacy system contract at
///        0x0000000000000000000000000000000000fffFfF, inherited from
///        AbstractReactive), not a `SYSTEM` constant.
///      - `react()` is authenticated by `msg.sender == address(service)`.
///      - Callbacks are requested by emitting the `Callback` event declared in
///        IReactive — the network executes the payload on the destination chain.
///        There is no `requestCallbackV_1_0` in v0.2.0.
///      - `LogRecord` fields use the v0.2.0 names (`chain_id`, `topic_0`,
///        `block_number`, ...), not the docs' newer names.
///      - Debt settlement uses the inherited `coverDebt()` from AbstractPayer.
///
///      Flow:
///        Cron100 tick (Lasna) ──▶ react() ──▶ emit Callback ──▶
///        Callback Proxy (Sepolia) ──▶ PaydayVault.pay() ──▶ tokens to recipient
///
///      Funding: the reactive contract pays for its own execution in lREACT
///      (fund at deploy or top up later). The vault pays for callback execution in
///      Sepolia ETH. A contract in debt receives nothing, so keep both funded.
///
///      Deployment order: deploy this contract first, then the vault
///      (which needs this address as its callback sender), then set the vault as
///      the target here via setTarget().
contract PaydayReactive is AbstractReactive {
    /// @notice Legacy system contract that emits Cron events (docs: reactive-contracts).
    address internal constant LEGACY_SYSTEM_ADDR = 0x0000000000000000000000000000000000fffFfF;
    /// @notice Cron100: every 100 blocks, ~2 minutes. Topic 0 (docs: reactive-contracts).
    uint256 internal constant CRON100_TOPIC_0 = 0xb49937fb8970e19fd46d48f7e3fb00d659deac0347f79cd7cb542f0fc1503c70;

    /// @notice Gas limit requested for the destination-chain callback.
    uint64 private constant CALLBACK_GAS_LIMIT = 500_000;

    address public owner;
    uint256 public destinationChainId;
    address public vault;

    struct RegisteredSchedule {
        uint256 ticksPerPeriod; // Cron100 ticks between payments (1 = every ~2 min)
        uint256 ticksElapsed;
        bool active;
    }

    mapping(uint256 => RegisteredSchedule) public registeredSchedules;
    uint256[] public scheduleIds;
    uint256 public ticksSeen;

    event TargetSet(uint256 indexed chainId, address indexed vault);
    event ScheduleRegistered(uint256 indexed scheduleId, uint256 ticksPerPeriod);
    event ScheduleUnregistered(uint256 indexed scheduleId);
    event PaymentRequested(uint256 indexed scheduleId, uint256 blockNumber);

    modifier onlyOwner() {
        require(msg.sender == owner, "PaydayReactive: not owner");
        _;
    }

    /// @notice Deploys funded (payable) and subscribes to Cron100 on this chain.
    constructor() payable {
        owner = msg.sender;
        service.subscribe(
            block.chainid, LEGACY_SYSTEM_ADDR, CRON100_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    /// @notice Point this contract at the deployed PaydayVault (owner-only).
    /// @dev Must be called after the vault is deployed; the vault was constructed
    ///      with this contract's address, so the two sides authenticate each other.
    function setTarget(uint256 chainId_, address vault_) external onlyOwner {
        require(vault_ != address(0), "PaydayReactive: vault zero");
        destinationChainId = chainId_;
        vault = vault_;
        emit TargetSet(chainId_, vault_);
    }

    /// @notice Register a vault schedule id so ticks start counting for it.
    /// @param scheduleId_ Id returned by PaydayVault.createSchedule().
    /// @param ticksPerPeriod_ Cron100 ticks between payments. 1 = every ~2 min
    ///        (demo), 720 = ~daily, 21600 = ~monthly (30 days x 24h x 30 ticks/h).
    function registerSchedule(uint256 scheduleId_, uint256 ticksPerPeriod_) external onlyOwner {
        require(ticksPerPeriod_ > 0, "PaydayReactive: ticksPerPeriod must be > 0");
        require(!registeredSchedules[scheduleId_].active, "PaydayReactive: already registered");
        registeredSchedules[scheduleId_] =
            RegisteredSchedule({ticksPerPeriod: ticksPerPeriod_, ticksElapsed: 0, active: true});
        scheduleIds.push(scheduleId_);
        emit ScheduleRegistered(scheduleId_, ticksPerPeriod_);
    }

    /// @notice Stop counting / requesting callbacks for a schedule (owner-only).
    function unregisterSchedule(uint256 scheduleId_) external onlyOwner {
        require(registeredSchedules[scheduleId_].active, "PaydayReactive: not registered");
        registeredSchedules[scheduleId_].active = false;
        emit ScheduleUnregistered(scheduleId_);
    }

    /// @notice Pause all automation by dropping the Cron100 subscription (owner-only).
    function pause() external onlyOwner {
        service.unsubscribe(
            block.chainid, LEGACY_SYSTEM_ADDR, CRON100_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    /// @notice Resume automation by re-subscribing to Cron100 (owner-only).
    /// @dev Cover any outstanding debt first via the inherited coverDebt().
    function resume() external onlyOwner {
        service.subscribe(
            block.chainid, LEGACY_SYSTEM_ADDR, CRON100_TOPIC_0, REACTIVE_IGNORE, REACTIVE_IGNORE, REACTIVE_IGNORE
        );
    }

    /// @inheritdoc IReactive
    function react(LogRecord calldata log_) external {
        // Only the system contract may drive this contract.
        require(msg.sender == address(service), "PaydayReactive: not system");
        // Ignore everything that is not our Cron100 tick. Never revert as a
        // filter: the network bills for reverted react() calls too.
        if (log_.topic_0 != CRON100_TOPIC_0) return;
        if (vault == address(0) || destinationChainId == 0) return;

        ticksSeen += 1;

        for (uint256 i = 0; i < scheduleIds.length; i++) {
            uint256 id = scheduleIds[i];
            RegisteredSchedule storage s = registeredSchedules[id];
            if (!s.active) continue;
            s.ticksElapsed += 1;
            if (s.ticksElapsed >= s.ticksPerPeriod) {
                s.ticksElapsed = 0;
                // Emit our own event first so observers (and tests) see the
                // payment intent before the Callback event that requests it.
                emit PaymentRequested(id, log_.block_number);
                _requestPayment(id);
            }
        }
    }

    /// @notice Ask the network to call PaydayVault.pay() on the destination chain.
    /// @dev v0.2.0 pattern: emit the Callback event declared in IReactive. The
    ///      network executes `payload` against `vault` on `destinationChainId`.
    ///      The first payload argument MUST be an address placeholder: the network
    ///      overwrites its first 160 bits with this contract's address, which is how
    ///      the vault authenticates the callback.
    function _requestPayment(uint256 scheduleId_) internal {
        bytes memory payload = abi.encodeWithSignature("pay(address,uint256)", address(0), scheduleId_);
        emit Callback(destinationChainId, vault, CALLBACK_GAS_LIMIT, payload);
    }
}
