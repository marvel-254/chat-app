# Authentication & Security

## Authentication Strategy

### 1. Primary Authentication (Supabase Auth)
- Email/password authentication
- Social login (Google, Apple, GitHub)
- Magic link authentication
- Session management with JWT tokens

### 2. Multi-Factor Authentication (MFA)
- Optional TOTP (Time-based One-Time Password)
- SMS-based verification (optional)
- Recovery codes generation

### 3. Session Management
- Access token: 5 minutes TTL, refreshed automatically
- Refresh token: 30 days TTL, stored securely
- Device tracking and session revocation
- Concurrent session limits (max 3 devices)

## Security Measures

### 1. Data Encryption
- **At Rest**: Supabase PostgreSQL with AES-256 encryption
- **In Transit**: TLS 1.3 for all connections
- **End-to-End**: Message encryption using X25519 key exchange + HKDF + AES-256-GCM

### 2. Password Security
- Minimum 8 characters, recommended 12+
- Password complexity requirements
- Secure hashing with Argon2
- Password history prevention
- Regular password rotation enforcement

### 3. Rate Limiting
- Authentication attempts: 5 attempts per 15 minutes per IP
- API requests: 100 requests per minute per user
- Password reset: 3 attempts per hour per email

### 4. Input Validation
- All user inputs validated server-side
- XSS prevention in message content
- SQL injection protection via parameterized queries
- File type validation for media uploads
- Size limits for attachments (max 50MB)

### 5. Security Headers
- `Content-Security-Policy: default-src 'self'`
- `X-Content-Type-Options: nosniff`
- `X-Frame-Options: DENY`
- `Strict-Transport-Security: max-age=31536000; includeSubDomains`
- `Referrer-Policy: strict-origin-when-cross-origin`

## Privacy Controls

### 1. User Data Controls
- Users can delete their account and all associated data
- Data export functionality (GDPR compliance)
- Selective data deletion (specific conversations)
- Privacy settings for profile visibility

### 2. Permission System
- **Profile Visibility**: Public, Friends Only, Private
- **Last Seen**: Show, Hide, or Custom status
- **Online Status**: Toggleable on/off
- **Read Receipts**: Opt-in/opt-out

### 3. Blocking & Reporting
- Users can block other users
- Report functionality for inappropriate content
- Moderation queue for reported messages
- Automatic safety filters for spam

## Compliance

### 1. Data Protection Regulations
- GDPR compliance for EU users
- CCPA compliance for California users
- Data retention policies (2 years max for message logs)
- Right to be forgotten implementation

### 2. Security Audits
- Regular penetration testing
- Security vulnerability scanning
- Code review for security issues
- Dependency security scanning

### 3. Incident Response
- 24-hour incident response SLA
- Security breach notification procedures
- User notification templates
- Post-incident review process

## Authentication Flow

```
1. User launches app
2. Check existing session (valid JWT)
3. If no session → Show login screen
4. User enters credentials → Supabase Auth
5. JWT issued → Store securely in secure storage
6. API calls include Authorization header
7. Token refresh on 401 response
8. Session expiration → Re-authenticate
```

## Secure Storage Implementation

### Flutter Secure Storage
```dart
// Android/iOS secure storage
await SecureStorage.write(key: 'access_token', value: token);

// Read token
final token = await SecureStorage.read(key: 'access_token');

// Delete token (logout)
await SecureStorage.delete(key: 'access_token');
```

### Key Management
- Encryption keys generated per user
- Keys stored in secure enclave/keystore
- Rotate keys on password change
- Never hardcode keys in source code
