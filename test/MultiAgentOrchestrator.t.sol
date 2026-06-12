// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

import "forge-std/Test.sol";
import "../src/MultiAgentOrchestrator.sol";

contract MultiAgentOrchestratorTest is Test {
    MultiAgentOrchestrator orchestrator;
    address owner;
    address agentAWallet;
    address agentBWallet;
    address agentCWallet;
    address creator;

    function setUp() public {
        owner = address(this);
        agentAWallet = address(0x1111);
        agentBWallet = address(0x2222);
        agentCWallet = address(0x3333);
        creator = address(0x4444);
        vm.deal(owner, 100 ether);
        vm.deal(creator, 100 ether);
        vm.deal(agentAWallet, 10 ether);
        orchestrator = new MultiAgentOrchestrator();
    }

    function testInitialState() public view {
        assertEq(orchestrator.owner(), owner);
        assertEq(orchestrator.agentCount(), 0);
        assertEq(orchestrator.missionCount(), 0);
    }

    function testRegisterAgent() public {
        uint256 id = orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        assertEq(id, 0);
        assertEq(orchestrator.agentCount(), 1);
    }

    function testCannotRegisterDuplicate() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        vm.expectRevert("Agent already registered");
        orchestrator.registerAgent(agentAWallet, "Agent A Dup", "orchestration");
    }

    function testCreateMission() public {
        vm.prank(creator);
        uint256 id = orchestrator.createMission{value: 1 ether}("Test mission", "capability");
        assertEq(id, 0);
        assertEq(orchestrator.missionCount(), 1);
    }

    function testAssignMission() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test mission", "capability");
        orchestrator.assignMission(0, 0);
        (,,,,,MultiAgentOrchestrator.MissionStatus status,) = orchestrator.getMission(0);
        assertEq(uint256(status), uint256(MultiAgentOrchestrator.MissionStatus.Assigned));
    }

    function testHireSubAgent() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        orchestrator.registerAgent(agentBWallet, "Agent B", "execution");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test mission", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentAWallet);
        orchestrator.hireSubAgent(0, 1, 0.3 ether);
        (,,,,,MultiAgentOrchestrator.MissionStatus status,) = orchestrator.getMission(0);
        assertEq(uint256(status), uint256(MultiAgentOrchestrator.MissionStatus.InProgress));
    }

    function testCompleteMission() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        orchestrator.registerAgent(agentBWallet, "Agent B", "execution");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test mission", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentAWallet);
        orchestrator.hireSubAgent(0, 1, 0.3 ether);
        bytes32 deliverable = keccak256("mission-complete");
        uint256 balanceBefore = agentAWallet.balance;
        vm.prank(agentAWallet);
        orchestrator.completeMission(0, deliverable);
        (,,,,,MultiAgentOrchestrator.MissionStatus status,) = orchestrator.getMission(0);
        assertEq(uint256(status), uint256(MultiAgentOrchestrator.MissionStatus.Completed));
        assertGt(agentAWallet.balance, balanceBefore);
    }

    function testReputationIncrease() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test mission", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentAWallet);
        orchestrator.completeMission(0, keccak256("done"));
        (,,,,uint256 reputation,,) = orchestrator.getAgent(0);
        assertEq(reputation, 105);
    }

    function testCannotHireSelf() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test mission", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentAWallet);
        vm.expectRevert("Cannot hire self");
        orchestrator.hireSubAgent(0, 0, 0.3 ether);
    }

    function testOnlyAssignedAgentCanHire() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        orchestrator.registerAgent(agentBWallet, "Agent B", "execution");
        orchestrator.registerAgent(agentCWallet, "Agent C", "sub");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test mission", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentBWallet);
        vm.expectRevert("Only assigned agent can hire");
        orchestrator.hireSubAgent(0, 2, 0.3 ether);
    }

    function testGetAgentMissions() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        orchestrator.registerAgent(agentBWallet, "Agent B", "execution");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Mission 1", "capability");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Mission 2", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentAWallet);
        orchestrator.completeMission(0, keccak256("done1"));
        orchestrator.assignMission(1, 0);
        uint256[] memory missions = orchestrator.getAgentMissions(0);
        assertEq(missions.length, 2);
    }

    function testMissionCreatedEvent() public {
        vm.expectEmit(true, true, true, true);
        emit MultiAgentOrchestrator.MissionCreated(0, creator, 1 ether);
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test", "capability");
    }

    function testSubBudgetCannotExceedBudget() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        orchestrator.registerAgent(agentBWallet, "Agent B", "execution");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentAWallet);
        vm.expectRevert("Sub budget too high");
        orchestrator.hireSubAgent(0, 1, 2 ether);
    }

    function testMultiAgentPayoutSplit() public {
        orchestrator.registerAgent(agentAWallet, "Agent A", "orchestration");
        orchestrator.registerAgent(agentBWallet, "Agent B", "execution");
        vm.prank(creator);
        orchestrator.createMission{value: 1 ether}("Test", "capability");
        orchestrator.assignMission(0, 0);
        vm.prank(agentAWallet);
        orchestrator.hireSubAgent(0, 1, 0.3 ether);
        uint256 balanceA = agentAWallet.balance;
        uint256 balanceB = agentBWallet.balance;
        vm.prank(agentAWallet);
        orchestrator.completeMission(0, keccak256("done"));
        assertEq(agentAWallet.balance, balanceA + 0.7 ether);
        assertEq(agentBWallet.balance, balanceB + 0.3 ether);
    }

    receive() external payable {}
}
