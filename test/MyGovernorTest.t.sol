// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import {Test, console} from "forge-std/Test.sol";
import {MyGovernor} from "src/MyGovernor.sol";
import {Box} from "src/Box.sol";
import {GovToken} from "src/GovToken.sol";
import {TimeLock} from "src/TimeLock.sol";

contract MyGovernorTest is Test {
    MyGovernor myGovernor;
    Box box;
    TimeLock timeLock;
    GovToken govToken;

    address public user = makeAddr("user");
    uint256 public constant AMOUNT = 100e18;
    uint256 public constant MIN_DELAY = 3600; //1 hour after proposal passes before execution is allowed
    uint256 public constant VOTING_DELAY = 1;
    uint256 public constant VOTING_PERIOD = 50400; //1 week. Was set in governor contract

    address[] proposers;
    address[] executors;

    function setUp() public {
        govToken = new GovToken();
        govToken.mint(user, AMOUNT);

        vm.startPrank(user);
        govToken.delegate(user);

        timeLock = new TimeLock(MIN_DELAY, proposers, executors);
        myGovernor = new MyGovernor(govToken, timeLock);

        //grant roles to governor, remove roles from user
        bytes32 proposerRole = timeLock.PROPOSER_ROLE();
        bytes32 executorRole = timeLock.EXECUTOR_ROLE();
        bytes32 adminRole = timeLock.TIMELOCK_ADMIN_ROLE();

        timeLock.grantRole(proposerRole, address(myGovernor));
        timeLock.grantRole(executorRole, address(0)); //grant anyone this role

        timeLock.revokeRole(adminRole, user);

        vm.stopPrank();

        box = new Box();
        box.transferOwnership(address(timeLock));
    }

    function testCantUpdateBoxWithoutGovernance() public {
        vm.prank(user);
        vm.expectRevert();
        box.store(1);
    }

    function testGovernanceUpdatesBox() public {
        //create a proposal
        //vote
        //proposal passes quora
        //execution occurs after time passed

        //address[] memory targets,
        // uint256[] memory values,
        // bytes[] memory calldatas,
        // string memory description
        uint256 valueToStore = 125;
        string memory description = "update value in box to 125";
        bytes memory callData = abi.encodeWithSelector(Box.store.selector, valueToStore);
        bytes[] memory calldatas = new bytes[](1);
        calldatas[0] = callData;
        address[] memory targets = new address[](1);
        targets[0] = address(box);
        uint256[] memory values = new uint256[](1);
        values[0] = 0;

        uint256 proposalId = myGovernor.propose(targets, values, calldatas, description);

        //view proposal state
        console.log("just proposed :", uint256(myGovernor.state(proposalId))); //0 - pending

        vm.warp(block.timestamp + VOTING_DELAY + 1); //increase block number and timestamp, so proposal goes to active state
        vm.roll(block.number + VOTING_DELAY + 1);

        //view proposal state
        console.log("proposed, after voting delay: ", uint256(myGovernor.state(proposalId))); //1 - active

        //vote
        uint8 support = 1; //voting FOR
        vm.prank(user);
        myGovernor.castVote(proposalId, support);

        vm.warp(block.timestamp + VOTING_PERIOD + 1);
        vm.roll(block.number + VOTING_PERIOD + 1);

        //execution

        //must queue execution tx before executing
        bytes32 descriptionHash = keccak256(abi.encodePacked(description));
        myGovernor.queue(targets, values, calldatas, descriptionHash);

        vm.warp(block.timestamp + MIN_DELAY + 1);
        vm.roll(block.number + MIN_DELAY + 1);

        //actually execute
        myGovernor.execute(targets, values, calldatas, descriptionHash);

        assertEq(box.retrieve(), 125);
    }
}
