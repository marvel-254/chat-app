# Database Schema

## Overview
The database schema defines the data structure for the BRO chat application using Supabase PostgreSQL.

## Core Tables

### 1. `profiles`
- Stores user profile information
- Columns: `id` (UUID, ref to auth.users), `username`, `display_name`, `avatar_url`, `status`, `last_seen`, `created_at`, `updated_at`

### 2. `conversations`
- Represents chat conversations (one-on-one or group)
- Columns: `id` (UUID), `type` ('one-to-one' | 'group'), `name`, `avatar_url, `is_private`, `last_message_at`, `created_at`, `updated_at`

### 3. `conversation_participants`
- Junction table for conversation-user relationships
- Columns: `conversation_id` (UUID), `user_id` (UUID), `role` ('member' | 'admin'), `muted_until`, `read_at`, `created_at`

### 4. `messages`
- Stores individual messages
- Columns: `id` (UUID), `conversation_id` (UUID), `sender_id` (UUID), `content`, `message_type` ('text' | 'image' | 'video' | 'voice' | 'file'), `metadata`, `encrypted_payload`, `status` ('sent' | 'delivered' | 'read'), `created_at`, `updated_at`

### 5. `media_files`
- References stored media in Cloudflare R2
- Columns: `id` (UUID), `key` (storage path), `url`, `size`, `mime_type`, `conversation_id` (UUID), `message_id` (UUID), `created_at`

### 6. `contacts`
- Stores user contact relationships
- Columns: `id` (UUID), `user_id` (UUID), `contact_id` (UUID), `status` ('pending' | 'accepted' | 'blocked'), `created_at`, `updated_at`

### 7. `call_records`
- Stores call session information
- Columns: `id` (UUID), `call_type` ('one-to-one' | 'group'), `caller_id` (UUID), `receiver_id` (UUID) | `participants` (UUID[]), `status` ('missed' | 'rejected' | 'completed'), `duration`, `recorded_url`, `created_at`, `updated_at`

### 8. `notifications`
- Push notification tracking
- Columns: `id` (UUID), `user_id` (UUID), `type` ('message' | 'call' | 'system'), `title`, `body`, `data`, `read`, `created_at`

## Security Policies (RLS)

### Row-Level Security Policies
- Profiles: Users can only access their own profile
- Conversations: Users can access conversations they participate in
- Messages: Users can access messages in conversations they participate in
- Contacts: Users can only manage their own contacts

## Indexes
- `idx_messages_conversation_id` on messages(conversation_id)
- `idx_messages_sender_id` on messages(sender_id)
- `idx_conversation_participants_user` on conversation_participants(user_id)
- `idx_profiles_username` on profiles(username)
- `idx_contacts_user_id` on contacts(user_id)

## Migration History
- Initial schema setup
- Added conversation participant roles
- Added encryption fields to messages
- Added media file references
- Added call records table
