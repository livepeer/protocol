// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.9;

import "./BondingManagerForcedClaimLateFeePoC.sol";
import { BondingManager } from "contracts/bonding/BondingManager.sol";

// forge test --match-contract BondingManagerForcedClaimLateFeeFix --fork-url <ARB_MAINNET_RPC_URL> -vvv --fork-block-number 512259100
contract BondingManagerForcedClaimLateFeeFix is BondingManagerForcedClaimLateFeePoC {
    bytes32 public constant BONDING_MANAGER_TARGET_ID = keccak256("BondingManagerTarget");
    BondingManager public newBondingManagerTarget = new BondingManager(address(CONTROLLER));

    function _deployUpgrade() internal {
        stageAndExecuteOne(
            address(CONTROLLER),
            0,
            abi.encodeWithSelector(
                CONTROLLER.setContractInfo.selector,
                BONDING_MANAGER_TARGET_ID,
                address(newBondingManagerTarget),
                bytes32(0)
            )
        );
    }

    function testUpgrade() public {
        _deployUpgrade();
        (address infoAddr, ) = CONTROLLER.getContractInfo(BONDING_MANAGER_TARGET_ID);
        assertEq(infoAddr, address(newBondingManagerTarget));
    }

    // Check that a third party cannot force a claim when the delegator hasn't claimed this round
    function testFixThirdPartyForcedClaimReverts() public {
        _deployUpgrade();

        CHEATS.prank(transcoder);
        BONDING_MANAGER.reward();

        (, , , , , uint256 lastClaimRound, ) = BONDING_MANAGER.getDelegator(delegator);
        assertLt(lastClaimRound, ROUNDS_MANAGER.currentRound(), "precondition: delegator hasn't claimed");

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.bondForWithHint(1, delegator, transcoder, address(0), address(0), address(0), address(0));
    }

    // Check that a third party cannot force a claim via transferBond when the receiver hasn't claimed this round
    function testFixThirdPartyTransferBondReverts() public {
        _deployUpgrade();

        CHEATS.prank(transcoder);
        BONDING_MANAGER.reward();

        (, , , , , uint256 lastClaimRound, ) = BONDING_MANAGER.getDelegator(delegator);
        assertLt(lastClaimRound, ROUNDS_MANAGER.currentRound(), "precondition: delegator hasn't claimed");

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.transferBond(delegator, 1, address(0), address(0), address(0), address(0));
    }

    // Check that owner (delegator themselves) can always bond for themselves
    function testFixOwnerCanBondForSelf() public {
        _deployUpgrade();

        CHEATS.prank(transcoder);
        BONDING_MANAGER.reward();

        CHEATS.prank(MINTER);
        TOKEN.mint(delegator, 1);

        CHEATS.prank(delegator);
        BONDING_MANAGER.bondForWithHint(1, delegator, transcoder, address(0), address(0), address(0), address(0));

        (, , , , , uint256 lastClaimRound, ) = BONDING_MANAGER.getDelegator(delegator);
        assertEq(lastClaimRound, ROUNDS_MANAGER.currentRound());
    }

    // Check that an unauthorized third party is blocked even after the delegator has claimed this round
    function testFixUnauthorizedThirdPartyRevertsAfterDelegatorClaimed() public {
        _deployUpgrade();

        CHEATS.prank(transcoder);
        BONDING_MANAGER.reward();

        CHEATS.prank(delegator);
        BONDING_MANAGER.claimEarnings(0);

        (, , , , , uint256 lastClaimRound, ) = BONDING_MANAGER.getDelegator(delegator);
        assertEq(lastClaimRound, ROUNDS_MANAGER.currentRound(), "delegator must have claimed this round");

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.bondForWithHint(1, delegator, transcoder, address(0), address(0), address(0), address(0));
    }

    // Check that an authorized third party is permitted before reward once the delegator has claimed (no-op claim)
    function testFixAuthorizedThirdPartyPermittedAfterDelegatorClaimed() public {
        _deployUpgrade();

        CHEATS.prank(delegator);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(attacker, true);

        CHEATS.prank(delegator);
        BONDING_MANAGER.claimEarnings(0);

        (uint256 bondedAmountBefore, , , , , , ) = BONDING_MANAGER.getDelegator(delegator);

        CHEATS.prank(attacker);
        BONDING_MANAGER.bondForWithHint(1, delegator, transcoder, address(0), address(0), address(0), address(0));

        (uint256 bondedAmountAfter, , , , , , ) = BONDING_MANAGER.getDelegator(delegator);
        assertEq(bondedAmountAfter, bondedAmountBefore + 1);
    }

    // Check that an unauthorized third party is blocked for a delegator bonded to an INACTIVE transcoder
    function testFixUnauthorizedThirdPartyRevertsForInactiveTranscoder() public {
        _deployUpgrade();

        address inactiveTranscoder = newAddr();
        address otherDelegator = newAddr();

        CHEATS.prank(MINTER);
        TOKEN.mint(otherDelegator, 500 ether);

        CHEATS.prank(otherDelegator);
        TOKEN.approve(address(BONDING_MANAGER), type(uint256).max);

        CHEATS.prank(otherDelegator);
        BONDING_MANAGER.bond(500 ether, inactiveTranscoder);

        assertFalse(BONDING_MANAGER.isActiveTranscoder(inactiveTranscoder), "must be inactive");

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.bondForWithHint(
            1,
            otherDelegator,
            inactiveTranscoder,
            address(0),
            address(0),
            address(0),
            address(0)
        );
    }

    // Check that an authorized third party is permitted for a delegator bonded to an INACTIVE transcoder without waiting for reward
    function testFixAuthorizedThirdPartyPermittedForInactiveTranscoder() public {
        _deployUpgrade();

        address inactiveTranscoder = newAddr();
        address otherDelegator = newAddr();

        CHEATS.prank(MINTER);
        TOKEN.mint(otherDelegator, 500 ether);

        CHEATS.prank(otherDelegator);
        TOKEN.approve(address(BONDING_MANAGER), type(uint256).max);

        CHEATS.prank(otherDelegator);
        BONDING_MANAGER.bond(500 ether, inactiveTranscoder);

        assertFalse(BONDING_MANAGER.isActiveTranscoder(inactiveTranscoder), "must be inactive");

        CHEATS.prank(otherDelegator);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(attacker, true);

        CHEATS.prank(attacker);
        BONDING_MANAGER.bondForWithHint(
            1,
            otherDelegator,
            inactiveTranscoder,
            address(0),
            address(0),
            address(0),
            address(0)
        );
        (uint256 bondedAmount, , address delegateAddress, , , , ) = BONDING_MANAGER.getDelegator(otherDelegator);
        assertEq(delegateAddress, inactiveTranscoder);
        assertEq(bondedAmount, 500 ether + 1);
    }

    // Check that an authorized third party (via `setThirdPartyBonderAuthorization`) cannot force a claim before the transcoder called reward
    function testFixAuthorizedThirdPartyRevertsBeforeReward() public {
        _deployUpgrade();

        address authorizedThirdParty = newAddr();

        CHEATS.prank(MINTER);
        TOKEN.mint(authorizedThirdParty, 100);

        CHEATS.prank(authorizedThirdParty);
        TOKEN.approve(address(BONDING_MANAGER), type(uint256).max);

        CHEATS.prank(delegator);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(authorizedThirdParty, true);

        CHEATS.prank(authorizedThirdParty);
        CHEATS.expectRevert("ILLEGAL_CLAIM_EARNINGS");
        BONDING_MANAGER.bondForWithHint(1, delegator, transcoder, address(0), address(0), address(0), address(0));
    }

    // Check that an authorized third party (via `setThirdPartyBonderAuthorization`) can bond-for once the transcoder called reward
    function testFixAuthorizedThirdPartyPermittedAfterReward() public {
        _deployUpgrade();

        address authorizedThirdParty = newAddr();

        CHEATS.prank(MINTER);
        TOKEN.mint(authorizedThirdParty, 100);

        CHEATS.prank(authorizedThirdParty);
        TOKEN.approve(address(BONDING_MANAGER), type(uint256).max);

        CHEATS.prank(delegator);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(authorizedThirdParty, true);

        CHEATS.prank(transcoder);
        BONDING_MANAGER.reward();

        // The bond also claims the delegator's earnings, so compare against the stake including this round's rewards
        uint256 pendingStakeBefore = BONDING_MANAGER.pendingStake(delegator, 0);

        CHEATS.prank(authorizedThirdParty);
        BONDING_MANAGER.bondForWithHint(1, delegator, transcoder, address(0), address(0), address(0), address(0));

        (uint256 bondedAmountAfter, , , , , , ) = BONDING_MANAGER.getDelegator(delegator);
        assertEq(bondedAmountAfter, pendingStakeBefore + 1);
    }

    // Check that revoking authorization re-blocks the previously authorized third party
    function testFixRevokedAuthorizationBlocksThirdParty() public {
        _deployUpgrade();

        address authorizedThirdParty = newAddr();

        CHEATS.prank(MINTER);
        TOKEN.mint(authorizedThirdParty, 100);

        CHEATS.prank(authorizedThirdParty);
        TOKEN.approve(address(BONDING_MANAGER), type(uint256).max);

        CHEATS.prank(delegator);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(authorizedThirdParty, true);

        CHEATS.prank(delegator);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(authorizedThirdParty, false);

        CHEATS.prank(transcoder);
        BONDING_MANAGER.reward();

        CHEATS.prank(authorizedThirdParty);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.bondForWithHint(1, delegator, transcoder, address(0), address(0), address(0), address(0));
    }

    // Check that a third party cannot pre-plant the delegate of an account that has never bonded via bondForWithHint()
    function testFixPrePlantViaBondForReverts() public {
        _deployUpgrade();

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.bondForWithHint(1, freshAccount, attacker, address(0), address(0), address(0), address(0));
    }

    // Check that a third party cannot pre-plant the delegate of an account that has never bonded via transferBond()
    function testFixPrePlantViaTransferBondReverts() public {
        _deployUpgrade();

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.transferBond(freshAccount, 1, address(0), address(0), address(0), address(0));
    }

    // Check that a third party cannot pre-plant the delegate of a fully unbonded delegator, which keeps its choice of delegate on rebond
    function testFixPrePlantAfterFullUnbondReverts() public {
        _deployUpgrade();

        CHEATS.prank(delegator);
        BONDING_MANAGER.unbond(1_000 ether);

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.bondForWithHint(1, delegator, attacker, address(0), address(0), address(0), address(0));

        CHEATS.prank(delegator);
        BONDING_MANAGER.rebondFromUnbonded(transcoder, 0);
        (uint256 bondedAmount, , address delegateAddress, , , , ) = BONDING_MANAGER.getDelegator(delegator);
        assertEq(delegateAddress, transcoder);
        assertEq(bondedAmount, 1_000 ether);
    }

    // Check that a third party cannot front-run a wallet move by pre-planting the delegate of the new wallet
    function testFixGiftingFrontrunReverts() public {
        _deployUpgrade();

        address newWallet = newAddr();

        CHEATS.prank(attacker);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.bondForWithHint(1, newWallet, attacker, address(0), address(0), address(0), address(0));
    }

    // Check that transferring stake to a new wallet reverts without the new wallet's authorization
    function testFixUnauthorizedWalletMoveReverts() public {
        _deployUpgrade();

        address newWallet = newAddr();

        CHEATS.prank(delegator);
        CHEATS.expectRevert("UNAUTHORIZED_BONDER");
        BONDING_MANAGER.transferBond(newWallet, 1_000 ether, address(0), address(0), address(0), address(0));
    }

    // Check that once the new wallet authorizes the delegator, the moved stake keeps the delegator's delegate
    function testFixAuthorizedWalletMoveKeepsDelegate() public {
        _deployUpgrade();

        address newWallet = newAddr();

        CHEATS.prank(newWallet);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(delegator, true);

        CHEATS.prank(delegator);
        BONDING_MANAGER.transferBond(newWallet, 1_000 ether, address(0), address(0), address(0), address(0));

        (uint256 bondedAmount, , address delegateAddress, , , , ) = BONDING_MANAGER.getDelegator(newWallet);
        assertEq(delegateAddress, transcoder);
        assertEq(bondedAmount, 1_000 ether);
    }

    // Check that an authorized third party can still gift to an account that has never bonded
    function testFixAuthorizedGiftToFreshAccount() public {
        _deployUpgrade();

        CHEATS.prank(freshAccount);
        BONDING_MANAGER.setThirdPartyBonderAuthorization(attacker, true);

        CHEATS.prank(attacker);
        BONDING_MANAGER.bondForWithHint(1, freshAccount, transcoder, address(0), address(0), address(0), address(0));
        (uint256 bondedAmount, , address delegateAddress, , , , ) = BONDING_MANAGER.getDelegator(freshAccount);
        assertEq(delegateAddress, transcoder);
        assertEq(bondedAmount, 1);
    }

    // Check that a legit DelegatorPool can transfer a share without the account's authorization
    function testFixDelegatorPoolClaimSucceedsWithoutAuthorization() public {
        _deployUpgrade();

        CHEATS.prank(L2_MIGRATOR);
        IDelegatorPool(DELEGATOR_POOL).claim(UNCLAIMED_DELEGATOR, UNCLAIMED_DELEGATOR_STAKE);

        (uint256 bondedAmount, , address delegateAddress, , , , ) = BONDING_MANAGER.getDelegator(UNCLAIMED_DELEGATOR);
        assertEq(delegateAddress, DELEGATOR_POOL_TRANSCODER);
        assertGt(bondedAmount, 0);
    }
}
