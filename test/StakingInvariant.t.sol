// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Test, Vm} from "forge-std/Test.sol";
import {StakingLove} from "../src/StakingLove.sol";
import {MockERC721} from "./mocks/MockERC721.sol";
import {MockERC20a} from "./mocks/MockERC20.sol";

contract StakeHandler {
    Vm private constant vm = Vm(address(uint160(uint256(keccak256("hevm cheat code")))));
    StakingLove private immutable staking;
    MockERC721 public immutable nft;
    uint256[6] public since;
    bool[6] public paid;
    uint256 public rewards;

    constructor(StakingLove target) {
        staking = target;
        nft = new MockERC721();
        nft.setApprovalForAll(address(target), true);
    }

    function advance(uint32 secondsElapsed) external {
        vm.warp(block.timestamp + (secondsElapsed % 4 days));
    }

    function toggleStake(uint8 token) external {
        uint256 id = token % 6;
        if (since[id] == 0) {
            staking.stake(id, address(nft));
            since[id] = block.timestamp;
        } else if (block.timestamp >= since[id] + 120) {
            staking.unstake(id, address(nft));
            since[id] = 0;
            paid[id] = false;
        }
    }

    function claim(uint8 token) external {
        uint256 id = token % 6;
        if (since[id] == 0 || paid[id] || block.timestamp < since[id] + 1 days) return;
        staking.collectRewards(id, address(nft));
        rewards += 7 * ((block.timestamp - since[id]) / 1 days);
        paid[id] = true;
    }
}

contract StakingInvariantTest is Test {
    StakeHandler private handler;
    StakingLove private staking;
    MockERC20a private reward;
    MockERC721 private nft;

    function setUp() public {
        staking = StakingLove(deployCode("StakingLove.sol:StakingLove"));
        handler = new StakeHandler(staking);
        nft = handler.nft();
        reward = new MockERC20a();
        staking.updateCollectionToken(address(nft), address(reward));
        staking.setDaoValue(7);
        reward.transfer(address(staking), reward.totalSupply());
        targetContract(address(handler));
    }

    function excludeSelectors() external pure returns (FuzzSelector[] memory) {
        return new FuzzSelector[](0);
    }

    function invariantCustodyAndClaimsMatchModel() public {
        for (uint256 id; id < 6; ++id) {
            uint256 start = handler.since(id);
            assertEq(nft.ownerOf(id), start == 0 ? address(handler) : address(staking));
            assertEq(staking.userdata(address(nft), id), start == 0 ? address(0) : address(handler));
            assertEq(staking.miloscStakingInfosTime(address(nft), id), start);
            assertEq(staking.collected(address(nft), id), handler.paid(id));
        }
        assertEq(reward.balanceOf(address(handler)), handler.rewards());
        assertEq(reward.balanceOf(address(staking)) + handler.rewards(), reward.totalSupply());
    }
}
