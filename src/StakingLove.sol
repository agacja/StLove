// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Ownable} from "solady/src/auth/Ownable.sol";
import {SafeTransferLib} from "solady/src/utils/SafeTransferLib.sol";
import {IERC721} from "@openzeppelin/contracts/token/ERC721/IERC721.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";
import {IERC20, SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {ERC165Checker} from "@openzeppelin/contracts/utils/introspection/ERC165Checker.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {Coin} from "./Coin.sol";
import {CommitReveal} from "./CommitReveal.sol";
import {UltraVerifier} from "./plonk_vk.sol";

error NotGoodPerson();

contract StakingLove is Ownable, IERC721Receiver, CommitReveal, ReentrancyGuard {
    using SafeERC20 for IERC20;

    error InvalidOwner();
    error InvalidCollection();
    error InvalidTransfer();
    error AlreadyStaked();
    error NotStaker();
    error StakeLocked();
    error AlreadyCollected();
    error NoRewardDue();
    error WrongRewardToken();
    error InvalidPool();
    error EmptyBatch();
    error InvalidLockDuration();

    event Staked(address indexed nft, uint256 indexed tokenId, address indexed account, uint256 unlockAt);
    event Unstaked(address indexed nft, uint256 indexed tokenId, address indexed account);
    event RewardPaid(
        address indexed nft, uint256 indexed tokenId, address indexed account, address token, uint256 amount
    );
    event CollectionTokenUpdated(address indexed nft, address indexed token);

    UltraVerifier public immutable verifier = new UltraVerifier();
    uint256 public constant MINT_RATE = 10;
    uint256 private DaoValue;
    uint256 public lifeSpan = 120 seconds;

    struct Terms {
        address rewardToken;
        uint96 unlockAt;
        uint256 dailyRate;
    }

    mapping(address => mapping(uint256 => address)) public userdata;
    mapping(address => mapping(uint256 => uint256)) public miloscStakingInfosTime;
    mapping(address => mapping(uint256 => bool)) public collected;
    mapping(address => mapping(uint256 => Terms)) public terms;
    mapping(address => address) public collectiontokentype;
    mapping(address => address) public issuedCoins;

    constructor() {
        _initializeOwner(msg.sender);
    }

    function _setOwner(address newOwner) internal override {
        if (newOwner == address(0) || newOwner == address(this)) revert InvalidOwner();
        super._setOwner(newOwner);
    }

    function stake(uint256 tokenIds, address _nft) external nonReentrant {
        _stake(_nft, tokenIds);
    }

    function StakeBunch(uint256[] calldata tokenIds, address _nft) external nonReentrant {
        if (tokenIds.length == 0) revert EmptyBatch();
        for (uint256 i; i < tokenIds.length; ++i) {
            _stake(_nft, tokenIds[i]);
        }
    }

    function _stake(address nft, uint256 tokenId) private {
        if (userdata[nft][tokenId] != address(0)) revert AlreadyStaked();
        address token = collectiontokentype[nft];
        uint256 unlockAt = block.timestamp + lifeSpan;
        if (unlockAt > type(uint96).max) revert InvalidLockDuration();
        uint256 dailyRate = token != address(0) && token == issuedCoins[nft] ? MINT_RATE : DaoValue;
        userdata[nft][tokenId] = msg.sender;
        miloscStakingInfosTime[nft][tokenId] = block.timestamp;
        terms[nft][tokenId] = Terms(token, uint96(unlockAt), dailyRate);
        _transferNFT(nft, msg.sender, address(this), tokenId);
        emit Staked(nft, tokenId, msg.sender, unlockAt);
    }

    function unstake(uint256 tokenIds, address _nft) external nonReentrant {
        _unstake(_nft, tokenIds);
    }

    function UnstakeBunch(uint256[] calldata tokenIds, address _nft) external nonReentrant {
        if (tokenIds.length == 0) revert EmptyBatch();
        for (uint256 i; i < tokenIds.length; ++i) {
            _unstake(_nft, tokenIds[i]);
        }
    }

    function _checkMatureStake(address nft, uint256 tokenId) private view {
        if (userdata[nft][tokenId] != msg.sender) revert NotStaker();
        if (block.timestamp < terms[nft][tokenId].unlockAt) revert StakeLocked();
    }

    function _unstake(address nft, uint256 tokenId) private {
        _checkMatureStake(nft, tokenId);
        delete userdata[nft][tokenId];
        delete miloscStakingInfosTime[nft][tokenId];
        delete collected[nft][tokenId];
        delete terms[nft][tokenId];
        _transferNFT(nft, address(this), msg.sender, tokenId);
        emit Unstaked(nft, tokenId, msg.sender);
    }

    function _transferNFT(address nft, address from, address to, uint256 tokenId) private {
        if (nft.code.length == 0 || IERC721(nft).ownerOf(tokenId) != from) revert InvalidTransfer();
        assembly ("memory-safe") {
            let ptr := mload(0x40)
            mstore(ptr, shl(224, 0x23b872dd))
            mstore(add(ptr, 4), and(from, 0xffffffffffffffffffffffffffffffffffffffff))
            mstore(add(ptr, 36), and(to, 0xffffffffffffffffffffffffffffffffffffffff))
            mstore(add(ptr, 68), tokenId)
            if iszero(call(gas(), nft, 0, ptr, 100, 0, 0)) {
                returndatacopy(ptr, 0, returndatasize())
                revert(ptr, returndatasize())
            }
        }
        if (IERC721(nft).ownerOf(tokenId) != to) revert InvalidTransfer();
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure returns (bytes4) {
        revert InvalidTransfer();
    }

    function recoverUntrackedNFT(address nft, uint256 tokenId, address recipient) external onlyOwner nonReentrant {
        if (userdata[nft][tokenId] != address(0)) revert AlreadyStaked();
        if (recipient == address(0) || recipient == address(this)) revert InvalidTransfer();
        _transferNFT(nft, address(this), recipient, tokenId);
    }

    function collectRewards(uint256 tokenIds, address _nft) external nonReentrant {
        _claim(_nft, tokenIds, false);
    }

    function mintRewards(uint256 tokenIds, address _nft) external nonReentrant {
        _claim(_nft, tokenIds, true);
    }

    function _claim(address nft, uint256 tokenId, bool mint) private {
        _checkMatureStake(nft, tokenId);
        if (collected[nft][tokenId]) revert AlreadyCollected();
        Terms memory stakeTerms = terms[nft][tokenId];
        address token = stakeTerms.rewardToken;
        if (token.code.length == 0 || mint != (issuedCoins[nft] == token)) revert WrongRewardToken();
        uint256 amount = ((block.timestamp - miloscStakingInfosTime[nft][tokenId]) / 1 days) * stakeTerms.dailyRate;
        if (amount == 0) revert NoRewardDue();
        if (IERC721(nft).ownerOf(tokenId) != address(this)) revert InvalidTransfer();

        collected[nft][tokenId] = true;
        uint256 beforeBalance = IERC20(token).balanceOf(msg.sender);
        if (mint) {
            Coin(token).mint(msg.sender, amount);
        } else {
            IERC20(token).safeTransfer(msg.sender, amount);
        }
        if (IERC20(token).balanceOf(msg.sender) != beforeBalance + amount) revert InvalidTransfer();
        emit RewardPaid(nft, tokenId, msg.sender, token, amount);
    }

    function createPool(
        address _nft,
        address _stakingLove,
        string calldata name,
        string calldata sym,
        uint256 totalSupply,
        uint256 teamBps,
        uint256 liquidityLockPeriodInSeconds,
        bytes32 salt,
        bytes calldata proof
    ) external payable onlyOwner nonReentrant returns (Coin meme) {
        if (_stakingLove != address(this) || collectiontokentype[_nft] != address(0) || issuedCoins[_nft] != address(0))
        {
            revert InvalidPool();
        }
        _checkCollection(_nft);
        _validateCommitment(salt, name);
        if (proof.length != 0x860) revert NotGoodPerson();
        try verifier.verify_noinputs(proof) returns (bool valid) {
            if (!valid) revert NotGoodPerson();
        } catch {
            revert NotGoodPerson();
        }

        meme = new Coin{salt: salt, value: msg.value}(
            address(this), name, sym, totalSupply * 1e18, address(this), teamBps, liquidityLockPeriodInSeconds
        );
        issuedCoins[_nft] = address(meme);
        collectiontokentype[_nft] = address(meme);
        if (teamBps < 10000) meme.initializeLiquidity();
        emit CollectionTokenUpdated(_nft, address(meme));
    }

    function withdrawLP(address nft) external onlyOwner nonReentrant {
        address token = issuedCoins[nft];
        if (token == address(0)) revert InvalidPool();
        Coin(token).withdrawLP();
        IERC20 pair = IERC20(Coin(token).UNISWAP_PAIR());
        pair.safeTransfer(owner(), pair.balanceOf(address(this)));
    }

    function setDaoValue(uint256 _DaoValue) external onlyOwner {
        DaoValue = _DaoValue;
    }

    function getDaoValue() external view returns (uint256) {
        return DaoValue;
    }

    function setlifespan(uint256 _lifeSpan) external onlyOwner {
        if (_lifeSpan > type(uint96).max - block.timestamp) revert InvalidLockDuration();
        lifeSpan = _lifeSpan;
    }

    function userStakingmiloscStakingInfosTime(address nftproject, uint256 tokenId) external view returns (uint256) {
        return miloscStakingInfosTime[nftproject][tokenId];
    }

    function _checkCollection(address nft) private view {
        if (!ERC165Checker.supportsInterface(nft, type(IERC721).interfaceId)) revert InvalidCollection();
    }

    function updateCollectionToken(address _nft, address _token) external onlyOwner {
        _checkCollection(_nft);
        if (
            _token.code.length == 0 || issuedCoins[_nft] != address(0)
                || ERC165Checker.supportsInterface(_token, type(IERC721).interfaceId)
        ) revert WrongRewardToken();
        collectiontokentype[_nft] = _token;
        emit CollectionTokenUpdated(_nft, _token);
    }

    function safeadd() public view returns (address) {
        return owner();
    }

    function withdrawTokens(address _token) external onlyOwner nonReentrant {
        if (_token == address(0)) {
            SafeTransferLib.safeTransferETH(safeadd(), address(this).balance);
        } else {
            if (ERC165Checker.supportsInterface(_token, type(IERC721).interfaceId)) revert InvalidTransfer();
            IERC20 token = IERC20(_token);
            token.safeTransfer(safeadd(), token.balanceOf(address(this)));
        }
    }
}
