// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test} from "forge-std/Test.sol";
import {Ownable} from "solady/src/auth/Ownable.sol";
import {Coin} from "../src/Coin.sol";

contract CoinTest is Test {
    address private constant ROUTER = 0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D;
    address private constant STAKING = address(0xCAFE);

    function testFuzzPackedMetadataAndPermitDomain(bytes31 raw, uint8 length) public {
        uint256 n = bound(length, 1, 31);
        bytes memory data = new bytes(n);
        for (uint256 i; i < n; ++i) {
            data[i] = raw[i];
        }
        Coin coin = new Coin(STAKING, string(data), "X", 100, address(this), 10_000, 0);
        assertEq(coin.name(), string(data));
        assertEq(coin.symbol(), "X");
        bytes32 typeHash =
            keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)");
        assertEq(
            coin.DOMAIN_SEPARATOR(),
            keccak256(abi.encode(typeHash, keccak256(data), keccak256("1"), block.chainid, address(coin)))
        );
    }

    function testFullPrecisionSupplyAndPermanentLock() public {
        Coin coin =
            new Coin{value: 1 ether}(STAKING, "Test", "T", type(uint256).max, address(this), 5_000, type(uint256).max);
        assertEq(coin.balanceOf(address(this)), type(uint256).max / 2);
        assertEq(coin.balanceOf(address(coin)), type(uint256).max / 2 + 1);
        assertEq(coin.totalSupply(), type(uint256).max);
        assertEq(coin.LIQUIDITY_LOCKED_UNTIL(), type(uint256).max);
        assertEq(coin.allowance(address(coin), ROUTER), 0);
        vm.expectRevert(Coin.LiquidityLocked.selector);
        coin.withdrawLP();
    }

    function testInvalidAllocationRejected() public {
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin{value: 1 ether}(STAKING, "Test", "T", 10, address(this), 10_000, 0);
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin(STAKING, "Test", "T", 10, address(this), 9_999, 0);
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin(STAKING, "Test", "T", 0, address(this), 10_000, 0);
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin(STAKING, "Test", "T", 10, address(this), 10_001, 0);
    }

    function testRejectInvalidMetadataAndRoles() public {
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin(STAKING, "", "T", 10, address(this), 10_000, 0);
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin(STAKING, "Test", new string(32), 10, address(this), 10_000, 0);
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin(address(0), "Test", "T", 10, address(this), 10_000, 0);
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        new Coin(STAKING, "Test", "T", 10, address(0), 10_000, 0);
    }

    function testMintAndLiquidityRoles() public {
        Coin coin = new Coin(STAKING, "Test", "T", 10, address(this), 10_000, 0);
        vm.expectRevert(Ownable.Unauthorized.selector);
        coin.mint(address(this), 2);
        vm.prank(STAKING);
        coin.mint(address(this), 2);
        assertEq(coin.balanceOf(address(this)), 12);
        vm.startPrank(STAKING);
        vm.expectRevert(Coin.InvalidInitializationParams.selector);
        coin.mint(address(0), 1);
        vm.expectRevert(Ownable.Unauthorized.selector);
        coin.initializeLiquidity();
        vm.expectRevert(Ownable.Unauthorized.selector);
        coin.withdrawLP();
        vm.stopPrank();
        vm.expectRevert(Coin.InvalidLiquidity.selector);
        coin.initializeLiquidity();
        vm.expectRevert(Coin.InvalidLiquidity.selector);
        coin.withdrawLP();
    }
}
