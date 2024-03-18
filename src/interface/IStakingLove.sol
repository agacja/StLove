// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

interface IStakingLove {
    function mintRewards(uint256 tokenId, address nft) external;
    function collectRewards(uint256 tokenId, address nft) external;
}
