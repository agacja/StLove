// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {ERC20} from "solady/src/tokens/ERC20.sol";
import {Ownable} from "solady/src/auth/Ownable.sol";
import {FixedPointMathLib} from "solady/src/utils/FixedPointMathLib.sol";
import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";
import {IUniswapV2Router} from "./interface/IUniswapV2Router.sol";

contract Coin is ERC20, Ownable {
    error LiquidityLocked();
    error InvalidInitializationParams();
    error InvalidLiquidity();

    address private constant UNISWAP_ROUTER = 0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D;
    address private constant UNISWAP_FACTORY = 0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f;
    address private constant WETH = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
    bytes32 private constant POOL_INITCODE_HASH = 0x96e8ac4277198ff8b6f785478aa9a39f403cb768dd02cbee326c3e7da348845f;

    uint256 public immutable LIQUIDITY_LOCKED_UNTIL;
    address public immutable UNISWAP_PAIR;
    address private immutable stakingLove;

    bytes32 private immutable _NAME;
    bytes32 private immutable _SYMBOL;
    uint256 private immutable _poolETH;
    bool private _initialized;

    constructor(
        address _stakingLove,
        string memory name_,
        string memory sym,
        uint256 fullTotalSupply,
        address _deployer,
        uint256 _teamBps,
        uint256 liquidityLockPeriodInSeconds
    ) payable {
        if (
            _stakingLove == address(0) || _deployer == address(0) || fullTotalSupply == 0 || _teamBps > 10_000
                || (_teamBps == 10_000) != (msg.value == 0)
        ) revert InvalidInitializationParams();

        _NAME = _pack(name_);
        _SYMBOL = _pack(sym);
        stakingLove = _stakingLove;
        _initializeOwner(_deployer);
        _poolETH = msg.value;
        UNISWAP_PAIR = _wethPair();
        LIQUIDITY_LOCKED_UNTIL = liquidityLockPeriodInSeconds > type(uint256).max - block.timestamp
            ? type(uint256).max
            : block.timestamp + liquidityLockPeriodInSeconds;

        uint256 teamTokens = FixedPointMathLib.fullMulDiv(fullTotalSupply, _teamBps, 10_000);
        uint256 poolTokens = fullTotalSupply - teamTokens;
        if (teamTokens != 0) _mint(_deployer, teamTokens);
        if (poolTokens != 0) _mint(address(this), poolTokens);
    }

    function _pack(string memory value) private pure returns (bytes32 packed) {
        uint256 length = bytes(value).length;
        if (length == 0 || length > 31) revert InvalidInitializationParams();
        assembly ("memory-safe") {
            let padding := mul(sub(31, length), 8)
            packed := shl(padding, shr(padding, mload(add(value, 31))))
        }
    }

    function _unpack(bytes32 packed) private pure returns (string memory value) {
        value = new string(uint8(packed[0]));
        assembly ("memory-safe") {
            mstore(add(value, 32), shl(8, packed))
        }
    }

    function name() public view override returns (string memory) {
        return _unpack(_NAME);
    }

    function symbol() public view override returns (string memory) {
        return _unpack(_SYMBOL);
    }

    function _wethPair() private view returns (address pair) {
        assembly ("memory-safe") {
            let first := address()
            let second := WETH
            if gt(first, second) {
                first := WETH
                second := address()
            }
            let ptr := mload(0x40)
            mstore(ptr, shl(96, first))
            mstore(add(ptr, 20), shl(96, second))
            let salt := keccak256(ptr, 40)
            mstore8(ptr, 0xff)
            mstore(add(ptr, 1), shl(96, UNISWAP_FACTORY))
            mstore(add(ptr, 21), salt)
            mstore(add(ptr, 53), POOL_INITCODE_HASH)
            pair := and(keccak256(ptr, 85), 0xffffffffffffffffffffffffffffffffffffffff)
        }
    }

    function initializeLiquidity() external onlyOwner {
        if (_initialized) revert AlreadyInitialized();
        uint256 tokens = balanceOf(address(this));
        uint256 eth = _poolETH;
        if (tokens == 0 || eth == 0) revert InvalidLiquidity();
        _initialized = true;

        uint256 beforeLP = SafeTransferLib.balanceOf(UNISWAP_PAIR, address(this));
        _approve(address(this), UNISWAP_ROUTER, tokens);
        (uint256 usedTokens, uint256 usedETH, uint256 lp) = IUniswapV2Router(UNISWAP_ROUTER).addLiquidityETH{value: eth}(
            address(this), tokens, tokens, eth, address(this), block.timestamp
        );
        _approve(address(this), UNISWAP_ROUTER, 0);
        if (
            usedTokens != tokens || usedETH != eth || lp == 0 || balanceOf(address(this)) != 0
                || SafeTransferLib.balanceOf(UNISWAP_PAIR, address(this)) != beforeLP + lp
        ) revert InvalidLiquidity();
    }

    function withdrawLP() external onlyOwner {
        if (block.timestamp < LIQUIDITY_LOCKED_UNTIL) revert LiquidityLocked();
        if (!_initialized || SafeTransferLib.safeTransferAll(UNISWAP_PAIR, owner()) == 0) revert InvalidLiquidity();
    }

    function mint(address to, uint256 amount) external {
        if (msg.sender != stakingLove) revert Unauthorized();
        if (to == address(0)) revert InvalidInitializationParams();
        _mint(to, amount);
    }
}
