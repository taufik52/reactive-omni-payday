// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

import {IPayable} from "reactive-lib/interfaces/IPayable.sol";
import {AbstractPayer} from "reactive-lib/abstract-base/AbstractPayer.sol";

/// @notice Minimal ERC-20 interface (transfer / transferFrom / balanceOf only).
interface IERC20Minimal {
    function transfer(address to, uint256 amount) external returns (bool);
    function transferFrom(address from, address to, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/// @title PaydayVault
/// @notice Destination-chain contract (Ethereum Sepolia) that holds demo tokens and
///         pays them out on a schedule — but ONLY when Reactive Network tells it to.
/// @dev Built against reactive-lib v0.2.0 (the published library). Its
///      AbstractCallback does not fit this project — its constructor records
///      `msg.sender` as the authorized RVM id, which cannot be the reactive
///      contract — so the vault inherits AbstractPayer directly and implements
///      the two callback guards itself, following the docs' authentication rules:
///      - `onlyServiceProvider` — the caller must be the destination-chain callback proxy.
///      - `onlyCallbackSender(rvmId_)` — the injected first argument must be the
///        authorized reactive contract address.
///      Debt settlement uses the inherited `coverDebt()` / `pay(uint256)` from
///      AbstractPayer, with the callback proxy as `vendor` and authorized sender.
///      The vault pays for callback execution in the destination chain's native token
///      (Sepolia ETH), so it must be funded with a little Sepolia ETH at deploy time.
contract PaydayVault is AbstractPayer {
    struct Schedule {
        address token;
        address recipient;
        uint256 amountPerPeriod;
        bool active;
        uint256 totalPaid;
        uint256 paymentsCount;
    }

    address public owner;
    address public immutable callbackProxy;
    address public immutable callbackSender;
    mapping(uint256 => Schedule) public schedules;
    uint256 public nextScheduleId;

    event ScheduleCreated(
        uint256 indexed scheduleId, address indexed token, address indexed recipient, uint256 amountPerPeriod
    );
    event ScheduleCancelled(uint256 indexed scheduleId);
    event Paid(uint256 indexed scheduleId, address indexed recipient, uint256 amount, uint256 paymentsCount);
    event Funded(address indexed token, uint256 amount);

    modifier onlyOwner() {
        require(msg.sender == owner, "PaydayVault: not owner");
        _;
    }

    /// @notice Caller must be the destination-chain callback proxy.
    modifier onlyServiceProvider() {
        require(msg.sender == callbackProxy, "PaydayVault: not proxy");
        _;
    }

    /// @notice Injected reactive-contract address must be the authorized sender.
    modifier onlyCallbackSender(address rvmId_) {
        require(rvmId_ == callbackSender, "PaydayVault: wrong sender");
        _;
    }

    /// @param callbackProxy_ Callback proxy of the destination chain (Sepolia:
    ///        0xAa14d9Cd0f788Ca23d11805986C1d8bd035D23b4).
    /// @param callbackSender_ Address of the PaydayReactive contract on Lasna.
    ///        Immutable — getting it wrong means redeploying.
    constructor(IPayable callbackProxy_, address callbackSender_) payable {
        require(address(callbackProxy_) != address(0), "PaydayVault: proxy zero");
        require(callbackSender_ != address(0), "PaydayVault: sender zero");
        owner = msg.sender;
        callbackProxy = address(callbackProxy_);
        callbackSender = callbackSender_;
        // Debt for callback execution is settled with the proxy.
        vendor = callbackProxy_;
        addAuthorizedSender(address(callbackProxy_));
    }

    /// @notice Create a recurring-payment schedule. Tokens must be deposited afterwards.
    function createSchedule(address token_, address recipient_, uint256 amountPerPeriod_)
        external
        onlyOwner
        returns (uint256 scheduleId)
    {
        require(token_ != address(0), "PaydayVault: token zero");
        require(recipient_ != address(0), "PaydayVault: recipient zero");
        require(amountPerPeriod_ > 0, "PaydayVault: amount zero");
        scheduleId = nextScheduleId++;
        schedules[scheduleId] = Schedule({
            token: token_,
            recipient: recipient_,
            amountPerPeriod: amountPerPeriod_,
            active: true,
            totalPaid: 0,
            paymentsCount: 0
        });
        emit ScheduleCreated(scheduleId, token_, recipient_, amountPerPeriod_);
    }

    /// @notice Deposit demo tokens into the vault (owner must `approve` first).
    function fund(address token_, uint256 amount_) external onlyOwner {
        require(IERC20Minimal(token_).transferFrom(msg.sender, address(this), amount_), "PaydayVault: fund failed");
        emit Funded(token_, amount_);
    }

    /// @notice Stop a schedule. The reactive contract should be unregistered too.
    function cancelSchedule(uint256 scheduleId_) external onlyOwner {
        require(schedules[scheduleId_].active, "PaydayVault: not active");
        schedules[scheduleId_].active = false;
        emit ScheduleCancelled(scheduleId_);
    }

    /// @notice Pay one period to the schedule's recipient.
    /// @dev Called by the Reactive Network callback proxy. `rvmId_` is the first
    ///      payload argument, overwritten by the network with the reactive contract
    ///      address — never trust a caller-supplied value here.
    function pay(address rvmId_, uint256 scheduleId_) external onlyServiceProvider onlyCallbackSender(rvmId_) {
        Schedule storage s = schedules[scheduleId_];
        require(s.active, "PaydayVault: schedule inactive");
        require(
            IERC20Minimal(s.token).balanceOf(address(this)) >= s.amountPerPeriod,
            "PaydayVault: insufficient vault balance"
        );
        s.totalPaid += s.amountPerPeriod;
        s.paymentsCount += 1;
        emit Paid(scheduleId_, s.recipient, s.amountPerPeriod, s.paymentsCount);
        require(IERC20Minimal(s.token).transfer(s.recipient, s.amountPerPeriod), "PaydayVault: transfer failed");
    }

    /// @notice View helper: is this schedule payable right now?
    function isPayable(uint256 scheduleId_) external view returns (bool) {
        Schedule storage s = schedules[scheduleId_];
        return s.active && IERC20Minimal(s.token).balanceOf(address(this)) >= s.amountPerPeriod;
    }
}
