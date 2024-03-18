// SPDX-License-Identifier: MIT
pragma solidity ^0.8.17;

import "forge-std/Test.sol";
import {MockRouter} from "./mocks/MockRouter.sol";

contract BaseTest is Test {
    address constant UNISWAP_ROUTER = 0x7a250d5630B4cF539739dF2C5dAcb4c659F2488D;

    function setUp() public virtual {
        if (vm.envOr("STLOVE_MAINNET_FORK", false)) {
            vm.createSelectFork("mainnet", 17220629);
        } else if (vm.envOr("STLOVE_LOCAL_V2", false)) {
            _installV2();
        } else {
            vm.etch(UNISWAP_ROUTER, type(MockRouter).runtimeCode);
        }
    }

    function _installV2() private {
        address factory = 0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f;
        address weth = 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2;
        vm.etch(weth, _runtime("v2-periphery/build/WETH9", ""));
        vm.etch(factory, _runtime("v2-core/build/UniswapV2Factory", abi.encode(address(this))));
        vm.etch(UNISWAP_ROUTER, _runtime("v2-periphery/build/UniswapV2Router02", abi.encode(factory, weth)));
    }

    function _runtime(string memory artifact, bytes memory args) private returns (bytes memory) {
        string memory path = string.concat("fixtures-v2/node_modules/@uniswap/", artifact, ".json");
        string memory bytecode = vm.parseJsonString(vm.readFile(path), ".bytecode");
        bytes memory init = bytes.concat(vm.parseBytes(string.concat("0x", bytecode)), args);
        address fixture;
        assembly ("memory-safe") {
            fixture := create(0, add(init, 32), mload(init))
        }
        require(fixture.code.length != 0, "Invalid V2 fixture");
        return fixture.code;
    }

    function getWethPairAddress(address coin) internal pure returns (address addy) {
        (address addy0, address addy1) = sortNames(address(coin), 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2);

        addy = address(
            uint160(
                uint256(
                    keccak256(
                        abi.encodePacked(
                            uint8(0xff),
                            0x5C69bEe701ef814a2B6a3EDD4B1652CB9cc5aA6f,
                            keccak256(abi.encodePacked(addy0, addy1)),
                            bytes32(0x96e8ac4277198ff8b6f785478aa9a39f403cb768dd02cbee326c3e7da348845f)
                        )
                    )
                )
            )
        );
    }

    function sortNames(address test0, address test1) internal pure returns (address, address) {
        if (test0 < test1) {
            return (test0, test1);
        } else {
            return (test1, test0);
        }
    }
}
