// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Vm} from "forge-std/Vm.sol";
import {ERC20} from "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";
import {Coin} from "../../src/Coin.sol";

contract MockPair is ERC20 {
    constructor() ERC20("Mock LP", "MLP") {}

    function deposit(address recipient, uint256 amount) external payable {
        _mint(recipient, amount);
    }
}

contract MockRouter {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));

    function addLiquidityETH(
        address token,
        uint256 desired,
        uint256 minimum,
        uint256 minimumETH,
        address to,
        uint256 deadline
    ) external payable returns (uint256, uint256, uint256) {
        require(deadline >= block.timestamp && minimum == desired && minimumETH == msg.value);
        address pair = Coin(token).UNISWAP_PAIR();
        require(pair.code.length == 0);
        vm.etch(pair, type(MockPair).runtimeCode);
        require(Coin(token).transferFrom(msg.sender, pair, desired));
        uint256 liquidity = Math.sqrt(desired * msg.value) - 1000;
        MockPair(pair).deposit{value: msg.value}(to, liquidity);
        return (desired, msg.value, liquidity);
    }
}
