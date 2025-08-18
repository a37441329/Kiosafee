# Kiosafe

A Clarity smart contract for kiosk authentication using reusable identity with fingerprint and QR code verification.

## Overview

Kiosafe enables secure, decentralized authentication for kiosk systems. Users register once with their fingerprint hash and QR code, then use these credentials to authenticate across multiple kiosks. Sessions are time-limited and tracked on-chain.

## Features

- **User Registration**: Register with fingerprint hash and QR code
- **Kiosk Registration**: Register kiosks with location and metadata
- **Dual Authentication**: Authenticate using fingerprint or QR code
- **Session Management**: Time-limited sessions with automatic expiration
- **Reusable Identity**: Single identity works across all registered kiosks
- **Statistics Tracking**: Track usage metrics for users and kiosks
- **Admin Controls**: Contract owner can manage user/kiosk status

## Usage

### Register as a User

```clarity
(contract-call? .Kiosafe register-user 0x1234... "QR_CODE_STRING")
```

### Register a Kiosk

```clarity
(contract-call? .Kiosafe register-kiosk "ATM Machine" "Mall Entrance")
```

### Authenticate with Fingerprint

```clarity
(contract-call? .Kiosafe authenticate-fingerprint u1 u1 0x1234...)
```

### Authenticate with QR Code

```clarity
(contract-call? .Kiosafe authenticate-qr u1 u1 "QR_CODE_STRING")
```

### End Session

```clarity
(contract-call? .Kiosafe end-session u1)
```

### Update Credentials

```clarity
(contract-call? .Kiosafe update-user-credentials 0x5678... "NEW_QR_CODE")
```

## Read-Only Functions

### Get User Information

```clarity
(contract-call? .Kiosafe get-user-info u1)
(contract-call? .Kiosafe get-user-by-principal 'SP1234...)
```

### Get Kiosk Information

```clarity
(contract-call? .Kiosafe get-kiosk-info u1)
(contract-call? .Kiosafe get-kiosk-by-principal 'SP1234...)
```

### Check Session Status

```clarity
(contract-call? .Kiosafe get-session-info u1)
(contract-call? .Kiosafe is-session-valid u1)
(contract-call? .Kiosafe get-active-session u1 u1)
```

### Get Statistics

```clarity
(contract-call? .Kiosafe get-user-session-stats u1)
(contract-call? .Kiosafe get-kiosk-stats u1)
(contract-call? .Kiosafe get-contract-stats)
```

## Admin Functions

### Toggle User/Kiosk Status

```clarity
(contract-call? .Kiosafe toggle-user-status u1)
(contract-call? .Kiosafe toggle-kiosk-status u1)
```

### Set Session Timeout

```clarity
(contract-call? .Kiosafe set-session-timeout u288)
```

## Error Codes

- `u100`: Unauthorized
- `u101`: User not found
- `u102`: User/Kiosk already exists
- `u103`: Invalid session
- `u104`: Session expired
- `u105`: Kiosk not found
- `u106`: Invalid authentication
- `u107`: Already authenticated

## Security Features

- Fingerprint data is stored as hashes, not raw biometric data
- Sessions automatically expire after timeout period (default: 144 blocks)
- Only contract owner can manage user/kiosk status
- Users can only update their own credentials
- Prevents duplicate active sessions per user-kiosk pair

## Development

### Prerequisites

- Clarinet CLI
- Node.js (for testing)

### Testing

```bash
clarinet test
```

### Deployment

```bash
clarinet integrate
```

## License

MIT License
