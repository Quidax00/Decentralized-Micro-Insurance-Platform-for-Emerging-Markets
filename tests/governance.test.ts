import { describe, expect, it, beforeEach } from "vitest";
import { Cl } from "@stacks/transactions";

const accounts = simnet.getAccounts();
const deployer = accounts.get("deployer")!;
const alice = accounts.get("wallet_1")!;
const bob = accounts.get("wallet_2")!;
const charlie = accounts.get("wallet_3")!;

describe("Governance Contract", () => {
  beforeEach(() => {
    // Setup code for each test
  });

  describe("Committee Management", () => {
    it("should initialize committee successfully", () => {
      const { result } = simnet.callPublicFn(
        "governance",
        "initialize-committee",
        [Cl.uint(1), Cl.uint(3)],
        deployer
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it("should add committee member", () => {
      // First initialize committee
      simnet.callPublicFn(
        "governance",
        "initialize-committee",
        [Cl.uint(1), Cl.uint(3)],
        deployer
      );

      const { result } = simnet.callPublicFn(
        "governance",
        "add-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(alice), Cl.uint(100)],
        deployer
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it("should fail to initialize committee with invalid threshold", () => {
      const { result } = simnet.callPublicFn(
        "governance",
        "initialize-committee",
        [Cl.uint(1), Cl.uint(0)],
        deployer
      );

      expect(result).toBeErr(Cl.uint(307)); // ERR_INVALID_THRESHOLD
    });
  });

  describe("Proposal Management", () => {
    beforeEach(() => {
      // Initialize committee for proposal tests
      simnet.callPublicFn(
        "governance",
        "initialize-committee",
        [Cl.uint(1), Cl.uint(2)],
        deployer
      );

      // Add committee members
      simnet.callPublicFn(
        "governance",
        "add-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(alice), Cl.uint(100)],
        deployer
      );

      simnet.callPublicFn(
        "governance",
        "add-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(bob), Cl.uint(100)],
        deployer
      );
    });

    it("should create a new proposal successfully", () => {
      const { result } = simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("Test Proposal"),
          Cl.stringAscii("A test proposal for governance"),
          Cl.uint(0), // PROPOSAL_TYPE_PARAMETER_CHANGE
          Cl.some(Cl.uint(1)),
        ],
        alice
      );

      expect(result).toBeOk(Cl.uint(1));
    });

    it("should get proposal information correctly", () => {
      // Create a proposal first
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("Test Proposal"),
          Cl.stringAscii("A test proposal for governance"),
          Cl.uint(0),
          Cl.some(Cl.uint(1)),
        ],
        alice
      );

      const result = simnet.callReadOnlyFn(
        "governance",
        "get-proposal-info",
        [Cl.uint(1)],
        deployer
      );

      expect(result.result).toBeDefined();
    });

    it("should return none for non-existent proposal", () => {
      const result = simnet.callReadOnlyFn(
        "governance",
        "get-proposal-info",
        [Cl.uint(999)],
        deployer
      );

      expect(result.result).toBeNone();
    });

    it("should increment proposal counter", () => {
      // Create first proposal
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("First Proposal"),
          Cl.stringAscii("First test proposal"),
          Cl.uint(0),
          Cl.some(Cl.uint(1)),
        ],
        alice
      );

      const firstCount = simnet.callReadOnlyFn(
        "governance",
        "get-proposal-count",
        [],
        deployer
      );

      // Create second proposal
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("Second Proposal"),
          Cl.stringAscii("Second test proposal"),
          Cl.uint(1),
          Cl.some(Cl.uint(1)),
        ],
        alice
      );

      const secondCount = simnet.callReadOnlyFn(
        "governance",
        "get-proposal-count",
        [],
        deployer
      );

      expect(firstCount.result).toStrictEqual(Cl.uint(1));
      expect(secondCount.result).toStrictEqual(Cl.uint(2));
    });
  });

  describe("Proposal Voting", () => {
    beforeEach(() => {
      // Initialize committee
      simnet.callPublicFn(
        "governance",
        "initialize-committee",
        [Cl.uint(1), Cl.uint(2)],
        deployer
      );

      // Add committee members
      simnet.callPublicFn(
        "governance",
        "add-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(alice), Cl.uint(100)],
        deployer
      );

      simnet.callPublicFn(
        "governance",
        "add-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(bob), Cl.uint(100)],
        deployer
      );

      // Create a proposal
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("Voting Test Proposal"),
          Cl.stringAscii("A proposal for testing voting"),
          Cl.uint(0),
          Cl.some(Cl.uint(1)),
        ],
        alice
      );
    });

    it("should allow committee members to vote", () => {
      const { result } = simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(true), Cl.uint(1)],
        alice
      );

      expect(result).toBeOk(Cl.bool(true));
    });

    it("should prevent non-committee members from voting", () => {
      const { result } = simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(true), Cl.uint(1)],
        charlie
      );

      expect(result).toBeErr(Cl.uint(306)); // ERR_NOT_COMMITTEE_MEMBER
    });

    it("should prevent duplicate voting", () => {
      // First vote
      simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(true), Cl.uint(1)],
        alice
      );

      // Attempt to vote again
      const { result } = simnet.callPublicFn(
        "governance",
        "vote-on-proposal",
        [Cl.uint(1), Cl.bool(false), Cl.uint(1)],
        alice
      );

      expect(result).toBeErr(Cl.uint(305)); // ERR_ALREADY_VOTED
    });
  });

  describe("Read-only Functions", () => {
    beforeEach(() => {
      // Initialize committee and add members
      simnet.callPublicFn(
        "governance",
        "initialize-committee",
        [Cl.uint(1), Cl.uint(2)],
        deployer
      );

      simnet.callPublicFn(
        "governance",
        "add-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(alice), Cl.uint(100)],
        deployer
      );
    });

    it("should check committee membership correctly", () => {
      const memberResult = simnet.callReadOnlyFn(
        "governance",
        "is-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(alice)],
        deployer
      );

      const nonMemberResult = simnet.callReadOnlyFn(
        "governance",
        "is-committee-member",
        [Cl.uint(1), Cl.standardPrincipal(charlie)],
        deployer
      );

      expect(memberResult.result).toStrictEqual(Cl.bool(true));
      expect(nonMemberResult.result).toStrictEqual(Cl.bool(false));
    });

    it("should return correct voting period", () => {
      const result = simnet.callReadOnlyFn(
        "governance",
        "get-voting-period",
        [],
        deployer
      );

      expect(result.result).toStrictEqual(Cl.uint(1440));
    });

    it("should return correct proposal count", () => {
      const initialCount = simnet.callReadOnlyFn(
        "governance",
        "get-proposal-count",
        [],
        deployer
      );

      expect(initialCount.result).toStrictEqual(Cl.uint(0));

      // Create a proposal
      simnet.callPublicFn(
        "governance",
        "create-proposal",
        [
          Cl.stringAscii("Test"),
          Cl.stringAscii("Test proposal"),
          Cl.uint(0),
          Cl.some(Cl.uint(1)),
        ],
        alice
      );

      const afterCount = simnet.callReadOnlyFn(
        "governance",
        "get-proposal-count",
        [],
        deployer
      );

      expect(afterCount.result).toStrictEqual(Cl.uint(1));
    });
  });
});
