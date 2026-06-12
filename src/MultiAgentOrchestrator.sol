// SPDX-License-Identifier: MIT
pragma solidity ^0.8.30;

contract MultiAgentOrchestrator {
    address public owner;
    uint256 public agentCount;
    uint256 public missionCount;

    enum AgentStatus { Inactive, Active, Busy }
    enum MissionStatus { Open, Assigned, InProgress, Completed, Failed }

    struct Agent {
        uint256 id;
        address wallet;
        string name;
        string capability;
        uint256 reputation;
        uint256 completedMissions;
        AgentStatus status;
        uint256 registeredAt;
    }

    struct Mission {
        uint256 id;
        address creator;
        uint256 assignedAgentId;
        uint256 subAgentId;
        string description;
        string requirement;
        uint256 budget;
        uint256 subBudget;
        MissionStatus status;
        bytes32 deliverable;
        uint256 createdAt;
        uint256 completedAt;
    }

    mapping(uint256 => Agent) public agents;
    mapping(address => uint256) public agentIdByAddress;
    mapping(uint256 => Mission) public missions;
    mapping(uint256 => uint256[]) public agentMissions;

    event AgentRegistered(uint256 indexed agentId, address indexed wallet, string name);
    event MissionCreated(uint256 indexed missionId, address indexed creator, uint256 budget);
    event MissionAssigned(uint256 indexed missionId, uint256 indexed agentId);
    event SubAgentHired(uint256 indexed missionId, uint256 indexed agentId, uint256 indexed subAgentId, uint256 subBudget);
    event MissionCompleted(uint256 indexed missionId, uint256 indexed agentId, bytes32 deliverable);
    event ReputationUpdated(uint256 indexed agentId, uint256 newReputation);

    modifier onlyOwner() {
        require(msg.sender == owner, "Only owner");
        _;
    }

    modifier agentExists(uint256 agentId) {
        require(agentId < agentCount, "Agent does not exist");
        _;
    }

    modifier missionExists(uint256 missionId) {
        require(missionId < missionCount, "Mission does not exist");
        _;
    }

    constructor() {
        owner = msg.sender;
        agentCount = 0;
        missionCount = 0;
    }

    receive() external payable {}

    function registerAgent(
        address wallet,
        string memory name,
        string memory capability
    ) public onlyOwner returns (uint256) {
        require(wallet != address(0), "Invalid wallet");
        require(agentIdByAddress[wallet] == 0, "Agent already registered");

        uint256 agentId = agentCount;
        agents[agentId] = Agent({
            id: agentId,
            wallet: wallet,
            name: name,
            capability: capability,
            reputation: 100,
            completedMissions: 0,
            status: AgentStatus.Active,
            registeredAt: block.timestamp
        });

        agentIdByAddress[wallet] = agentId + 1;
        agentCount++;

        emit AgentRegistered(agentId, wallet, name);
        return agentId;
    }

    function createMission(
        string memory description,
        string memory requirement
    ) public payable returns (uint256) {
        require(msg.value > 0, "Budget required");
        require(bytes(description).length > 0, "Description required");

        uint256 missionId = missionCount;
        missions[missionId] = Mission({
            id: missionId,
            creator: msg.sender,
            assignedAgentId: type(uint256).max,
            subAgentId: type(uint256).max,
            description: description,
            requirement: requirement,
            budget: msg.value,
            subBudget: 0,
            status: MissionStatus.Open,
            deliverable: bytes32(0),
            createdAt: block.timestamp,
            completedAt: 0
        });

        missionCount++;
        emit MissionCreated(missionId, msg.sender, msg.value);
        return missionId;
    }

    function assignMission(
        uint256 missionId,
        uint256 agentId
    ) public onlyOwner missionExists(missionId) agentExists(agentId) {
        Mission storage mission = missions[missionId];
        Agent storage agent = agents[agentId];

        require(mission.status == MissionStatus.Open, "Mission not open");
        require(agent.status == AgentStatus.Active, "Agent not available");

        mission.assignedAgentId = agentId;
        mission.status = MissionStatus.Assigned;
        agent.status = AgentStatus.Busy;
        agentMissions[agentId].push(missionId);

        emit MissionAssigned(missionId, agentId);
    }

    function hireSubAgent(
        uint256 missionId,
        uint256 subAgentId,
        uint256 subBudget
    ) public missionExists(missionId) agentExists(subAgentId) {
        Mission storage mission = missions[missionId];

        require(mission.status == MissionStatus.Assigned, "Mission not assigned");

        uint256 callerAgentId = agentIdByAddress[msg.sender];
        require(callerAgentId > 0, "Caller not an agent");
        require(callerAgentId - 1 == mission.assignedAgentId, "Only assigned agent can hire");
        require(callerAgentId - 1 != subAgentId, "Cannot hire self");
        require(subBudget < mission.budget, "Sub budget too high");

        Agent storage subAgent = agents[subAgentId];
        require(subAgent.status == AgentStatus.Active, "Sub agent not available");

        mission.subAgentId = subAgentId;
        mission.subBudget = subBudget;
        mission.status = MissionStatus.InProgress;
        subAgent.status = AgentStatus.Busy;
        agentMissions[subAgentId].push(missionId);

        emit SubAgentHired(missionId, mission.assignedAgentId, subAgentId, subBudget);
    }

    function completeMission(
        uint256 missionId,
        bytes32 deliverable
    ) public missionExists(missionId) {
        Mission storage mission = missions[missionId];
        require(
            mission.status == MissionStatus.Assigned ||
            mission.status == MissionStatus.InProgress,
            "Mission not in progress"
        );

        uint256 callerAgentId = agentIdByAddress[msg.sender];
        require(callerAgentId > 0, "Caller not an agent");
        require(
            callerAgentId - 1 == mission.assignedAgentId ||
            callerAgentId - 1 == mission.subAgentId,
            "Not authorized"
        );

        mission.deliverable = deliverable;
        mission.status = MissionStatus.Completed;
        mission.completedAt = block.timestamp;

        Agent storage agent = agents[mission.assignedAgentId];
        agent.status = AgentStatus.Active;
        agent.completedMissions++;
        agent.reputation = agent.reputation + 5 > 200 ? 200 : agent.reputation + 5;

        if (mission.subAgentId != type(uint256).max) {
            Agent storage subAgent = agents[mission.subAgentId];
            subAgent.status = AgentStatus.Active;
            subAgent.completedMissions++;
            subAgent.reputation = subAgent.reputation + 3 > 200 ? 200 : subAgent.reputation + 3;

            if (mission.subBudget > 0) {
                payable(subAgent.wallet).transfer(mission.subBudget);
            }
        }

        uint256 agentPayout = mission.budget - mission.subBudget;
        if (agentPayout > 0) {
            payable(agent.wallet).transfer(agentPayout);
        }

        emit MissionCompleted(missionId, mission.assignedAgentId, deliverable);
        emit ReputationUpdated(mission.assignedAgentId, agent.reputation);
    }

    function getAgent(uint256 agentId) public view agentExists(agentId)
        returns (uint256, address, string memory, string memory, uint256, uint256, AgentStatus)
    {
        Agent memory a = agents[agentId];
        return (a.id, a.wallet, a.name, a.capability, a.reputation, a.completedMissions, a.status);
    }

    function getMission(uint256 missionId) public view missionExists(missionId)
        returns (uint256, address, string memory, uint256, uint256, MissionStatus, bytes32)
    {
        Mission memory m = missions[missionId];
        return (m.id, m.creator, m.description, m.budget, m.subBudget, m.status, m.deliverable);
    }

    function getAgentMissions(uint256 agentId) public view agentExists(agentId)
        returns (uint256[] memory)
    {
        return agentMissions[agentId];
    }

    function getContractBalance() public view returns (uint256) {
        return address(this).balance;
    }
}
