CapVault (CAPV) — Project showcase, idea, goal and mechanics


1. Idea, Goal, and Purpose of the Coin

• Core Idea: CapVault (CAPV) was designed to combine two properties rarely found together in decentralized finance — Bitcoin-like strict scarcity (an immutable hard cap of 1,000,000 CAPV, divisible to 18 decimals) and 100% real US Dollar (USDC) treasury backing with autonomous yield generation.
• Project Goal: To build a completely transparent, non-custodial, and unstoppable on-chain treasury protocol where no central administrator can inflate supply, freeze user funds, or drain the vault, while every token is protected by a mathematically guaranteed redemption floor.
• Purpose & Utility of CAPV:
	1. Backed Long-Term Digital Savings: Each CAPV token represents a direct proportional claim on an underlying USDC treasury that continuously generates market yield via the Aave V3 lending protocol.
	2. Instant "A-Vista" Liquidity (redeem()): Unlike locked staking pools, holders can burn their CAPV at any second via redeem() to withdraw their proportional share of USDC (minus a 1% exit fee retained inside the vault to reward remaining long-term holders).
	3. Pure USDC Cash Flow in Phase 2: Once the hard cap of 1,000,000 CAPV is reached, primary minting permanently closes, and all subsequent active epoch yields are distributed directly in pure USDC via claimUsdcDividend().

2. Technical Achievements & Verification

• Autonomous Aave V3 Yield Adapter: All incoming USDC deposits are immediately supplied to the Aave V3 pool (aBasUSDC), generating passive yield autonomously without requiring manual intervention or founder capital.
• Liquidity-Gated "Thermostat": Before distributing yield, the protocol verifies that the excess reserve (getLiquidBuffer()) exceeds the 2% safety threshold above principal and unclaimed dividends. During low-yield or recessionary regimes (FED rate cuts, VIX spikes, yield-curve inversions), yield distribution automatically pauses (0%) to preserve 100% of user principal.
• Stochastic Epochs & Unstoppable Fallback: Time operates in 30-day epochs protected by a Commit-Reveal scheme against front-running. If the owner ever loses access to their key or delays beyond a 7-day grace period, any network participant can trigger fallbackRollEpoch() so the protocol continues running indefinitely.
• Strict Treasury Isolation & Fair Allocation: The creator receives a transparent 1,000 CAPV (0.1%) genesis allocation while 99.9% is open to the community. rescueERC20() strictly blocks anyone—including the contract owner—from withdrawing USDC or aUSDC vault reserves.
• Audit-Grade Test Suite (37/37 Tests + 128,000 Invariant Calls): Verified across 13 comprehensive Foundry test suites—including 128,000 randomized stateful invariant calls, a 10-million user-space scalability benchmark, and a 36-month compounding simulation—achieving 100.00% Statement Coverage.
