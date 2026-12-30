# Agents Documentation Index

This document serves as the central navigation point for all project documentation. Each section links to the relevant documentation file covering specific project sectors.

## Documentation Structure

| Document | Sector | Purpose |
|----------|--------|---------|
| [PRD.md](docs/PRD.md) | Product Management | Product requirements, features, user flows, and success metrics |
| [database.md](docs/database.md) | Data Layer | Database schema, tables, relationships, and security policies |
| [api.md](docs/api.md) | API Services | All REST endpoints, WebSocket events, and error handling |
| [setup.md](docs/setup.md) | Development Environment | Installation, configuration, and build commands |
| [auth&sec.md](docs/auth&sec.md) | Security | Authentication strategies, security measures, and privacy controls |
| [mcp.md](docs/mcp.md) | Model Protocol | Model Context Protocol server configuration and tools |
| [testing.md](docs/testing.md) | Quality Assurance | Test strategies, unit/integration tests, and mocking |
| [debugging.md](docs/debugging.md) | Development Tools | Debugging techniques, performance profiling, and error tracking |
| [integrations.md](docs/integrations.md) | External Services | Third-party integrations and API connections |
| [plan.md](docs/plan.md) | Project Management | Development roadmap, milestones, and project timeline |
| [features.md](docs/features.md) | Feature Details | Comprehensive feature documentation and prioritization |

## Quick Navigation

### Product Requirements
- **File**: `docs/PRD.md`
- **Covers**: Project vision, key features, technical requirements, user flows, and success metrics
- **Use when**: Planning new features, feature requests, or scope definition

### Database Schema
- **File**: `docs/database.md`
- **Covers**: Core tables (profiles, conversations, messages, media_files, contacts, call_records, notifications), RLS policies, indexes, and migration history
- **Use when**: Database changes, schema updates, or data structure questions

### API Documentation
- **File**: `docs/api.md`
- **Covers**: Authentication endpoints, messaging endpoints, media endpoints, contact endpoints, call endpoints, WebSocket events, error handling, and rate limits
- **Use when**: API development, integration, or troubleshooting network issues

### Setup Guide
- **File**: `docs/setup.md`
- **Covers**: Prerequisites, installation steps, environment configuration, platform-specific setup, and build commands
- **Use when**: Onboarding new developers, setting up development environment, or troubleshooting build issues

### Authentication & Security
- **File**: `docs/auth&sec.md`
- **Covers**: Authentication strategies (Supabase Auth, MFA), session management, data encryption, password security, rate limiting, input validation, security headers, privacy controls, blocking/reporting, compliance (GDPR/CCPA), security audits, incident response, authentication flow, and secure storage
- **Use when**: Security reviews, auth implementation, or privacy compliance checks

### Model Context Protocol
- **File**: `docs/mcp.md`
- **Covers**: Server configuration, available tools (broker/status, broker/broadcast, cache/get, cache/set, user/profile, conversation/list, message/last), Flutter integration, Edge Functions integration, health check endpoint, configuration variables, and security
- **Use when**: MCP server setup, client integration, or broker operations

### Testing Strategy
- **File**: `docs/testing.md`
- **Covers**: Test strategy (unit, widget, integration, mock tests), test structure with examples, test data/mocks, test commands, mocking with Mockito, CI/CD testing, and test guidelines
- **Use when**: Adding tests, setting up CI/CD, or quality assurance

### Debugging Guide
- **File**: `docs/debugging.md`
- **Covers**: Logging strategy, Flutter debug tools, common debugging commands, Supabase debugging, Cloudflare R2 debugging, UI debugging (layout/state/network), performance debugging, error tracking (Sentry), and debug checklist
- **Use when**: Issue troubleshooting, performance optimization, or error resolution

### External Integrations
- **File**: `docs/integrations.md`
- **Covers**: Supabase integration, Cloudflare R2 integration, Firebase integration (Crashlytics/Analytics), OneSignal push notifications, Cached Network Image, local storage (Shared Preferences/Hive), Dart packages (connectivity_plus, device_info_plus, url_launcher), WebRTC calls, analytics (Amplitude/Mixpanel), security integrations, integration checklist, troubleshooting, API endpoints, and version management
- **Use when**: Adding new services, troubleshooting integrations, or service configuration

### Project Plan
- **File**: `docs/plan.md`
- **Covers**: Development roadmap, project phases (Foundation, Core Features, Enhanced Features, Polish & Release), milestones (MVP Ready, Feature Complete, Beta Release, Production Release), resources allocation, risk management, dependencies, change management, timeline visualization, and success criteria
- **Use when**: Project planning, timeline management, resource allocation, or stakeholder communication

### Features Documentation
- **File**: `docs/features.md`
- **Covers**: Comprehensive breakdown of all 15 core features (Authentication, Messaging Core, Group Chats, Media Sharing, Contact Management, Discovery Features, Voice & Video Calls, Push Notifications, User Profiles, Message Organization, Media View-Once, Message Reactions, Offline Support, Message Search, Enhanced Security Features), feature prioritization by phase, feature dependencies, and feature status tracker
- **Use when**: Feature development, requirements specification, or feature status tracking

## Usage Guidelines

### For New Agents
1. Start with `PRD.md` to understand project scope
2. Review `database.md` for data structure
3. Check `api.md` for communication patterns
4. Follow `setup.md` for environment setup
5. Consult `plan.md` for project timeline and milestones

### For Feature Development
1. Reference `auth&sec.md` for security requirements
2. Check `integrations.md` for third-party services
3. Review `testing.md` for test coverage expectations
4. Use `debugging.md` for issue resolution
5. Consult `features.md` for detailed feature specifications

### For Maintenance & Onboarding
1. All documentation is listed above with direct links
2. Keep documentation updated with code changes
3. Add new sections as project evolves
4. Review before major releases
5. Reference `plan.md` for project status and `features.md` for feature details

## Document Updates

When adding new features or changing existing functionality:
1. Update the relevant documentation file
2. Ensure Agents.md references are current
3. Maintain consistency across all documents
4. Add version dates if tracking changes
5. Update `plan.md` milestone status and `features.md` feature tracker

## Related Files

- `HANDOFF.md` - Project handoff and architecture overview
- `README.md` - Project overview and getting started
- `docs/` directory - All project documentation
