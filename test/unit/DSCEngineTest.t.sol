// SPDX-License-Identifier: MIT

pragma solidity ^0.8.18;

import {Test, console} from "forge-std/Test.sol";
import {DeployDSC} from "../../script/DeployDSC.s.sol";
import {DecentralizedStableCoin} from "../../src/DecentralizedStableCoin.sol";
import {DSCEngine} from "../../src/DSCEngine.sol";
import {HelperConfig} from "../../script/HelperConfig.s.sol";
import {ERC20Mock} from "../mocks/ERC20Mock.sol";
import {MockV3Aggregator} from "../mocks/MockV3Aggregator.sol";

contract DSCEngineTest is Test {
    DeployDSC deployer;
    DecentralizedStableCoin dsc;
    DSCEngine dsce;
    HelperConfig config;
    address ethUsdPriceFeed;
    address btcUsdPriceFeed;
    address weth;
    address wbtc;

    address public USER = makeAddr("user");
    address public LIQUIDATOR = makeAddr("liquidator");

    uint256 public constant AMOUNT_COLLATERAL = 10 ether;
    uint256 public constant STARTING_ERC20_BALANCE = 10 ether;
    uint256 public constant AMOUNT_DSC_TO_MINT = 100e18; // $100 DSC


    function setUp() public {
        deployer = new DeployDSC();
        (dsc, dsce, config) = deployer.run();
        (ethUsdPriceFeed, btcUsdPriceFeed, weth, wbtc,) = config.activeNetworkConfig();

        ERC20Mock(weth).mint(USER, STARTING_ERC20_BALANCE);
        ERC20Mock(wbtc).mint(USER, STARTING_ERC20_BALANCE);
        ERC20Mock(weth).mint(LIQUIDATOR, 100 ether); // big balance for liquidation tests

    }

    //////////////////////////
    // Constructor Tests /////
    //////////////////////////
    address[] public tokenAddresses;
    address[] public priceFeedAddresses;

    function testRevertsIfTokenLengthDoesntMatchPriceFeeds() public {
        tokenAddresses.push(weth);
        priceFeedAddresses.push(ethUsdPriceFeed);
        priceFeedAddresses.push(btcUsdPriceFeed);

        vm.expectRevert(DSCEngine.DSCEngine__TokenAddressAndPriceFeedAddressMustBeSameLength.selector);
        new DSCEngine(tokenAddresses, priceFeedAddresses, address(dsc));
    }

    function testConstructorSetsCollateralTokens() public {
        address[] memory collateralTokens = dsce.getCollateralTokens();
        assertEq(collateralTokens[0], weth);
        assertEq(collateralTokens[1], wbtc);
    }

    function testConstructorSetsPriceFeedCorrectly() public {
        address feed = dsce.getCollateralTokenPriceFeed(weth);
        assertEq(feed, ethUsdPriceFeed);
    }

    function testConstructorSetsDscAddress() public {
        address dscAddress = dsce.getDsc();
        assertEq(dscAddress, address(dsc));
    }

    ////////////////////
    // Price Tests /////
    ////////////////////

    function testGetUsdValue() public {
        uint256 ethAmount = 15e18;
        // 15e18 * 2000/ETH = 30,000e18
        uint256 expectedUsd = 30000e18;
        uint256 actualUsd = dsce.getUsdValue(weth, ethAmount);
        assertEq(expectedUsd, actualUsd);
    }

    function testGetTokenAmountFromUsd() public {
        uint256 usdAmount = 100 ether;
        // $2000 / ETH, $100
        uint256 expectedWeth = 0.05 ether;
        uint256 actualWeth = dsce.getTokenAmountFromUsd(weth, usdAmount);
        assertEq(expectedWeth, actualWeth);
    }

    function testGetUsdValueForBtc() public {
        uint256 btcAmount = 1e18;
        // 1 BTC * $1000/BTC = $1000
        uint256 expectedUsd = 1000e18;
        uint256 actualUsd = dsce.getUsdValue(wbtc, btcAmount);
        assertEq(expectedUsd, actualUsd);
    }

    ////////////////////////////////
    // depositCollateral Tests /////
    ////////////////////////////////

    function testRevertsIfCollateralZero() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);

        vm.expectRevert(DSCEngine.DSCEngine__NeedMoreThanZero.selector);
        dsce.depositCollateral(weth, 0);
        vm.stopPrank();
    }

    function testRevertsWithUnapprovedCollateral() public {
        ERC20Mock ranToken = new ERC20Mock("RAN", "RAN", USER, AMOUNT_COLLATERAL);
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NotAllowedToken.selector);
        dsce.depositCollateral(address(ranToken), AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    modifier depositedCollateral() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
        _;
    }

    modifier depositedCollateralAndMintedDsc() {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateralAndMintDsc(weth, AMOUNT_COLLATERAL, AMOUNT_DSC_TO_MINT);
        vm.stopPrank();
        _;
    }

    function testCanDepositCollateralAndGetAccountInfo() public depositedCollateral {
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = dsce.getAccountInformation(USER);

        uint256 expectedTotalDscMinted = 0;
        // 10 ETH * $2000/ETH = $20,000
        uint256 expectedDepositAmount = dsce.getTokenAmountFromUsd(weth, collateralValueInUsd);
        assertEq(totalDscMinted, expectedTotalDscMinted);
        assertEq(AMOUNT_COLLATERAL, expectedDepositAmount);
    }

    function testDepositCollateralEmitsEvent() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        vm.expectEmit(true, true, true, false);
        emit DSCEngine.CollateralDeposited(USER, weth, AMOUNT_COLLATERAL);
        dsce.depositCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    function testCollateralBalanceUpdatesAfterDeposit() public depositedCollateral {
        uint256 balance = dsce.getCollateralBalanceOfUser(USER, weth);
        assertEq(balance, AMOUNT_COLLATERAL);
    }

    function testCanDepositBothCollateralTypes() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        ERC20Mock(wbtc).approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateral(weth, AMOUNT_COLLATERAL);
        dsce.depositCollateral(wbtc, AMOUNT_COLLATERAL);
        vm.stopPrank();

        uint256 wethBalance = dsce.getCollateralBalanceOfUser(USER, weth);
        uint256 wbtcBalance = dsce.getCollateralBalanceOfUser(USER, wbtc);
        assertEq(wethBalance, AMOUNT_COLLATERAL);
        assertEq(wbtcBalance, AMOUNT_COLLATERAL);
    }

    ////////////////////
    // Mint Tests //////
    ////////////////////

    function testRevertsIfMintAmountIsZero() public depositedCollateral {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedMoreThanZero.selector);
        dsce.mintDsc(0);
        vm.stopPrank();
    }

    function testCanMintDsc() public depositedCollateral {
        vm.startPrank(USER);
        dsce.mintDsc(AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        uint256 userDscBalance = dsc.balanceOf(USER);
        assertEq(userDscBalance, AMOUNT_DSC_TO_MINT);
    }

    function testMintDscUpdatesAccountInfo() public depositedCollateral {
        vm.startPrank(USER);
        dsce.mintDsc(AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(USER);
        assertEq(totalDscMinted, AMOUNT_DSC_TO_MINT);
    }

    function testRevertsIfMintBreaksHealthFactor() public depositedCollateral {
        // 10 ETH * $2000 = $20,000 collateral
        // At 200% collateralization, max mintable = $10,000
        // Trying to mint $10,001 should revert
        uint256 tooMuchDsc = 10001e18;
        vm.startPrank(USER);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__BreaksHealthFactor.selector, 999900009999000099));
        dsce.mintDsc(tooMuchDsc);
        vm.stopPrank();
    }

    /////////////////////////////////////
    // depositAndMint Tests //////////////
    /////////////////////////////////////

    function testCanDepositCollateralAndMintDscInOneCall() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateralAndMintDsc(weth, AMOUNT_COLLATERAL, AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        uint256 userDscBalance = dsc.balanceOf(USER);
        uint256 wethBalance = dsce.getCollateralBalanceOfUser(USER, weth);
        assertEq(userDscBalance, AMOUNT_DSC_TO_MINT);
        assertEq(wethBalance, AMOUNT_COLLATERAL);
    }

    ///////////////////////
    // burnDsc Tests //////
    ///////////////////////

    function testRevertsIfBurnAmountIsZero() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedMoreThanZero.selector);
        dsce.burnDsc(0);
        vm.stopPrank();
    }

    function testCanBurnDsc() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        dsc.approve(address(dsce), AMOUNT_DSC_TO_MINT);
        dsce.burnDsc(AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        uint256 userDscBalance = dsc.balanceOf(USER);
        assertEq(userDscBalance, 0);
    }

    function testBurnDscReducesMintedAmount() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        dsc.approve(address(dsce), AMOUNT_DSC_TO_MINT);
        dsce.burnDsc(AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        (uint256 totalDscMinted,) = dsce.getAccountInformation(USER);
        assertEq(totalDscMinted, 0);
    }

    /////////////////////////////////////
    // redeemCollateral Tests ///////////
    /////////////////////////////////////

    function testRevertsIfRedeemAmountIsZero() public depositedCollateral {
        vm.startPrank(USER);
        vm.expectRevert(DSCEngine.DSCEngine__NeedMoreThanZero.selector);
        dsce.redeemCollateral(weth, 0);
        vm.stopPrank();
    }

    function testCanRedeemCollateral() public depositedCollateral {
        vm.startPrank(USER);
        dsce.redeemCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();

        uint256 userWethBalance = ERC20Mock(weth).balanceOf(USER);
        assertEq(userWethBalance, STARTING_ERC20_BALANCE);
    }

    function testRedeemCollateralEmitsEvent() public depositedCollateral {
        vm.startPrank(USER);
        vm.expectEmit(true, true, true, false);
        emit DSCEngine.CollateralRedeemed(USER, USER, weth, AMOUNT_COLLATERAL);
        dsce.redeemCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    function testRevertsRedeemIfHealthFactorBreaks() public depositedCollateralAndMintedDsc {
        // User has 10 ETH ($20k) and minted $100 DSC
        // Redeeming all collateral should break health factor
        vm.startPrank(USER);
        vm.expectRevert(abi.encodeWithSelector(DSCEngine.DSCEngine__BreaksHealthFactor.selector, 0));
        dsce.redeemCollateral(weth, AMOUNT_COLLATERAL);
        vm.stopPrank();
    }

    ///////////////////////////////////////////////
    // redeemCollateralForDsc Tests ///////////////
    ///////////////////////////////////////////////

    function testCanRedeemCollateralForDsc() public depositedCollateralAndMintedDsc {
        vm.startPrank(USER);
        dsc.approve(address(dsce), AMOUNT_DSC_TO_MINT);
        dsce.redeemCollateralForDsc(weth, AMOUNT_COLLATERAL, AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        uint256 userDscBalance = dsc.balanceOf(USER);
        uint256 userWethBalance = ERC20Mock(weth).balanceOf(USER);
        assertEq(userDscBalance, 0);
        assertEq(userWethBalance, STARTING_ERC20_BALANCE);
    }

    ///////////////////////////
    // Health Factor Tests ////
    ///////////////////////////

    function testHealthFactorIsCorrect() public depositedCollateralAndMintedDsc {
        // 10 ETH * $2000 = $20,000 collateral
        // $100 DSC minted
        // collateralAdjusted = 20000 * 50 / 100 = 10000
        // healthFactor = 10000e18 / 100e18 = 100e18
        uint256 expectedHealthFactor = 100e18;
        uint256 actualHealthFactor = dsce.getHealthFactor(USER);
        assertEq(actualHealthFactor, expectedHealthFactor);
    }

    function testHealthFactorCanGoBelowOne() public depositedCollateralAndMintedDsc {
        // Crash ETH price so health factor drops below 1
        int256 crashedPrice = 18e8; // $18/ETH (way down from $2000)
        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(crashedPrice);

        // 10 ETH * $18 = $180 collateral
        // collateralAdjusted = 180 * 50 / 100 = 90
        // healthFactor = 90e18 / 100e18 = 0.9e18 < 1e18
        uint256 healthFactor = dsce.getHealthFactor(USER);
        assert(healthFactor < 1e18);
    }

    function testGetPrecision() public {
        uint256 precision = dsce.getPrecision();
        assertEq(precision, 1e18);
    }

    function testGetLiquidationThreshold() public {
        uint256 threshold = dsce.getLiquidationThreshold();
        assertEq(threshold, 50);
    }

    function testGetLiquidationBonus() public {
        uint256 bonus = dsce.getLiquidationBonus();
        assertEq(bonus, 10);
    }

    function testGetMinHealthFactor() public {
        uint256 minHF = dsce.getMinHealthFactor();
        assertEq(minHF, 1e18);
    }

    function testCalculateHealthFactor() public {
        // 0 DSC minted -> max uint256
        uint256 hf = dsce.calculateHealthFactor(0, 1000e18);
        assertEq(hf, type(uint256).max);

        // Normal case: $20,000 collateral, $100 DSC
        uint256 hf2 = dsce.calculateHealthFactor(100e18, 20000e18);
        assertEq(hf2, 100e18);
    }

    ///////////////////////////
    // Liquidation Tests //////
    ///////////////////////////

    function testRevertsIfHealthFactorOkForLiquidation() public depositedCollateralAndMintedDsc {
        // Health factor is fine, liquidation should revert
        vm.startPrank(LIQUIDATOR);
        vm.expectRevert(DSCEngine.DSCEngine__HealthFactorOk.selector);
        dsce.liquidate(weth, USER, AMOUNT_DSC_TO_MINT);
        vm.stopPrank();
    }

    function testCanLiquidateUserWithBadHealthFactor() public depositedCollateralAndMintedDsc {
        // Crash ETH price so user becomes liquidatable
        int256 crashedPrice = 18e8; // $18/ETH
        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(crashedPrice);

        // Set up liquidator with DSC
        ERC20Mock(weth).approve(address(dsce), 100 ether);
        vm.startPrank(LIQUIDATOR);
        ERC20Mock(weth).approve(address(dsce), 100 ether);
        dsce.depositCollateralAndMintDsc(weth, 100 ether, AMOUNT_DSC_TO_MINT);

        // Liquidate the user
        dsc.approve(address(dsce), AMOUNT_DSC_TO_MINT);
        dsce.liquidate(weth, USER, AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        // After liquidation user's DSC debt should be cleared
        (uint256 totalDscMinted,) = dsce.getAccountInformation(USER);
        assertEq(totalDscMinted, 0);
    }

    function testLiquidatorReceivesBonusCollateral() public depositedCollateralAndMintedDsc {
        // Crash ETH price
        int256 crashedPrice = 18e8;
        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(crashedPrice);

        vm.startPrank(LIQUIDATOR);
        ERC20Mock(weth).approve(address(dsce), 100 ether);
        dsce.depositCollateralAndMintDsc(weth, 100 ether, AMOUNT_DSC_TO_MINT);
        dsc.approve(address(dsce), AMOUNT_DSC_TO_MINT);

        // Check WETH balance in wallet AFTER depositing (it's 0 now)
        // Liquidation sends collateral directly to liquidator's wallet
        uint256 liquidatorWethBalanceBefore = ERC20Mock(weth).balanceOf(LIQUIDATOR);

        dsce.liquidate(weth, USER, AMOUNT_DSC_TO_MINT);
        vm.stopPrank();

        uint256 liquidatorWethBalanceAfter = ERC20Mock(weth).balanceOf(LIQUIDATOR);
        assert(liquidatorWethBalanceAfter > liquidatorWethBalanceBefore);
    }

    function testLiquidationRevertsIfAmountIsZero() public depositedCollateralAndMintedDsc {
        int256 crashedPrice = 18e8;
        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(crashedPrice);

        vm.startPrank(LIQUIDATOR);
        vm.expectRevert(DSCEngine.DSCEngine__NeedMoreThanZero.selector);
        dsce.liquidate(weth, USER, 0);
        vm.stopPrank();
    }

    ///////////////////////////////////
    // Getter / View Function Tests ///
    ///////////////////////////////////

    function testGetAdditionalFeedPrecision() public {
        assertEq(dsce.getAdditionalFeedPrecision(), 1e10);
    }

    function testGetLiquidationPrecision() public {
        assertEq(dsce.getLiquidationPrecision(), 100);
    }

    function testGetCollateralTokens() public {
        address[] memory tokens = dsce.getCollateralTokens();
        assertEq(tokens[0], weth);
        assertEq(tokens[1], wbtc);
    }

    function testGetCollateralTokenPriceFeed() public {
        assertEq(dsce.getCollateralTokenPriceFeed(weth), ethUsdPriceFeed);
        assertEq(dsce.getCollateralTokenPriceFeed(wbtc), btcUsdPriceFeed);
    }

    function testGetDscAddress() public {
        assertEq(dsce.getDsc(), address(dsc));
    }

    function testGetCollateralBalanceOfUser() public depositedCollateral {
    uint256 balance = dsce.getCollateralBalanceOfUser(USER, weth);
    assertEq(balance, AMOUNT_COLLATERAL);
    }

    function testGetAccountInformation() public depositedCollateralAndMintedDsc {
        (uint256 totalDscMinted, uint256 collateralValueInUsd) = dsce.getAccountInformation(USER);
        assertEq(totalDscMinted, AMOUNT_DSC_TO_MINT);
        // 10 ETH * $2000 = $20,000
        assertEq(collateralValueInUsd, 20000e18);
    }

    function testGetHealthFactorForUserWithNoDebt() public depositedCollateral {
    // No DSC minted -> health factor should be max uint256
    uint256 hf = dsce.getHealthFactor(USER);
    assertEq(hf, type(uint256).max);
    }

    ///////////////////////////////////
    // Multi-Collateral Tests /////////
    ///////////////////////////////////

    function testAccountCollateralValueIncludesBothTokens() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        ERC20Mock(wbtc).approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateral(weth, AMOUNT_COLLATERAL);
        dsce.depositCollateral(wbtc, AMOUNT_COLLATERAL);
        vm.stopPrank();

        // 10 ETH * $2000 + 10 WBTC * $1000 = $30,000
        uint256 totalValue = dsce.getAccountCollateralValue(USER);
        assertEq(totalValue, 30000e18);
    }

    ///////////////////////////////////
    // Edge Case Tests ////////////////
    ///////////////////////////////////

    function testCanMintUpToMaxAllowed() public depositedCollateral {
        // 10 ETH * $2000 = $20,000 collateral
        // Max mintable at 200% = $10,000
        uint256 maxMintable = 10000e18;
        vm.prank(USER);
        dsce.mintDsc(maxMintable);
        assertEq(dsc.balanceOf(USER), maxMintable);
    }

    function testHealthFactorIsExactlyOneAtLimit() public depositedCollateral {
        // Minting exactly at the limit should give healthFactor == 1e18
        uint256 maxMintable = 10000e18;
        vm.prank(USER);
        dsce.mintDsc(maxMintable);
        uint256 hf = dsce.getHealthFactor(USER);
        assertEq(hf, 1e18);
    }

    function testCanDepositCollateralMultipleTimes() public {
        vm.startPrank(USER);
        ERC20Mock(weth).approve(address(dsce), AMOUNT_COLLATERAL);
        dsce.depositCollateral(weth, 5 ether);
        dsce.depositCollateral(weth, 5 ether);
        vm.stopPrank();

        assertEq(dsce.getCollateralBalanceOfUser(USER, weth), AMOUNT_COLLATERAL);
    }

    function testBurnPartialDscImprovesHealthFactor() public depositedCollateralAndMintedDsc {
        // Crash ETH price so health factor drops
        int256 crashedPrice = 22e8; // $22/ETH
        MockV3Aggregator(ethUsdPriceFeed).updateAnswer(crashedPrice);

        uint256 hfBefore = dsce.getHealthFactor(USER);

        // Burn half the DSC
        vm.startPrank(USER);
        dsc.approve(address(dsce), AMOUNT_DSC_TO_MINT / 2);
        dsce.burnDsc(AMOUNT_DSC_TO_MINT / 2);
        vm.stopPrank();

        uint256 hfAfter = dsce.getHealthFactor(USER);
        assert(hfAfter > hfBefore);
    }

    function testRedeemCollateralUpdatesBalanceCorrectly() public depositedCollateral {
        uint256 redeemAmount = 3 ether;
        vm.prank(USER);
        dsce.redeemCollateral(weth, redeemAmount);

        uint256 remaining = dsce.getCollateralBalanceOfUser(USER, weth);
        assertEq(remaining, AMOUNT_COLLATERAL - redeemAmount);
    }
}

