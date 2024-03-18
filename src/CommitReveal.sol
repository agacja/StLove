// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

contract CommitReveal {
    error InvalidCommitment();

    uint256 public constant COMMITMENT_LIFESPAN = 1 days;
    uint256 public constant COMMITMENT_PERIOD = 1 minutes;

    mapping(address committer => mapping(bytes32 commitmentHash => uint256 timestamp)) internal _commitments;

    function commit(bytes32 commitmentHash) external {
        _commitments[msg.sender][commitmentHash] = block.timestamp;
    }

    function calculateCommitmentHash(string calldata name, bytes32 salt) public pure returns (bytes32 result) {
        uint256 length = bytes(name).length;
        if (length == 0 || length > 31 || bytes(name)[length - 1] == 0) revert InvalidCommitment();
        assembly ("memory-safe") {
            mstore(0, salt)
            mstore(0x20, 0)
            calldatacopy(0x20, name.offset, name.length)
            result := keccak256(0, 0x40)
        }
    }

    function getCommitment(address committer, bytes32 commitmentHash) public view returns (uint256) {
        return _commitments[committer][commitmentHash];
    }

    function _validateCommitment(bytes32 salt, string calldata name) internal {
        bytes32 commitmentHash = calculateCommitmentHash(name, salt);
        uint256 created = getCommitment(msg.sender, commitmentHash);
        if (
            created == 0 || block.timestamp < created + COMMITMENT_PERIOD
                || block.timestamp > created + COMMITMENT_LIFESPAN
        ) {
            revert InvalidCommitment();
        }
        delete _commitments[msg.sender][commitmentHash];
    }
}
