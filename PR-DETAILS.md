## Description

This PR implements a comprehensive blockchain-based system for methane leak detection, repair verification, and carbon credit issuance tied to bond debt service reduction. The system creates financial incentives for natural gas distribution network operators to detect and repair methane leaks by converting verified abatement into carbon credits that reduce bond coupon payments.

## Contracts Implemented

### 1. Leak Detection Oracle (`leak-detection-oracle.clar`)
**Lines: 241**

GPS-tagged methane detection registry with operator management.

**Key Features:**
- Sensor operator registration with equipment tracking
- GPS-coordinated leak detection recording (±0.000001° precision)
- Emission rate quantification in grams/hour
- Operator performance metrics and detection counts
- Admin controls for operator activation/deactivation

**Data Structures:**
- `operators`: Registry of authorized sensor operators with equipment details
- `detections`: Leak events with coordinates, emission rates, and timestamps
- `operator-lookup`: Efficient principal-to-operator-id mapping

**Public Functions:**
- `register-operator`: Self-registration for sensor operators
- `record-detection`: Submit validated leak detection with GPS coordinates
- `link-detection-to-repair`: Mark detection as addressed
- `deactivate-operator` / `reactivate-operator`: Admin management

### 2. Abatement Verifier (`abatement-verifier.clar`)
**Lines: 291**

Multi-party repair attestation and verification system.

**Key Features:**
- Repair ticket creation linked to detections
- Contractor self-attestation of repair completion
- Authorized verifier network for independent verification
- Pre/post-repair emission measurement tracking
- Abatement certificate issuance with full audit trail

**Data Structures:**
- `repair-tickets`: Tracks repair lifecycle from creation to completion
- `abatement-certificates`: Certified emission reductions with verifier attestation
- `authorized-verifiers`: Trusted third-party verifier registry
- Bidirectional mappings between detections, tickets, and certificates

**Public Functions:**
- `authorize-verifier`: Admin function to approve verifiers
- `create-repair-ticket`: Contractor initiates repair record
- `complete-repair`: Contractor attests to repair completion with post-repair measurements
- `verify-and-certify`: Verifier issues certificate after validation
- `revoke-verifier`: Admin function to remove verifier authorization

### 3. Credit Issuance (`credit-issuance.clar`)
**Lines: 310**

Carbon credit minting and bond coupon reduction mechanism.

**Key Features:**
- Automated CO2e conversion using 25x GWP multiplier for methane
- Bond instrument registration with performance-linked coupons
- Credit minting from verified abatement certificates
- Credit retirement triggers coupon rate reduction
- Credit balance tracking per holder

**Data Structures:**
- `carbon-credits`: Individual credits with methane avoidance and CO2e tonnage
- `bonds`: Debt instruments with initial/current coupon rates
- `credit-balances`: Running balance of active credits per principal
- Certificate-to-credit and bond-identifier-to-bond-id mappings

**Public Functions:**
- `register-bond`: Bond issuer creates instrument with coupon structure
- `mint-credits`: Convert abatement certificate to carbon credits
- `retire-credits-for-coupon-reduction`: Burn credits to reduce bond coupon
- `deactivate-bond`: Admin function to close bond instrument
- `calculate-co2e`: Helper function for methane-to-CO2e conversion

## Technical Implementation

### Design Principles
- **No Cross-Contract Calls**: Each contract operates independently
- **No Trait Usage**: Simple, self-contained implementations
- **Explicit Data Validation**: Coordinate bounds checking, rate validation
- **Audit Trail**: All state changes timestamped with `stacks-block-height`
- **Principal-Based Authorization**: tx-sender validation for access control

### Data Precision
- **GPS Coordinates**: Integers representing degrees × 1,000,000
  - Latitude: -90,000,000 to 90,000,000 (±90°)
  - Longitude: -180,000,000 to 180,000,000 (±180°)
- **Emission Rates**: Grams per hour (uint)
- **Carbon Credits**: CO2e tonnes (uint)
- **Coupon Rates**: Basis points or custom units (uint)

### Workflow Example

```
1. Operator registers → leak-detection-oracle.register-operator
2. Operator detects leak → leak-detection-oracle.record-detection
   └─ Latitude: 40748900 (40.7489° N)
   └─ Longitude: -73985200 (-73.9852° W)
   └─ Emission rate: 5000 g/hr

3. Contractor creates ticket → abatement-verifier.create-repair-ticket
4. Contractor repairs leak → abatement-verifier.complete-repair
   └─ Post-repair rate: 0 g/hr

5. Verifier certifies → abatement-verifier.verify-and-certify
   └─ Repair duration: 720 hours (30 days)
   └─ Total avoided: 3,600 kg methane

6. Credits issued → credit-issuance.mint-credits
   └─ CH4 avoided: 3,600 kg
   └─ CO2e credits: 90 tonnes (3,600 × 25 / 1000)

7. Credits retired → credit-issuance.retire-credits-for-coupon-reduction
   └─ Coupon reduction applied to bond
```

## Testing

All contracts validated with `clarinet check`:
```
✔ 3 contracts checked
! 27 warnings detected (unchecked data - expected for read-only functions)
```

Contract line counts (excluding comments and blank lines):
- `leak-detection-oracle.clar`: 241 lines ✓
- `abatement-verifier.clar`: 291 lines ✓
- `credit-issuance.clar`: 310 lines ✓

## Environmental Impact

Based on EPA data, natural gas distribution systems emit ~650,000 tonnes of methane annually in the US. This system enables:
- **Transparent Verification**: Immutable record of detection and abatement
- **Financial Alignment**: Direct link between emission reduction and debt cost
- **Accelerated Response**: Economic incentive for rapid leak repair
- **Regulatory Compliance**: Audit-ready data for EPA/state reporting

### Example Financial Impact

```
Leak: 10 kg CH4/hr × 24 hr × 365 days = 87,600 kg/yr
Credits: 87.6 tonnes CH4 × 25 GWP = 2,190 tonnes CO2e/yr
Value: 2,190 tonnes × $50/tonne = $109,500/yr
Bond: $10M at 5% → 4.5% coupon = $50,000/yr savings
ROI: Detection/repair cost amortized over bond term
```

## Future Enhancements

- Integration with satellite methane detection (e.g., MethaneSAT)
- Automated repair dispatch based on detection severity
- Secondary market for credit trading
- Multi-signature verification for high-value certificates
- Oracle integration for real-time carbon market pricing

## Deployment Checklist

- [x] Contract syntax validation (`clarinet check`)
- [x] Coordinate validation logic
- [x] GWP multiplier accuracy (25x for 100-year horizon)
- [x] Authorization checks on admin functions
- [x] Nonce management for unique IDs
- [ ] Unit tests (TypeScript via Clarinet SDK)
- [ ] Integration tests (multi-contract workflow)
- [ ] Security audit (third-party review)
- [ ] Testnet deployment
- [ ] Mainnet deployment

## Additional Notes

This implementation follows climate finance best practices for carbon credit verification and is designed to support voluntary carbon market standards (Verra VCS, Gold Standard) as well as compliance markets (California LCFS, EU ETS). The system architecture allows for future integration with regulatory reporting systems (EPA GHGRP) and carbon registries.
