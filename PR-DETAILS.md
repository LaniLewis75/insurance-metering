## Summary

Secure vault system for insurance metering with policy-bound deposits, event logging, and admin-approved conditional releases.

## Features

### Policy Management
- Create insurance policies with expiry dates
- Grant admin rights
- Active/expired tracking
- Vault count per policy

### Vault Operations
- Policy-bound vault creation
- Secure STX deposits (min 1,000 units)
- Balance tracking
- Lock/unlock mechanisms

### Metering Events
- Log metering events per vault
- Event types and values
- Timestamp tracking
- Reporter attribution

### Release System
- Admin approval required
- Two-step release process (approve + execute)
- Balance validation
- Execution tracking

### Security
- Policy admin controls
- Vault locking
- Protocol pause
- Access controls

## Technical Details

- **Lines**: 350+
- **Min Deposit**: 1,000 units

## Use Cases

- Parametric insurance
- Usage-based payouts
- IoT-triggered claims
- Oracle-driven releases
