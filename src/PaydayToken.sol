// SPDX-License-Identifier: MIT
pragma solidity ^0.8.29;

/// @title PaydayToken
/// @notice Minimal ERC-20 used ONLY as demo money for the Payday vault on testnet.
/// @dev No decimals games: 18 decimals, owner-only mint so the demo can fund the vault.
contract PaydayToken {
    string public name = "Payday Test Token";
    string public symbol = "PAYD";
    uint8 public decimals = 18;

    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    address public owner;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor() {
        owner = msg.sender;
    }

    modifier onlyOwner() {
        require(msg.sender == owner, "PaydayToken: not owner");
        _;
    }

    function mint(address to_, uint256 amount_) external onlyOwner {
        require(to_ != address(0), "PaydayToken: mint to zero");
        totalSupply += amount_;
        balanceOf[to_] += amount_;
        emit Transfer(address(0), to_, amount_);
    }

    function transfer(address to_, uint256 amount_) external returns (bool) {
        _transfer(msg.sender, to_, amount_);
        return true;
    }

    function approve(address spender_, uint256 amount_) external returns (bool) {
        allowance[msg.sender][spender_] = amount_;
        emit Approval(msg.sender, spender_, amount_);
        return true;
    }

    function transferFrom(address from_, address to_, uint256 amount_) external returns (bool) {
        uint256 allowed = allowance[from_][msg.sender];
        require(allowed >= amount_, "PaydayToken: allowance too low");
        if (allowed != type(uint256).max) {
            allowance[from_][msg.sender] = allowed - amount_;
        }
        _transfer(from_, to_, amount_);
        return true;
    }

    function _transfer(address from_, address to_, uint256 amount_) internal {
        require(to_ != address(0), "PaydayToken: transfer to zero");
        require(balanceOf[from_] >= amount_, "PaydayToken: balance too low");
        balanceOf[from_] -= amount_;
        balanceOf[to_] += amount_;
        emit Transfer(from_, to_, amount_);
    }
}
