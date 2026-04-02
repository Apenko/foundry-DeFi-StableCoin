// SPDX-License-Identifier: MIT

pragma solidity ^0.8.18;

import {Test} from "forge-std/Test.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";

contract DecentralizedStableCoinTest is Test {
    DecentralizedStableCoin dsc;

    address public OWNER = makeAddr("owner");
    address public USER = makeAddr("user");
    uint256 public constant MINT_AMOUNT = 100e18;

    function setUp() public {
        vm.prank(OWNER);
        dsc = new DecentralizedStableCoin();
    }

    ///////////////////////////
    // Constructor Tests //////
    ///////////////////////////

    function testTokenNameIsCorrect() public {
        assertEq(dsc.name(), "DecentralizedStableCoin");
    }

    function testTokenSymbolIsCorrect() public {
        assertEq(dsc.symbol(), "DSC");
    }

    function testOwnerIsSetCorrectly() public {
        assertEq(dsc.owner(), OWNER);
    }

    //////////////////////
    // Mint Tests ////////
    //////////////////////

    function testOwnerCanMint() public {
        vm.prank(OWNER);
        dsc.mint(USER, MINT_AMOUNT);
        assertEq(dsc.balanceOf(USER), MINT_AMOUNT);
    }

    function testMintReturnsTrueOnSuccess() public {
        vm.prank(OWNER);
        bool success = dsc.mint(USER, MINT_AMOUNT);
        assertTrue(success);
    }

    function testMintRevertsIfNotOwner() public {
        vm.prank(USER);
        vm.expectRevert();
        dsc.mint(USER, MINT_AMOUNT);
    }

    function testMintRevertsIfToZeroAddress() public {
        vm.prank(OWNER);
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__NotZeroAddress.selector);
        dsc.mint(address(0), MINT_AMOUNT);
    }

    function testMintRevertsIfAmountIsZero() public {
        vm.prank(OWNER);
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__MustBeMoreThanZero.selector);
        dsc.mint(USER, 0);
    }

    function testMintIncreasesTotalSupply() public {
        vm.prank(OWNER);
        dsc.mint(USER, MINT_AMOUNT);
        assertEq(dsc.totalSupply(), MINT_AMOUNT);
    }

    function testCanMintToMultipleUsers() public {
        address USER2 = makeAddr("user2");
        vm.startPrank(OWNER);
        dsc.mint(USER, MINT_AMOUNT);
        dsc.mint(USER2, MINT_AMOUNT);
        vm.stopPrank();

        assertEq(dsc.balanceOf(USER), MINT_AMOUNT);
        assertEq(dsc.balanceOf(USER2), MINT_AMOUNT);
        assertEq(dsc.totalSupply(), MINT_AMOUNT * 2);
    }

    //////////////////////
    // Burn Tests ////////
    //////////////////////

    function testOwnerCanBurn() public {
        // Owner mints to themselves, then burns
        vm.startPrank(OWNER);
        dsc.mint(OWNER, MINT_AMOUNT);
        dsc.burn(MINT_AMOUNT);
        vm.stopPrank();

        assertEq(dsc.balanceOf(OWNER), 0);
    }

    function testBurnReducesTotalSupply() public {
        vm.startPrank(OWNER);
        dsc.mint(OWNER, MINT_AMOUNT);
        dsc.burn(MINT_AMOUNT);
        vm.stopPrank();

        assertEq(dsc.totalSupply(), 0);
    }

    function testBurnRevertsIfNotOwner() public {
        vm.prank(OWNER);
        dsc.mint(USER, MINT_AMOUNT);

        vm.prank(USER);
        vm.expectRevert();
        dsc.burn(MINT_AMOUNT);
    }

    function testBurnRevertsIfAmountIsZero() public {
        vm.startPrank(OWNER);
        dsc.mint(OWNER, MINT_AMOUNT);
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__MustBeMoreThanZero.selector);
        dsc.burn(0);
        vm.stopPrank();
    }

    function testBurnRevertsIfAmountExceedsBalance() public {
        vm.startPrank(OWNER);
        dsc.mint(OWNER, MINT_AMOUNT);
        vm.expectRevert(DecentralizedStableCoin.DecentralizedStableCoin__BurnAmountExceedsBalance.selector);
        dsc.burn(MINT_AMOUNT + 1);
        vm.stopPrank();
    }

    function testCanBurnPartialBalance() public {
        uint256 burnAmount = 40e18;
        vm.startPrank(OWNER);
        dsc.mint(OWNER, MINT_AMOUNT);
        dsc.burn(burnAmount);
        vm.stopPrank();

        assertEq(dsc.balanceOf(OWNER), MINT_AMOUNT - burnAmount);
    }

    ////////////////////////////////
    // ERC20 Behaviour Tests ///////
    ////////////////////////////////

    function testTransferWorks() public {
        vm.prank(OWNER);
        dsc.mint(USER, MINT_AMOUNT);

        vm.prank(USER);
        dsc.transfer(OWNER, MINT_AMOUNT);

        assertEq(dsc.balanceOf(USER), 0);
        assertEq(dsc.balanceOf(OWNER), MINT_AMOUNT);
    }

    function testApproveAndTransferFrom() public {
        address SPENDER = makeAddr("spender");

        vm.prank(OWNER);
        dsc.mint(USER, MINT_AMOUNT);

        vm.prank(USER);
        dsc.approve(SPENDER, MINT_AMOUNT);

        vm.prank(SPENDER);
        dsc.transferFrom(USER, SPENDER, MINT_AMOUNT);

        assertEq(dsc.balanceOf(SPENDER), MINT_AMOUNT);
        assertEq(dsc.balanceOf(USER), 0);
    }

    function testAllowanceIsSetCorrectly() public {
        vm.prank(USER);
        dsc.approve(OWNER, MINT_AMOUNT);
        assertEq(dsc.allowance(USER, OWNER), MINT_AMOUNT);
    }
}